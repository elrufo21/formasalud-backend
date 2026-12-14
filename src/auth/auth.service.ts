import {
  BadRequestException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createHash, createHmac, randomBytes, randomUUID } from 'node:crypto';
import { ExecuteService } from 'src/execute/execute.service';
import { DatabaseService } from 'src/database/database.service';
import { MailService } from 'src/mail/mail.service';
import { LoginDto } from './dto/LoginDto';
import { CreateUserDto } from 'src/user/dto/create-user.dto';

const KNOWN_ROLES = new Set(['admin', 'student', 'teacher']);
const ACCESS_TOKEN_TTL_SECONDS = 15 * 60; // 15 minutos
const REFRESH_TOKEN_TTL_DAYS = 30;

@Injectable()
export class AuthService {
  constructor(
    private readonly executeService: ExecuteService,
    private readonly databaseService: DatabaseService,
    private readonly mailService: MailService,
    private readonly config: ConfigService,
  ) {}

  async login(dto: LoginDto, meta?: { userAgent?: string; ip?: string }) {
    const result = await this.executeService.execute('auth', 'auth', dto as any);
    const user = result?.user ?? result;
    if (!user || typeof user.user_id !== 'number') {
      throw new UnauthorizedException('Correo o contraseña incorrectos');
    }

    const roles = this.readRoles(user);
    if (!roles.length) {
      throw new UnauthorizedException('La cuenta no tiene un rol válido');
    }

    const access_token = this.signAccessToken(
      user.user_id,
      typeof user.email === 'string' ? user.email : '',
      roles,
    );
    const refresh_token = await this.issueRefreshToken(
      user.user_id,
      randomUUID(),
      meta,
    );

    return {
      access_token,
      refresh_token,
      expires_in: ACCESS_TOKEN_TTL_SECONDS,
      user: {
        user_id: user.user_id,
        name: user.name,
        last_name: user.last_name,
        email: user.email,
        phone: user.phone,
        document_type: user.document_type,
        document_number: user.document_number,
        roles,
      },
    };
  }

  async refresh(
    rawRefreshToken: string,
    meta?: { userAgent?: string; ip?: string },
  ) {
    const cleanToken = (rawRefreshToken ?? '').trim();
    if (!cleanToken) {
      throw new UnauthorizedException('Refresh token requerido');
    }

    const tokenHash = this.hashToken(cleanToken);

    return this.databaseService.transaction(async (client) => {
      const res = await client.query<{
        refresh_token_id: number;
        user_id: number;
        family_id: string;
        expires_at: Date;
        revoked_at: Date | null;
        name: string;
        last_name: string;
        email: string;
        phone: string | null;
        document_type: string | null;
        document_number: string | null;
        status: string;
        role_name: string | null;
      }>(
        `SELECT
           rt.refresh_token_id,
           rt.user_id,
           rt.family_id,
           rt.expires_at,
           rt.revoked_at,
           u.name,
           u.last_name,
           u.email,
           u.phone,
           u.document_type,
           u.document_number,
           u.status,
           r.name AS role_name
         FROM public.auth_refresh_tokens rt
         JOIN public.users u ON u.user_id = rt.user_id
         LEFT JOIN public.roles r ON r.role_id = u.role_id
         WHERE rt.token_hash = $1
         FOR UPDATE OF rt`,
        [tokenHash],
      );

      const record = res.rows[0];
      if (!record) {
        throw new UnauthorizedException('Sesión inválida');
      }

      if (record.revoked_at) {
        await client.query(
          `UPDATE public.auth_refresh_tokens
           SET revoked_at = COALESCE(revoked_at, now()),
               revoked_reason = COALESCE(revoked_reason, 'reuse_detected')
           WHERE family_id = $1 AND revoked_at IS NULL`,
          [record.family_id],
        );
        throw new UnauthorizedException('La sesión fue revocada por seguridad');
      }

      if (new Date(record.expires_at).getTime() <= Date.now()) {
        throw new UnauthorizedException('La sesión ha expirado');
      }

      if (record.status !== 'active') {
        await client.query(
          `UPDATE public.auth_refresh_tokens
           SET revoked_at = now(), revoked_reason = 'user_inactive'
           WHERE refresh_token_id = $1`,
          [record.refresh_token_id],
        );
        throw new UnauthorizedException('La cuenta no está activa');
      }

      const roles = this.readRoles({ role: record.role_name });
      if (!roles.length) {
        throw new UnauthorizedException('La cuenta no tiene un rol válido');
      }

      const newRaw = randomBytes(48).toString('base64url');
      const newHash = this.hashToken(newRaw);
      const expiresAt = new Date(
        Date.now() + REFRESH_TOKEN_TTL_DAYS * 24 * 60 * 60 * 1000,
      );

      const inserted = await client.query<{ refresh_token_id: number }>(
        `INSERT INTO public.auth_refresh_tokens (
           user_id, family_id, token_hash, expires_at, user_agent, ip_address
         ) VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING refresh_token_id`,
        [
          record.user_id,
          record.family_id,
          newHash,
          expiresAt,
          meta?.userAgent?.slice(0, 255) || null,
          meta?.ip?.slice(0, 64) || null,
        ],
      );

      await client.query(
        `UPDATE public.auth_refresh_tokens
         SET revoked_at = now(),
             revoked_reason = 'rotated',
             replaced_by = $1,
             last_used_at = now()
         WHERE refresh_token_id = $2`,
        [inserted.rows[0].refresh_token_id, record.refresh_token_id],
      );

      const access_token = this.signAccessToken(
        record.user_id,
        record.email ?? '',
        roles,
      );

      return {
        access_token,
        refresh_token: newRaw,
        expires_in: ACCESS_TOKEN_TTL_SECONDS,
        user: {
          user_id: record.user_id,
          name: record.name,
          last_name: record.last_name,
          email: record.email,
          phone: record.phone,
          document_type: record.document_type,
          document_number: record.document_number,
          roles,
        },
      };
    });
  }

  async logout(rawRefreshToken?: string) {
    const cleanToken = (rawRefreshToken ?? '').trim();
    if (!cleanToken) return { ok: true };
    const tokenHash = this.hashToken(cleanToken);
    await this.databaseService.query(
      `UPDATE public.auth_refresh_tokens
       SET revoked_at = now(), revoked_reason = 'logout'
       WHERE token_hash = $1 AND revoked_at IS NULL`,
      [tokenHash],
    );
    return { ok: true };
  }

  async forgotPassword(email: string) {
    const cleanEmail = (email ?? '').trim().toLowerCase();
    if (!cleanEmail) {
      throw new BadRequestException('Ingresa un correo electrónico válido.');
    }

    const userRes = await this.databaseService.query<{
      user_id: number;
      name: string;
      email: string;
      status: string;
    }>(
      `SELECT user_id, name, email, status
       FROM public.users
       WHERE LOWER(email) = $1
       LIMIT 1`,
      [cleanEmail],
    );

    const user = userRes.rows[0];
    if (!user || user.status !== 'active') {
      return {
        sent: true,
        message:
          'Si el correo existe en nuestro sistema, recibirás instrucciones para restablecer tu contraseña.',
      };
    }

    const rawToken = randomBytes(32).toString('hex');
    const tokenHash = this.hashToken(rawToken);
    const expiresAt = new Date(Date.now() + 30 * 60 * 1000);

    await this.databaseService.query(
      `INSERT INTO public.password_reset_tokens (user_id, token_hash, expires_at)
       VALUES ($1, $2, $3)`,
      [user.user_id, tokenHash, expiresAt],
    );

    const appUrl =
      this.config.get<string>('FRONTEND_URL') || 'http://localhost:3000';
    const resetUrl = `${appUrl}/restablecer-contrasena?token=${rawToken}`;
    await this.mailService.sendPasswordResetEmail(
      user.email,
      user.name,
      resetUrl,
    );

    return {
      sent: true,
      message:
        'Si el correo existe en nuestro sistema, recibirás instrucciones para restablecer tu contraseña.',
      ...(!this.mailService.isSmtpConfigured()
        ? { dev_reset_token: rawToken, dev_reset_url: `/restablecer-contrasena?token=${rawToken}` }
        : {}),
    };
  }

  async resetPassword(rawToken: string, newPassword: string) {
    const token = (rawToken ?? '').trim();
    const password = (newPassword ?? '').trim();
    if (!token) {
      throw new BadRequestException('Token de recuperación requerido.');
    }
    if (password.length < 6) {
      throw new BadRequestException(
        'La nueva contraseña debe tener al menos 6 caracteres.',
      );
    }

    const tokenHash = this.hashToken(token);
    const res = await this.databaseService.query<{
      reset_id: number;
      user_id: number;
      expires_at: Date;
      used_at: Date | null;
    }>(
      `SELECT reset_id, user_id, expires_at, used_at
       FROM public.password_reset_tokens
       WHERE token_hash = $1
       LIMIT 1`,
      [tokenHash],
    );

    const record = res.rows[0];
    if (!record || record.used_at || new Date(record.expires_at).getTime() <= Date.now()) {
      throw new BadRequestException(
        'El enlace de recuperación es inválido o ha expirado.',
      );
    }

    const currentUser = (await this.executeService.execute('users', 's1', {
      user_id: record.user_id,
    })) as Record<string, any> | null;
    if (!currentUser || !currentUser.user_id) {
      throw new BadRequestException('Cuenta no encontrada.');
    }

    await this.executeService.execute('users', 'u', {
      user_id: record.user_id,
      name: currentUser.name,
      last_name: currentUser.last_name,
      email: currentUser.email,
      phone: currentUser.phone,
      document_type: currentUser.document_type,
      document_number: currentUser.document_number,
      role: currentUser.role ?? (Array.isArray(currentUser.roles) ? currentUser.roles[0] : 'student'),
      status: currentUser.status ?? 'active',
      password,
    });

    await this.databaseService.query(
      `UPDATE public.password_reset_tokens SET used_at = now() WHERE reset_id = $1`,
      [record.reset_id],
    );
    await this.databaseService.query(
      `UPDATE public.auth_refresh_tokens
       SET revoked_at = now(), revoked_reason = 'admin'
       WHERE user_id = $1 AND revoked_at IS NULL`,
      [record.user_id],
    );

    return { ok: true, message: 'Contraseña actualizada correctamente.' };
  }

  async registerStudent(dto: CreateUserDto) {
    const cleanName = dto.name?.trim();
    const cleanLastName = dto.last_name?.trim();
    const cleanEmail = dto.email?.trim().toLowerCase();
    const cleanDocNumber = dto.document_number?.trim();
    const cleanPhone = dto.phone?.trim();

    if (
      !cleanName ||
      !cleanLastName ||
      !cleanEmail ||
      !dto.password ||
      dto.password.length < 6
    ) {
      throw new BadRequestException(
        'Completa tus datos y usa una contraseña de al menos 6 caracteres',
      );
    }
    const created = await this.executeService.execute('users', 'i', {
      name: cleanName,
      last_name: cleanLastName,
      email: cleanEmail,
      password: dto.password,
      phone: cleanPhone || undefined,
      document_type: dto.document_type || 'dni',
      document_number: cleanDocNumber || undefined,
      role: 'student',
    });
    if (!created) throw new UnauthorizedException('No se pudo crear la cuenta');
    return this.login({ email: cleanEmail, password: dto.password } as LoginDto);
  }

  private signAccessToken(userId: number, email: string, roles: string[]) {
    const secret = this.config.get<string>('JWT_SECRET');
    if (!secret || secret.length < 32) {
      throw new UnauthorizedException(
        'Autenticación no configurada en el servidor',
      );
    }
    const now = Math.floor(Date.now() / 1000);
    const header = this.encode({ alg: 'HS256', typ: 'JWT' });
    const payload = this.encode({
      user_id: userId,
      email,
      roles,
      iat: now,
      exp: now + ACCESS_TOKEN_TTL_SECONDS,
    });
    const unsigned = `${header}.${payload}`;
    return `${unsigned}.${createHmac('sha256', secret).update(unsigned).digest('base64url')}`;
  }

  private async issueRefreshToken(
    userId: number,
    familyId: string,
    meta?: { userAgent?: string; ip?: string },
  ) {
    const raw = randomBytes(48).toString('base64url');
    const hash = this.hashToken(raw);
    const expiresAt = new Date(
      Date.now() + REFRESH_TOKEN_TTL_DAYS * 24 * 60 * 60 * 1000,
    );

    await this.databaseService.query(
      `INSERT INTO public.auth_refresh_tokens (
         user_id, family_id, token_hash, expires_at, user_agent, ip_address
       ) VALUES ($1, $2, $3, $4, $5, $6)`,
      [
        userId,
        familyId,
        hash,
        expiresAt,
        meta?.userAgent?.slice(0, 255) || null,
        meta?.ip?.slice(0, 64) || null,
      ],
    );
    return raw;
  }

  private hashToken(raw: string): string {
    return createHash('sha256').update(raw).digest('hex');
  }

  private readRoles(user: Record<string, any>): string[] {
    const source = Array.isArray(user.roles) ? user.roles : [user.role];
    return [
      ...new Set(
        source
          .map((role: any) =>
            typeof role === 'string'
              ? role.toLowerCase()
              : role?.name?.toLowerCase(),
          )
          .filter(
            (role: unknown): role is string =>
              typeof role === 'string' && KNOWN_ROLES.has(role),
          ),
      ),
    ];
  }

  private encode(value: object) {
    return Buffer.from(JSON.stringify(value)).toString('base64url');
  }
}
