import { BadRequestException, Injectable } from '@nestjs/common';
import { ExecuteService } from '../execute/execute.service';
import { CreateUserDto } from './dto/create-user.dto';
import { UpdateUserDto } from './dto/update-user.dto';

@Injectable()
export class UserService {
  constructor(private readonly executeService: ExecuteService) {}

  create(createUserDto: CreateUserDto) {
    return this.executeService.execute('users', 'i', createUserDto as any);
  }

  findAll() {
    return this.executeService.execute('users', 's');
  }

  findOne(id: number) {
    return this.executeService.execute('users', 's1', {
      user_id: id,
    });
  }

  update(id: number, updateUserDto: UpdateUserDto) {
    return this.executeService.execute('users', 'u', {
      user_id: id,
      ...updateUserDto,
    } as any);
  }

  async updateOwnProfile(
    userId: number,
    dto: {
      name?: string;
      last_name?: string;
      phone?: string;
      document_type?: string;
      document_number?: string;
      password?: string;
    },
  ) {
    const current = (await this.findOne(userId)) as Record<string, any> | null;
    if (!current || !current.user_id) {
      throw new BadRequestException('Usuario no encontrado');
    }
    if (dto.password !== undefined && dto.password.trim().length > 0 && dto.password.trim().length < 6) {
      throw new BadRequestException('La nueva contraseña debe tener al menos 6 caracteres');
    }

    return this.executeService.execute('users', 'u', {
      user_id: userId,
      name: dto.name?.trim() || current.name,
      last_name: dto.last_name?.trim() || current.last_name,
      email: current.email,
      phone: dto.phone !== undefined ? dto.phone.trim() || null : current.phone,
      document_type: dto.document_type ?? current.document_type,
      document_number:
        dto.document_number !== undefined
          ? dto.document_number.trim() || null
          : current.document_number,
      role: current.role ?? (Array.isArray(current.roles) ? current.roles[0] : 'student'),
      status: current.status ?? 'active',
      ...(dto.password && dto.password.trim().length >= 6
        ? { password: dto.password.trim() }
        : {}),
    });
  }

  remove(id: number) {
    return this.executeService.execute('users', 'd', {
      user_id: id,
    });
  }

  getCombo() {
    return this.executeService.execute('users', 'sc');
  }
}
