import {
  Controller,
  Get,
  Post,
  Body,
  Patch,
  Param,
  Delete,
  ParseIntPipe,
} from '@nestjs/common';

import { UserService } from './user.service';
import { CreateUserDto } from './dto/create-user.dto';
import { UpdateUserDto } from './dto/update-user.dto';
import { CurrentUser, Roles } from 'src/auth/auth.decorators';

@Controller('user')
@Roles('admin')
export class UserController {
  constructor(private readonly userService: UserService) {}

  @Get('me')
  @Roles('student', 'teacher', 'admin')
  findMe(@CurrentUser() user: { user_id: number }) {
    return this.userService.findOne(user.user_id);
  }

  @Patch('me')
  @Roles('student', 'teacher', 'admin')
  updateMe(
    @CurrentUser() user: { user_id: number },
    @Body() body: {
      name?: string;
      last_name?: string;
      phone?: string;
      document_type?: string;
      document_number?: string;
      password?: string;
    },
  ) {
    return this.userService.updateOwnProfile(user.user_id, body);
  }

  @Post()
  create(@Body() createUserDto: CreateUserDto) {
    return this.userService.create(createUserDto);
  }

  @Get()
  findAll() {
    return this.userService.findAll();
  }

  @Get('combo')
  getCombo() {
    return this.userService.getCombo();
  }

  @Get(':id')
  findOne(@Param('id', ParseIntPipe) id: number) {
    return this.userService.findOne(id);
  }

  @Patch(':id')
  update(
    @Param('id', ParseIntPipe) id: number,
    @Body() updateUserDto: UpdateUserDto,
  ) {
    return this.userService.update(id, updateUserDto);
  }

  @Delete(':id')
  remove(@Param('id', ParseIntPipe) id: number) {
    return this.userService.remove(id);
  }
}
