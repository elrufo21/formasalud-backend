export class CreateVoucherDto {
  course_id: number;
  payment_type: 'course' | 'certificate';
  amount?: number;
  quantity?: number;
  custom_code?: string;
  notes?: string;
}

export class RedeemVoucherDto {
  code: string;
  course_id: number;
  payment_type: 'course' | 'certificate';
}
