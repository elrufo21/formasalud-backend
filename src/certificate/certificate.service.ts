import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { ExecuteService } from '../execute/execute.service';
import { GenerateCertificateDto } from './certificate.dto';

type CertificateRecord = {
  valid?: boolean;
  certificate_id?: number;
  certificate_code?: string;
  code?: string;
  certificate_type?: string;
  status?: string;
  issued_at?: string;
  student_id?: number;
  student_name?: string;
  course_id?: number;
  course_title?: string;
  hours?: number;
  hours_unit?: string;
  course_date_text?: string;
  template_key?: string;
  teacher_name?: string;
  coordinator_name?: string;
  student?: {
    user_id?: number;
    student_id?: number;
    full_name?: string;
    name?: string;
    last_name?: string;
  };
  course?: { course_id?: number; slug?: string; title?: string };
};

@Injectable()
export class CertificateService {
  constructor(private readonly executeService: ExecuteService) {}

  generate(dto: GenerateCertificateDto) {
    return this.executeService.execute('certificates', 'generate', {
      ...dto,
      validate_payment: dto.validate_payment ?? true,
    });
  }

  checkEligibility(studentId: number, courseId: number) {
    return this.executeService.execute('certificates', 'check_eligibility', {
      student_id: studentId,
      course_id: courseId,
    });
  }

  async claimFree(studentId: number, courseId: number) {
    if (!Number.isSafeInteger(courseId) || courseId <= 0) {
      throw new BadRequestException('course_id inválido');
    }

    const enrollments = (await this.executeService.execute(
      'enrollments',
      'mine',
      { student_id: studentId },
    )) as Array<Record<string, unknown>> | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId)
      : undefined;
    if (!enrollment) {
      throw new ForbiddenException(
        'Debes estar matriculado en el curso para solicitar su certificado.',
      );
    }

    const course = (await this.executeService.execute('courses', 's1', {
      course_id: courseId,
    })) as Record<string, unknown> | null;
    if (!course || !('course_id' in course)) {
      throw new NotFoundException('Curso no encontrado');
    }

    const isCertificateFree =
      Boolean(course.certificate_included) ||
      Number(course.certificate_price ?? 0) === 0;
    if (!isCertificateFree) {
      throw new ForbiddenException(
        'El certificado de este curso tiene costo adicional y está bloqueado hasta confirmar el pago.',
      );
    }

    const eligibility = (await this.checkEligibility(studentId, courseId)) as {
      can_issue?: boolean;
      can_issue_certificate?: boolean;
      reason?: string;
    } | null;
    if (!(eligibility?.can_issue_certificate ?? eligibility?.can_issue)) {
      throw new BadRequestException(
        eligibility?.reason ||
          'Aún no cumples con los requisitos para emitir el certificado.',
      );
    }

    return this.generate({
      student_id: studentId,
      course_id: courseId,
      certificate_type: 'approval',
      validate_payment: true,
    });
  }

  async claimEligible(studentId: number, courseId: number) {
    if (!Number.isSafeInteger(courseId) || courseId <= 0) {
      throw new BadRequestException('course_id inválido');
    }

    const enrollments = (await this.executeService.execute(
      'enrollments',
      'mine',
      { student_id: studentId },
    )) as Array<Record<string, unknown>> | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId)
      : undefined;
    if (!enrollment) {
      throw new ForbiddenException(
        'Debes estar matriculado en el curso para solicitar su certificado.',
      );
    }

    const eligibility = (await this.checkEligibility(studentId, courseId)) as {
      enrollment_id?: number | null;
      can_issue_certificate?: boolean;
      can_issue?: boolean;
      recommended_certificate_type?: 'approval' | 'participation';
      reason?: string;
    } | null;

    if (!eligibility?.enrollment_id) {
      throw new ForbiddenException(
        'Debes estar matriculado en el curso para solicitar su certificado.',
      );
    }

    if (!(eligibility.can_issue_certificate ?? eligibility.can_issue)) {
      throw new ForbiddenException(
        eligibility.reason ||
          'Aún no cumples con los requisitos o el pago del certificado.',
      );
    }

    return this.generate({
      student_id: studentId,
      course_id: courseId,
      certificate_type: eligibility.recommended_certificate_type ?? 'approval',
      validate_payment: true,
    });
  }

  async verify(code: string) {
    const result = (await this.executeService.execute(
      'certificates',
      'verify',
      { code },
    )) as unknown as CertificateRecord | CertificateRecord[] | null;

    const project = (certificate: CertificateRecord | null) => {
      if (!certificate) return certificate;
      const student = certificate.student;
      const course = certificate.course;
      return {
        valid: certificate.valid,
        certificate_id: certificate.certificate_id,
        certificate_code: certificate.certificate_code ?? certificate.code,
        certificate_type: certificate.certificate_type,
        status: certificate.status,
        issued_at: certificate.issued_at,
        course_id: certificate.course_id ?? course?.course_id,
        course: {
          slug: course?.slug,
          title: course?.title ?? certificate.course_title,
        },
        student_name:
          certificate.student_name ??
          student?.full_name ??
          ([student?.name, student?.last_name].filter(Boolean).join(' ') ||
            undefined),
        course_title: certificate.course_title ?? course?.title,
        hours: certificate.hours,
        hours_unit: certificate.hours_unit,
        course_date_text: certificate.course_date_text,
        teacher_name: certificate.teacher_name,
        coordinator_name: certificate.coordinator_name,
        template_key: certificate.template_key,
      };
    };

    return Array.isArray(result) ? result.map(project) : project(result);
  }

  findAll() {
    return this.executeService.execute('certificates', 's');
  }

  findMine(studentId: number) {
    return this.executeService.execute('certificates', 'mine', {
      student_id: studentId,
    });
  }

  findOne(idOrCode: string) {
    const isNum = !isNaN(Number(idOrCode));
    return this.executeService.execute(
      'certificates',
      's1',
      isNum
        ? { certificate_id: Number(idOrCode) }
        : { certificate_code: idOrCode },
    );
  }
}
