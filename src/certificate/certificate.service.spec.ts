import { CertificateService } from './certificate.service';
import { ExecuteService } from '../execute/execute.service';

jest.mock('../execute/execute.service', () => ({ ExecuteService: class {} }));

it('returns each issued certificate with its linked model and course metadata via fnc_certificates', async () => {
  const execute = {
    execute: jest.fn().mockResolvedValue([
      {
        certificate_code: 'REG-0075-2026',
        course_title: 'Triaje',
        template_key: 'triaje-fisiouci',
        hours: 2,
        course_date_text: '06 de octubre de 2026',
      },
      {
        certificate_code: 'REG-0076-2026',
        course_title: 'Obstetricia',
        template_key: 'formasalud-classic',
        hours: 3,
        course_date_text: '07 de octubre de 2026',
      },
    ]),
  };
  const service = new CertificateService(execute as unknown as ExecuteService);

  expect(await service.findAll()).toEqual([
    expect.objectContaining({
      certificate_code: 'REG-0075-2026',
      template_key: 'triaje-fisiouci',
      hours: 2,
    }),
    expect.objectContaining({
      certificate_code: 'REG-0076-2026',
      template_key: 'formasalud-classic',
      hours: 3,
    }),
  ]);
  expect(execute.execute).toHaveBeenCalledWith('certificates', 's');
});
