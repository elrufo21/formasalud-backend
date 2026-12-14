import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';

import { DatabaseModule } from './database/database.module';
import { ExecuteModule } from './execute/execute.module';
import { UsersModule } from './user/user.module';
import { CourseModule } from './course/course.module';
import { CertificateModule } from './certificate/certificate.module';
import { AuthModule } from './auth/auth.module';
import { UploadModule } from './upload/upload.module';
import { TeacherModule } from './teacher/teacher.module';
import { PaymentModule } from './payment/payment.module';
import { MailModule } from './mail/mail.module';

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
    }),

    DatabaseModule,
    ExecuteModule,
    MailModule,
    UsersModule,
    CourseModule,
    CertificateModule,
    AuthModule,
    UploadModule,
    TeacherModule,
    PaymentModule,
  ],
})
export class AppModule {}
