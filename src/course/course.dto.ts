export type CourseResourceType = 'video' | 'pdf' | 'link' | 'quiz' | 'other';
export type CertificateType = 'participation' | 'approval';
export type ProgramType =
  | 'course'
  | 'workshop'
  | 'diploma'
  | 'specialization'
  | 'webinar';
export type DeliveryMode =
  | 'in_person'
  | 'virtual_sync'
  | 'virtual_async'
  | 'hybrid';
export type LessonType =
  | 'theory'
  | 'practice'
  | 'mixed'
  | 'simulation'
  | 'final_evaluation';
export type AssessmentType =
  | 'group'
  | 'written_exam'
  | 'practical_checklist'
  | 'simulation'
  | 'final_station'
  | 'attitude'
  | 'critical_competency'
  | 'quiz';

export interface CreateCourseResourceDto {
  resource_type: CourseResourceType;
  title: string;
  file_url?: string | null;
  sort_order?: number;
}

export interface CreateCourseCertificateConfigDto {
  certificate_type: CertificateType;
  template_id: number;
  price?: number | null;
}

export class CreateCourseDto {
  title!: string;
  slug!: string;
  short_description?: string;
  description?: string;
  program_type?: ProgramType;
  delivery_mode?: DeliveryMode;
  target_audience?: string;
  price?: number;
  certificate_included?: boolean;
  certificate_price?: number;
  thumbnail_url?: string | null;
  // Metadatos curriculares de la versión activa
  total_academic_hours?: number;
  synchronous_hours?: number;
  complementary_hours?: number;
  theory_hours?: number;
  practice_hours?: number;
  duration_weeks?: number | null;
  recommended_frequency?: string | null;
  min_passing_grade?: number | null;
  min_attendance_percent?: number | null;
  requires_all_practices_made_up?: boolean;
  makeup_counts_as_attendance?: boolean;
  requires_complementary_hours?: boolean;
  requires_critical_competencies?: boolean;
  issue_participation_on_academic_fail?: boolean;
  // Relaciones
  teacher_ids?: number[];
  resources?: CreateCourseResourceDto[];
  certificate_configs?: CreateCourseCertificateConfigDto[];
  status?: 'draft' | 'published' | 'archived';
}

export class SaveCourseModuleDto {
  course_id?: number;
  version_id?: number;
  module_id?: number;
  module_number!: number;
  title!: string;
  description?: string;
  sort_order?: number;
}

export class SaveCourseLessonDto {
  course_id?: number;
  version_id?: number;
  lesson_id?: number;
  module_id?: number | null;
  lesson_number!: number;
  week_number?: number | null;
  month_number?: number | null;
  title!: string;
  summary?: string;
  lesson_type?: LessonType;
  academic_hours?: number;
  is_mandatory_practice?: boolean;
  syllabus_topics?: string[];
  required_materials?: string[];
  sort_order?: number;
}

export class SaveCourseAssessmentDto {
  course_id?: number;
  version_id?: number;
  assessment_id?: number;
  parent_assessment_id?: number | null;
  module_id?: number | null;
  lesson_id?: number | null;
  code!: string;
  title!: string;
  description?: string;
  assessment_type?: AssessmentType;
  weight_percent?: number;
  max_score?: number;
  min_passing_score?: number | null;
  is_critical_gatekeeper?: boolean;
  max_attempts?: number;
  sort_order?: number;
}

export class SaveCourseCohortDto {
  course_id!: number;
  version_id?: number;
  cohort_code!: string;
  name!: string;
  delivery_mode?: DeliveryMode;
  start_date?: string | null;
  end_date?: string | null;
  schedule_summary?: string | null;
  venue_name?: string | null;
  venue_address?: string | null;
  meeting_link?: string | null;
  max_capacity?: number | null;
  price_override?: number | null;
  status?: 'planned' | 'enrolling' | 'in_progress' | 'completed' | 'cancelled';
}

export class UpdateCohortSessionDto {
  teacher_user_id?: number | null;
  starts_at?: string | null;
  ends_at?: string | null;
  room_or_link?: string | null;
  status?: 'scheduled' | 'in_progress' | 'completed' | 'rescheduled' | 'cancelled';
}

export class CreateCourseEnrollmentDto {
  course_id?: number;
  cohort_id?: number | null;
  student_id!: number;
  status?: 'active' | 'completed' | 'cancelled' | 'withdrawn';
}

export class RecordSessionAttendanceDto {
  records!: {
    enrollment_id: number;
    status: 'present' | 'late' | 'absent' | 'excused';
    notes?: string;
  }[];
}

export class RecordSessionMakeupDto {
  enrollment_id!: number;
  makeup_notes?: string;
}

export class GradeEnrollmentAssessmentDto {
  assessment_id!: number;
  score?: number | null;
  passed?: boolean;
  feedback?: string;
}

export class RecalculateEnrollmentDto {
  complementary_hours_done?: number;
  close_evaluation?: boolean;
}
