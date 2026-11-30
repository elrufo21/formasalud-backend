import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  HttpStatus,
  Logger,
} from '@nestjs/common';
import { Response } from 'express';

interface ExceptionBody {
  message?: string | string[];
  error?: string;
}

interface DatabaseException {
  code?: string;
  message?: string;
}

const PG_ERRCODE_STATUS: Record<string, HttpStatus> = {
  P0400: HttpStatus.BAD_REQUEST,
  P0403: HttpStatus.FORBIDDEN,
  P0404: HttpStatus.NOT_FOUND,
  P0409: HttpStatus.CONFLICT,
  P0001: HttpStatus.BAD_REQUEST,
  '23505': HttpStatus.CONFLICT,
};

@Catch()
export class ApiExceptionFilter implements ExceptionFilter {
  private readonly logger = new Logger(ApiExceptionFilter.name);

  catch(exception: unknown, host: ArgumentsHost) {
    const response = host.switchToHttp().getResponse<Response>();
    const isHttpException = exception instanceof HttpException;
    const databaseCode = (exception as DatabaseException)?.code;
    const mappedDbStatus = databaseCode
      ? PG_ERRCODE_STATUS[databaseCode]
      : undefined;

    const status = isHttpException
      ? exception.getStatus()
      : (mappedDbStatus ?? HttpStatus.INTERNAL_SERVER_ERROR);

    const body = isHttpException
      ? (exception.getResponse() as string | ExceptionBody)
      : undefined;
    const messages = this.getMessages(body, exception, mappedDbStatus);
    const code = databaseCode
      ? mappedDbStatus
        ? `DB_${databaseCode}`
        : 'DATABASE_ERROR'
      : this.getErrorCode(status, body);

    if (!isHttpException && !mappedDbStatus) {
      this.logger.error(exception);
    }

    response.status(status).json({
      status,
      message: messages[0],
      data: null,
      errors: messages.map((message) => ({ code, message })),
    });
  }

  private getMessages(
    body: string | ExceptionBody | undefined,
    exception: unknown,
    mappedDbStatus?: HttpStatus,
  ): string[] {
    if (typeof body === 'string') return [body];
    if (Array.isArray(body?.message)) return body.message;
    if (typeof body?.message === 'string') return [body.message];
    if (body?.error) return [body.error];
    const dbEx = exception as DatabaseException;
    if (dbEx?.code === '23505' && typeof dbEx?.message === 'string') {
      if (dbEx.message.includes('users_email_key')) {
        return ['Ya existe una cuenta registrada con este correo electrónico. Si ya tienes cuenta, inicia sesión.'];
      }
      if (dbEx.message.includes('uq_users_document')) {
        return ['Ya existe una cuenta registrada con este tipo y número de documento.'];
      }
    }
    if (mappedDbStatus && typeof dbEx?.message === 'string' && dbEx.message.trim()) {
      return [dbEx.message.trim()];
    }
    if (dbEx?.code) {
      return ['No se pudo completar la operación en la base de datos'];
    }
    return ['Ocurrió un error interno'];
  }

  private getErrorCode(
    status: number,
    body: string | ExceptionBody | undefined,
  ): string {
    if (typeof body !== 'string' && body?.error) {
      return body.error.toUpperCase().replace(/[^A-Z0-9]+/g, '_');
    }

    return HttpStatus[status]?.replace(/[^A-Z0-9]+/g, '_') ?? 'API_ERROR';
  }
}
