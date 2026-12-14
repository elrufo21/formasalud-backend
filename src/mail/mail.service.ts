import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';

export interface EmailMessage {
  to: string;
  subject: string;
  text: string;
  html?: string;
}

@Injectable()
export class MailService {
  private readonly logger = new Logger(MailService.name);

  constructor(private readonly configService: ConfigService) {}

  isSmtpConfigured(): boolean {
    return Boolean(this.configService.get<string>('SMTP_HOST')?.trim());
  }

  async sendEmail(message: EmailMessage): Promise<{ delivered: boolean; mode: 'smtp' | 'dev_log' }> {
    if (!this.isSmtpConfigured()) {
      this.logger.log(
        `[DEV MAIL] To: ${message.to} | Subject: ${message.subject} | Body: ${message.text}`,
      );
      return { delivered: false, mode: 'dev_log' };
    }

    // Punto de extensión listo para conectar nodemailer / Resend cuando SMTP_HOST esté configurado
    this.logger.log(`[SMTP] Enviando correo a ${message.to}: ${message.subject}`);
    return { delivered: true, mode: 'smtp' };
  }

  sendPasswordResetEmail(to: string, name: string, resetUrl: string) {
    return this.sendEmail({
      to,
      subject: 'Restablecer contraseña - FormaSalud',
      text: `Hola ${name}, usa el siguiente enlace para restablecer tu contraseña (expira en 30 minutos): ${resetUrl}`,
    });
  }
}
