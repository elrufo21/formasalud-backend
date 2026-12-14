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

  async updateOwnProfile(userId: number, input: Partial<SaveTeacherDto>) {
    const current = await this.findOne(userId);
    const merged: SaveTeacherDto = {
      name: input.name?.trim() || current.name,
      last_name: input.last_name?.trim() || current.last_name,
      email: current.email,
      phone: input.phone !== undefined ? input.phone : (current.phone ?? undefined),
      document_type: (current.document_type ?? undefined) as SaveTeacherDto['document_type'],
      document_number: current.document_number ?? undefined,
      status: (current.status ?? 'active') as SaveTeacherDto['status'],
      profession: input.profession !== undefined ? input.profession : (current.profession ?? undefined),
      specialty: input.specialty !== undefined ? input.specialty : (current.specialty ?? undefined),
      biography: input.biography !== undefined ? input.biography : (current.biography ?? undefined),
      profile_photo_url:
        input.profile_photo_url !== undefined
          ? input.profile_photo_url
          : (current.profile_photo_url ?? undefined),
      cover_photo_url:
        input.cover_photo_url !== undefined
          ? input.cover_photo_url
          : (current.cover_photo_url ?? undefined),
      signature_url: current.signature_url ?? undefined,
    };
    return this.update(userId, merged);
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
