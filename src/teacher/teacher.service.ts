import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { ExecuteService } from '../execute/execute.service';
import { SaveTeacherDto } from './teacher.dto';

export interface TeacherRecord {
  user_id: number;
  name: string;
  last_name: string;
  email: string;
  phone: string | null;
  document_type: string | null;
  document_number: string | null;
  photo_url: string | null;
  status: string;
  profession: string | null;
  specialty: string | null;
  biography: string | null;
  profile_photo_url: string | null;
  cover_photo_url: string | null;
  signature_url: string | null;
  created_at: string | Date | null;
}

@Injectable()
export class TeacherService {
  constructor(private readonly executeService: ExecuteService) {}

  async findAll(): Promise<TeacherRecord[]> {
    const result = await this.executeService.execute('teachers', 's');
    return Array.isArray(result) ? (result as TeacherRecord[]) : [];
  }

  async findOne(id: number): Promise<TeacherRecord> {
    const result = (await this.executeService.execute('teachers', 's1', {
      user_id: id,
    })) as TeacherRecord | null;
    if (!result || !result.user_id) {
      throw new NotFoundException('Docente no encontrado');
    }
    return result;
  }

  create(input: SaveTeacherDto) {
    const data = this.normalize(input, true);
    return this.executeService.execute(
      'teachers',
      'i',
      data as unknown as Record<string, unknown>,
    );
  }

  update(id: number, input: SaveTeacherDto) {
    const data = this.normalize(input, false);
    return this.executeService.execute('teachers', 'u', {
      user_id: id,
      ...data,
    } as unknown as Record<string, unknown>);
  }

  private normalize(input: SaveTeacherDto, creating: boolean) {
    const email = input.email?.trim().toLowerCase();
    if (!input.name?.trim() || !input.last_name?.trim() || !email) {
      throw new BadRequestException(
        'Nombres, apellidos y correo son obligatorios',
      );
    }
    if (creating && (!input.password || input.password.length < 12)) {
      throw new BadRequestException(
        'La contraseña inicial debe tener al menos 12 caracteres',
      );
    }
    if (input.password && input.password.length < 12) {
      throw new BadRequestException(
        'La contraseña debe tener al menos 12 caracteres',
      );
    }
    return {
      ...input,
      name: input.name.trim(),
      last_name: input.last_name.trim(),
      email,
      phone: input.phone?.trim() || null,
      document_type: input.document_type || null,
      document_number: input.document_number?.trim() || null,
      profession: input.profession?.trim() || null,
      specialty: input.specialty?.trim() || null,
      biography: input.biography?.trim() || null,
      profile_photo_url: input.profile_photo_url || null,
      cover_photo_url: input.cover_photo_url || null,
      signature_url: input.signature_url || null,
    };
  }
}
