import { Module } from '@nestjs/common';
import { ExecuteModule } from '../execute/execute.module';
import { TeacherController } from './teacher.controller';
import { TeacherService } from './teacher.service';

@Module({
  imports: [ExecuteModule],
  controllers: [TeacherController],
  providers: [TeacherService],
})
export class TeacherModule {}
