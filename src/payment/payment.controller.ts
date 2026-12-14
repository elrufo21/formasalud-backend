import {
  Body,
  Controller,
  Get,
  Param,
  ParseIntPipe,
  Patch,
  Post,
} from '@nestjs/common';
import { CurrentUser, Roles } from 'src/auth/auth.decorators';
import { CreateVoucherDto, RedeemVoucherDto } from './payment.dto';
import { PaymentService } from './payment.service';

@Controller('payment')
@Roles('admin')
export class PaymentController {
  constructor(private readonly paymentService: PaymentService) {}

  @Get('mine')
  @Roles('student', 'admin')
  getMyPayments(@CurrentUser() user: { user_id: number }) {
    return this.paymentService.getMyPayments(user.user_id);
  }

  @Get('admin/summary')
  getAdminSummary() {
    return this.paymentService.getAdminSummary();
  }

  @Post('vouchers')
  createVouchers(
    @Body() dto: CreateVoucherDto,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.paymentService.createVouchers(dto, user.user_id);
  }

  @Patch('vouchers/:voucherId/revoke')
  revokeVoucher(@Param('voucherId', ParseIntPipe) voucherId: number) {
    return this.paymentService.revokeVoucher(voucherId);
  }

  @Post('redeem')
  @Roles('student', 'admin')
  redeemVoucher(
    @Body() dto: RedeemVoucherDto,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.paymentService.redeemVoucher(dto, user.user_id);
  }
}
