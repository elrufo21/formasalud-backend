import { Module } from '@nestjs/common';
import { CourseService } from './course.service';
import { CourseController } from './course.controller';
import { PublicCourseController } from './public-course.controller';
import { ExecuteModule } from '../execute/execute.module';

@Module({
  imports: [ExecuteModule],
  controllers: [CourseController, PublicCourseController],
  providers: [CourseService],
  exports: [CourseService],
})
export class CourseModule {}
