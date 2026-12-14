import { randomBytes } from 'node:crypto';
import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { DatabaseService } from '../database/database.service';
import { CreateVoucherDto, RedeemVoucherDto } from './payment.dto';

@Injectable()
export class PaymentService {
  constructor(private readonly databaseService: DatabaseService) {}

  async getMyPayments(studentUserId: number) {
    const res = await this.databaseService.query(
      `SELECT
         p.payment_id,
         p.enrollment_id,
         p.payment_type,
         p.installment_number,
         p.amount,
         p.currency,
         p.payment_method,
         p.transaction_code,
         p.status,
         p.paid_at,
         p.notes,
         c.course_id,
         c.title AS course_title,
         c.slug AS course_slug
       FROM public.payments p
       JOIN public.enrollments e ON e.enrollment_id = p.enrollment_id
       JOIN public.courses c ON c.course_id = e.course_id
       WHERE e.student_id = $1
       ORDER BY p.paid_at DESC NULLS LAST, p.payment_id DESC`,
      [studentUserId],
    );
    return res.rows.map((row) => ({
      ...row,
      amount: Number(row.amount ?? 0),
    }));
  }

  async getAdminSummary() {
    const [summaryRes, paymentsRes, vouchersRes] = await Promise.all([
      this.databaseService.query<{
        total_collected: string;
        course_collected: string;
        certificate_collected: string;
        total_payments: string;
      }>(`
        SELECT
          COALESCE(SUM(amount) FILTER (WHERE status = 'completed'), 0)::numeric(10,2) AS total_collected,
          COALESCE(SUM(amount) FILTER (WHERE status = 'completed' AND payment_type IN ('course', 'bundle')), 0)::numeric(10,2) AS course_collected,
          COALESCE(SUM(amount) FILTER (WHERE status = 'completed' AND payment_type = 'certificate'), 0)::numeric(10,2) AS certificate_collected,
          COUNT(*) FILTER (WHERE status = 'completed')::text AS total_payments
        FROM public.payments
      `),
      this.databaseService.query(`
        SELECT
          p.payment_id,
          p.enrollment_id,
          p.payment_type,
          p.installment_number,
          p.amount,
          p.currency,
          p.payment_method,
          p.transaction_code,
          p.status,
          p.paid_at,
          p.notes,
          u.user_id AS student_id,
          TRIM(CONCAT(u.name, ' ', u.last_name)) AS student_name,
          u.email AS student_email,
          u.document_number AS student_document,
          c.course_id,
          c.title AS course_title
        FROM public.payments p
        JOIN public.enrollments e ON e.enrollment_id = p.enrollment_id
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses c ON c.course_id = e.course_id
        ORDER BY p.paid_at DESC NULLS LAST, p.payment_id DESC
        LIMIT 200
      `),
      this.databaseService.query(`
        SELECT
          v.voucher_id,
          v.code,
          v.course_id,
          c.title AS course_title,
          v.payment_type,
          v.amount,
          v.currency,
          v.status,
          v.notes,
          v.created_at,
          v.redeemed_at,
          v.redeemed_by,
          CASE
            WHEN ru.user_id IS NOT NULL THEN TRIM(CONCAT(ru.name, ' ', ru.last_name))
            ELSE NULL
          END AS redeemed_by_name,
          ru.email AS redeemed_by_email
        FROM public.payment_vouchers v
        JOIN public.courses c ON c.course_id = v.course_id
        LEFT JOIN public.users ru ON ru.user_id = v.redeemed_by
        ORDER BY v.created_at DESC, v.voucher_id DESC
        LIMIT 200
      `),
    ]);

    const s = summaryRes.rows[0] ?? {
      total_collected: '0',
      course_collected: '0',
      certificate_collected: '0',
      total_payments: '0',
    };

    const vouchers = vouchersRes.rows;
    const activeVouchers = vouchers.filter((v) => v.status === 'active').length;
    const redeemedVouchers = vouchers.filter((v) => v.status === 'redeemed').length;

    return {
      summary: {
        total_collected: Number(s.total_collected ?? 0),
        course_collected: Number(s.course_collected ?? 0),
        certificate_collected: Number(s.certificate_collected ?? 0),
        total_payments: Number(s.total_payments ?? 0),
        active_vouchers: activeVouchers,
        redeemed_vouchers: redeemedVouchers,
      },
      payments: paymentsRes.rows.map((row) => ({
        ...row,
        amount: Number(row.amount ?? 0),
      })),
      vouchers: vouchers.map((row) => ({
        ...row,
        amount: Number(row.amount ?? 0),
      })),
    };
  }

  async createVouchers(dto: CreateVoucherDto, adminUserId: number) {
    const courseId = Number(dto.course_id);
    if (!Number.isSafeInteger(courseId) || courseId <= 0) {
      throw new BadRequestException('course_id inválido.');
    }
    if (dto.payment_type !== 'course' && dto.payment_type !== 'certificate') {
      throw new BadRequestException('payment_type inválido.');
    }
    const quantity = dto.quantity != null ? Number(dto.quantity) : 1;
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > 50) {
      throw new BadRequestException('La cantidad debe estar entre 1 y 50.');
    }
    const customCode = dto.custom_code?.trim().toUpperCase();

    if (customCode && customCode.length > 64) {
      throw new BadRequestException('El código no debe superar 64 caracteres.');
    }
    if (customCode && quantity > 1) {
      throw new BadRequestException(
        'Solo puedes definir un código personalizado cuando generas 1 código.',
      );
    }

    return this.databaseService.transaction(async (client) => {
      const courseRes = await client.query<{
        course_id: number;
        title: string;
        price: string | null;
        certificate_included: boolean;
        certificate_price: string | null;
      }>(
        `SELECT course_id, title, price, certificate_included, certificate_price
         FROM public.courses
         WHERE course_id = $1`,
        [dto.course_id],
      );

      const course = courseRes.rows[0];
      if (!course) {
        throw new NotFoundException('Curso no encontrado');
      }

      const defaultAmount =
        dto.payment_type === 'course'
          ? Number(course.price ?? 0)
          : Number(course.certificate_price ?? 0);

      if (
        dto.payment_type === 'certificate' &&
        course.certificate_included &&
        dto.amount == null
      ) {
        throw new BadRequestException(
          'El certificado de este curso ya está incluido gratuitamente.',
        );
      }

      const amount = dto.amount != null ? Number(dto.amount) : defaultAmount;
      if (!Number.isFinite(amount) || amount < 0) {
        throw new BadRequestException('El monto del código no es válido.');
      }

      const created: unknown[] = [];
      for (let i = 0; i < quantity; i++) {
        const code = customCode || this.generateVoucherCode(dto.payment_type);
        try {
          const insertRes = await client.query(
            `INSERT INTO public.payment_vouchers (
              code, course_id, payment_type, amount, currency, status, created_by, notes
            ) VALUES ($1, $2, $3::public.payment_type_enum, $4, 'PEN', 'active', $5, $6)
            RETURNING voucher_id, code, course_id, payment_type, amount, currency, status, notes, created_at`,
            [
              code,
              dto.course_id,
              dto.payment_type,
              amount,
              adminUserId,
              dto.notes?.trim() || null,
            ],
          );
          created.push({
            ...insertRes.rows[0],
            course_title: course.title,
            amount: Number(insertRes.rows[0].amount),
          });
        } catch (err: unknown) {
          if (
            typeof err === 'object' &&
            err !== null &&
            'code' in err &&
            (err as { code?: string }).code === '23505'
          ) {
            throw new ConflictException(
              `El código "${code}" ya existe. Intenta con otro.`,
            );
          }
          throw err;
        }
      }

      return created;
    });
  }

  async revokeVoucher(voucherId: number) {
    const res = await this.databaseService.query(
      `UPDATE public.payment_vouchers
       SET status = 'revoked'
       WHERE voucher_id = $1 AND status = 'active'
       RETURNING voucher_id, code, status`,
      [voucherId],
    );

    if (res.rowCount === 0) {
      throw new BadRequestException(
        'No se pudo anular el código (no existe o ya fue canjeado/anulado).',
      );
    }
    return res.rows[0];
  }

  async redeemVoucher(dto: RedeemVoucherDto, studentUserId: number) {
    const courseId = Number(dto.course_id);
    if (!Number.isSafeInteger(courseId) || courseId <= 0) {
      throw new BadRequestException('course_id inválido.');
    }
    if (dto.payment_type !== 'course' && dto.payment_type !== 'certificate') {
      throw new BadRequestException('payment_type inválido.');
    }
    const normalizedCode = (dto.code ?? '').trim().toUpperCase();
    if (!normalizedCode || normalizedCode.length > 64) {
      throw new BadRequestException('Ingresa un código de pago válido.');
    }

    return this.databaseService.transaction(async (client) => {
      const voucherRes = await client.query<{
        voucher_id: number;
        code: string;
        course_id: string;
        payment_type: 'course' | 'certificate';
        amount: string;
        currency: string;
        status: 'active' | 'redeemed' | 'revoked';
      }>(
        `SELECT voucher_id, code, course_id, payment_type, amount, currency, status
         FROM public.payment_vouchers
         WHERE UPPER(code) = $1
         FOR UPDATE`,
        [normalizedCode],
      );

      const voucher = voucherRes.rows[0];
      if (!voucher) {
        throw new NotFoundException('El código ingresado no es válido o no existe.');
      }
      if (voucher.status === 'redeemed') {
        throw new BadRequestException('Este código ya fue utilizado anteriormente.');
      }
      if (voucher.status === 'revoked') {
        throw new BadRequestException('Este código fue anulado por administración.');
      }
      if (Number(voucher.course_id) !== dto.course_id) {
        throw new BadRequestException(
          'Este código pertenece a otro curso diferente.',
        );
      }
      if (voucher.payment_type !== dto.payment_type) {
        throw new BadRequestException(
          voucher.payment_type === 'course'
            ? 'Este código es para matrícula del curso, no para certificado.'
            : 'Este código es para certificado, no para matrícula del curso.',
        );
      }

      const courseRes = await client.query<{
        course_id: number;
        status: string;
        price: string | null;
        certificate_included: boolean;
        certificate_price: string | null;
        active_version_id: number | null;
      }>(
        `SELECT course_id, status, price, certificate_included, certificate_price, active_version_id
         FROM public.courses
         WHERE course_id = $1`,
        [dto.course_id],
      );

      const course = courseRes.rows[0];
      if (!course || course.status !== 'published') {
        throw new BadRequestException('El curso no está disponible.');
      }

      const existingEnrollRes = await client.query<{
        enrollment_id: number;
        certificate_status: string;
        payment_summary_status: string;
      }>(
        `SELECT enrollment_id, certificate_status, payment_summary_status
         FROM public.enrollments
         WHERE course_id = $1 AND student_id = $2
         ORDER BY enrollment_id DESC
         LIMIT 1
         FOR UPDATE`,
        [dto.course_id, studentUserId],
      );

      let enrollmentId = existingEnrollRes.rows[0]?.enrollment_id;

      if (dto.payment_type === 'certificate') {
        if (!enrollmentId) {
          throw new BadRequestException(
            'Debes matricularte en el curso antes de validar el pago del certificado.',
          );
        }

        const alreadyPaidRes = await client.query(
          `SELECT 1 FROM public.payments
           WHERE enrollment_id = $1
             AND payment_type IN ('certificate', 'bundle')
             AND status = 'completed'
           LIMIT 1`,
          [enrollmentId],
        );
        if ((alreadyPaidRes.rowCount ?? 0) > 0) {
          throw new BadRequestException(
            'El certificado de este curso ya se encuentra pagado.',
          );
        }
      } else {
        if (!enrollmentId) {
          const initialCertStatus = course.certificate_included
            ? 'included'
            : Number(course.certificate_price ?? 0) > 0
              ? 'not_purchased'
              : 'not_applicable';

          const enrollInsertRes = await client.query<{ enrollment_id: number }>(
            `INSERT INTO public.enrollments (
              course_id, version_id, student_id, status,
              payment_summary_status, academic_status, certificate_status, enrolled_at
            ) VALUES (
              $1, $2, $3, 'active'::public.enrollment_status,
              'paid', 'in_progress', $4::public.certificate_status_enum, now()
            )
            RETURNING enrollment_id`,
            [
              dto.course_id,
              course.active_version_id ?? null,
              studentUserId,
              initialCertStatus,
            ],
          );
          enrollmentId = enrollInsertRes.rows[0].enrollment_id;
        }
      }

      const paymentRes = await client.query<{ payment_id: number }>(
        `INSERT INTO public.payments (
          enrollment_id,
          payment_type,
          installment_number,
          amount,
          currency,
          payment_method,
          transaction_code,
          status,
          verified_by,
          paid_at,
          notes
        ) VALUES (
          $1,
          $2::public.payment_type_enum,
          1,
          $3,
          $4,
          'yape_voucher',
          $5,
          'completed'::public.payment_status,
          $6,
          now(),
          $7
        )
        RETURNING payment_id`,
        [
          enrollmentId,
          dto.payment_type,
          Number(voucher.amount),
          voucher.currency || 'PEN',
          voucher.code,
          studentUserId,
          `Pago validado con código ${voucher.code}`,
        ],
      );

      const paymentId = paymentRes.rows[0].payment_id;

      if (dto.payment_type === 'course') {
        await client.query(
          `UPDATE public.enrollments
           SET payment_summary_status = 'paid', updated_at = now()
           WHERE enrollment_id = $1`,
          [enrollmentId],
        );
      } else {
        await client.query(
          `UPDATE public.enrollments
           SET certificate_status = CASE
                 WHEN certificate_status = 'not_purchased' THEN 'included'::public.certificate_status_enum
                 ELSE certificate_status
               END,
               updated_at = now()
           WHERE enrollment_id = $1`,
          [enrollmentId],
        );
      }

      await client.query(
        `UPDATE public.payment_vouchers
         SET status = 'redeemed',
             redeemed_by = $1,
             redeemed_enrollment_id = $2,
             redeemed_payment_id = $3,
             redeemed_at = now()
         WHERE voucher_id = $4`,
        [studentUserId, enrollmentId, paymentId, voucher.voucher_id],
      );

      return {
        payment_id: paymentId,
        enrollment_id: enrollmentId,
        course_id: dto.course_id,
        payment_type: dto.payment_type,
        amount: Number(voucher.amount),
        currency: voucher.currency || 'PEN',
        code: voucher.code,
      };
    });
  }

  private generateVoucherCode(paymentType: 'course' | 'certificate'): string {
    const prefix = paymentType === 'certificate' ? 'CERT' : 'CUR';
    const part1 = randomBytes(2).toString('hex').toUpperCase();
    const part2 = randomBytes(2).toString('hex').toUpperCase();
    return `FS-${prefix}-${part1}-${part2}`;
  }
}
