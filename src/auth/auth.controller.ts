import { Body, Controller, Post, Req } from '@nestjs/common';
import type { Request } from 'express';
import { AuthService } from './auth.service';
import { LoginDto } from './dto/LoginDto';
import { Public } from './auth.decorators';
import { CreateUserDto } from 'src/user/dto/create-user.dto';

@Controller('auth')
export class AuthController {
  constructor(private readonly authService: AuthService) {}

  @Post('login')
  @Public()
  login(@Body() dto: LoginDto, @Req() req: Request) {
    return this.authService.login(dto, {
      userAgent: req.headers['user-agent'],
      ip: req.ip,
    });
  }

  @Post('refresh')
  @Public()
  refresh(@Body() body: { refresh_token?: string }, @Req() req: Request) {
    return this.authService.refresh(body?.refresh_token ?? '', {
      userAgent: req.headers['user-agent'],
      ip: req.ip,
    });
  }

  @Post('logout')
  @Public()
  logout(@Body() body: { refresh_token?: string }) {
    return this.authService.logout(body?.refresh_token);
  }

  @Post('forgot-password')
  @Public()
  forgotPassword(@Body() body: { email?: string }) {
    return this.authService.forgotPassword(body?.email ?? '');
  }

  @Post('reset-password')
  @Public()
  resetPassword(@Body() body: { token?: string; new_password?: string }) {
    return this.authService.resetPassword(
      body?.token ?? '',
      body?.new_password ?? '',
    );
  }

  @Post('register')
  @Public()
  register(@Body() dto: CreateUserDto) {
    return this.authService.registerStudent(dto);
  }
}
