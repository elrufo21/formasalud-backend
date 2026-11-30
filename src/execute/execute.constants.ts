export const DATABASE_FUNCTIONS = {
  users: 'fnc_users',
  teachers: 'fnc_teachers',
  courses: 'fnc_courses',
  curriculum: 'fnc_curriculum',
  cohorts: 'fnc_cohorts',
  enrollments: 'fnc_enrollments',
  payments: 'fnc_payments',
  attendance: 'fnc_attendance',
  assessments: 'fnc_assessments',
  academic_progress: 'fnc_academic_progress',
  certificates: 'fnc_certificates',
  auth: 'fnc_authenticate',
} as const;

export type DatabaseFunctionKey = keyof typeof DATABASE_FUNCTIONS;
