-- =============================================================================
-- FORMASALUD LMS — SCRIPT 01: EVOLUCIÓN ADITIVA DEL ESQUEMA (DDL)
-- Motor: PostgreSQL 18 | Esquema: public
-- Garantía: 100 % retrocompatible con los cursos, matrículas, pagos y
--           certificados existentes en producción. No elimina datos.
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. AMPLIACIÓN SEGURA DE TIPOS ENUM EXISTENTES
-- -----------------------------------------------------------------------------
ALTER TYPE public.enrollment_status ADD VALUE IF NOT EXISTS 'withdrawn';
ALTER TYPE public.enrollment_status ADD VALUE IF NOT EXISTS 'transferred';

-- -----------------------------------------------------------------------------
-- 2. TABLA DE AUDITORÍA TRANSVERSAL (Alimentada desde fnc_*)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.audit_logs (
    audit_id        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    actor_user_id   bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    actor_roles     jsonb NOT NULL DEFAULT '[]'::jsonb,
    function_name    character varying(80) NOT NULL,
    action_name     character varying(80) NOT NULL,
    entity_table    character varying(80) NOT NULL,
    entity_id       bigint NULL,
    previous_data   jsonb NULL,
    new_data        jsonb NULL,
    ip_address      character varying(64) NULL,
    created_at      timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_entity
    ON public.audit_logs (entity_table, entity_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_actor
    ON public.audit_logs (actor_user_id, created_at DESC);

-- -----------------------------------------------------------------------------
-- 3. VERSIONADO CURRICULAR DE CURSOS (course_versions)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.course_versions (
    version_id                          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    course_id                           bigint NOT NULL REFERENCES public.courses(course_id) ON DELETE CASCADE,
    version_code                        character varying(20) NOT NULL DEFAULT 'v1.0',
    title                               character varying(200) NOT NULL,
    notes                               text NULL,
    -- Carga horaria en dos ejes independientes (Modalidad vs. Naturaleza)
    total_academic_hours                numeric(6,2) NOT NULL DEFAULT 0 CHECK (total_academic_hours >= 0),
    synchronous_hours                   numeric(6,2) NOT NULL DEFAULT 0 CHECK (synchronous_hours >= 0),
    complementary_hours                 numeric(6,2) NOT NULL DEFAULT 0 CHECK (complementary_hours >= 0),
    theory_hours                        numeric(6,2) NOT NULL DEFAULT 0 CHECK (theory_hours >= 0),
    practice_hours                      numeric(6,2) NOT NULL DEFAULT 0 CHECK (practice_hours >= 0),
    duration_weeks                      smallint NULL CHECK (duration_weeks IS NULL OR duration_weeks > 0),
    recommended_frequency               character varying(160) NULL,
    -- Reglas configurables de aprobación académica
    grading_scale_max                   numeric(5,2) NOT NULL DEFAULT 20.00 CHECK (grading_scale_max > 0),
    min_passing_grade                   numeric(5,2) NULL CHECK (min_passing_grade IS NULL OR min_passing_grade >= 0),
    min_attendance_percent              numeric(5,2) NULL CHECK (min_attendance_percent IS NULL OR (min_attendance_percent >= 0 AND min_attendance_percent <= 100)),
    requires_all_practices_made_up      boolean NOT NULL DEFAULT false,
    makeup_counts_as_attendance         boolean NOT NULL DEFAULT true,
    requires_complementary_hours        boolean NOT NULL DEFAULT false,
    requires_critical_competencies      boolean NOT NULL DEFAULT false,
    issue_participation_on_academic_fail boolean NOT NULL DEFAULT false,
    min_attendance_for_participation    numeric(5,2) NULL DEFAULT 50.00 CHECK (min_attendance_for_participation IS NULL OR (min_attendance_for_participation >= 0 AND min_attendance_for_participation <= 100)),
    -- Estado del plan de estudios
    status                              character varying(20) NOT NULL DEFAULT 'draft'
                                        CHECK (status IN ('draft', 'published', 'superseded', 'archived')),
    published_at                        timestamp with time zone NULL,
    created_at                          timestamp with time zone NOT NULL DEFAULT now(),
    updated_at                          timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_course_version_code UNIQUE (course_id, version_code)
);

CREATE INDEX IF NOT EXISTS idx_course_versions_course
    ON public.course_versions (course_id, status);

DROP TRIGGER IF EXISTS trg_set_updated_at_course_versions ON public.course_versions;
CREATE TRIGGER trg_set_updated_at_course_versions
    BEFORE UPDATE ON public.course_versions
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- -----------------------------------------------------------------------------
-- 4. AMPLIACIÓN DE TABLA courses (Catálogo Comercial)
-- -----------------------------------------------------------------------------
ALTER TABLE public.courses
    ADD COLUMN IF NOT EXISTS program_type character varying(30) NOT NULL DEFAULT 'course'
        CHECK (program_type IN ('course', 'workshop', 'diploma', 'specialization', 'webinar')),
    ADD COLUMN IF NOT EXISTS delivery_mode character varying(30) NOT NULL DEFAULT 'virtual_async'
        CHECK (delivery_mode IN ('in_person', 'virtual_sync', 'virtual_async', 'hybrid')),
    ADD COLUMN IF NOT EXISTS target_audience character varying(250) NULL,
    ADD COLUMN IF NOT EXISTS active_version_id bigint NULL REFERENCES public.course_versions(version_id) ON DELETE SET NULL;

-- Backfill automático: Crear versión v1.0 para los cursos existentes que aún no tengan versión
INSERT INTO public.course_versions (
    course_id,
    version_code,
    title,
    status,
    published_at
)
SELECT
    c.course_id,
    'v1.0',
    c.title,
    CASE WHEN c.status = 'published' THEN 'published' ELSE 'draft' END,
    c.published_at
FROM public.courses c
WHERE NOT EXISTS (
    SELECT 1 FROM public.course_versions cv WHERE cv.course_id = c.course_id
);

-- Vincular active_version_id en los cursos existentes
UPDATE public.courses c
SET active_version_id = cv.version_id
FROM public.course_versions cv
WHERE cv.course_id = c.course_id
  AND cv.version_code = 'v1.0'
  AND c.active_version_id IS NULL;

-- -----------------------------------------------------------------------------
-- 5. ESTRUCTURA CURRICULAR: MÓDULOS, LECCIONES/CLASES Y ACTIVIDADES
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.course_modules (
    module_id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id      bigint NOT NULL REFERENCES public.course_versions(version_id) ON DELETE CASCADE,
    module_number   smallint NOT NULL CHECK (module_number > 0),
    title           character varying(200) NOT NULL,
    description     text NULL,
    sort_order      smallint NOT NULL DEFAULT 0,
    created_at      timestamp with time zone NOT NULL DEFAULT now(),
    updated_at      timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_course_module_number UNIQUE (version_id, module_number)
);

CREATE INDEX IF NOT EXISTS idx_course_modules_version
    ON public.course_modules (version_id, sort_order);

DROP TRIGGER IF EXISTS trg_set_updated_at_course_modules ON public.course_modules;
CREATE TRIGGER trg_set_updated_at_course_modules
    BEFORE UPDATE ON public.course_modules
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.course_lessons (
    lesson_id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id              bigint NOT NULL REFERENCES public.course_versions(version_id) ON DELETE CASCADE,
    module_id               bigint NULL REFERENCES public.course_modules(module_id) ON DELETE SET NULL,
    lesson_number           smallint NOT NULL CHECK (lesson_number > 0),
    week_number             smallint NULL CHECK (week_number IS NULL OR week_number > 0),
    month_number            smallint NULL CHECK (month_number IS NULL OR month_number > 0),
    title                   character varying(200) NOT NULL,
    summary                 text NULL,
    lesson_type             character varying(30) NOT NULL DEFAULT 'theory'
                            CHECK (lesson_type IN ('theory', 'practice', 'mixed', 'simulation', 'final_evaluation')),
    academic_hours          numeric(5,2) NOT NULL DEFAULT 0 CHECK (academic_hours >= 0),
    is_mandatory_practice   boolean NOT NULL DEFAULT false,
    syllabus_topics         jsonb NOT NULL DEFAULT '[]'::jsonb,
    required_materials      jsonb NOT NULL DEFAULT '[]'::jsonb,
    sort_order              smallint NOT NULL DEFAULT 0,
    created_at              timestamp with time zone NOT NULL DEFAULT now(),
    updated_at              timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_course_lesson_number UNIQUE (version_id, lesson_number)
);

CREATE INDEX IF NOT EXISTS idx_course_lessons_version
    ON public.course_lessons (version_id, sort_order, lesson_number);
CREATE INDEX IF NOT EXISTS idx_course_lessons_module
    ON public.course_lessons (module_id);

DROP TRIGGER IF EXISTS trg_set_updated_at_course_lessons ON public.course_lessons;
CREATE TRIGGER trg_set_updated_at_course_lessons
    BEFORE UPDATE ON public.course_lessons
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.learning_activities (
    activity_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id      bigint NOT NULL REFERENCES public.course_versions(version_id) ON DELETE CASCADE,
    module_id       bigint NULL REFERENCES public.course_modules(module_id) ON DELETE SET NULL,
    lesson_id       bigint NULL REFERENCES public.course_lessons(lesson_id) ON DELETE CASCADE,
    activity_type   character varying(30) NOT NULL
                    CHECK (activity_type IN (
                        'live_session',
                        'practice_workshop',
                        'simulation',
                        'video',
                        'reading',
                        'assignment',
                        'complementary_work',
                        'quiz',
                        'exam'
                    )),
    title           character varying(200) NOT NULL,
    instructions    text NULL,
    credit_hours    numeric(5,2) NOT NULL DEFAULT 0 CHECK (credit_hours >= 0),
    is_mandatory    boolean NOT NULL DEFAULT true,
    content_config  jsonb NOT NULL DEFAULT '{}'::jsonb,
    sort_order      smallint NOT NULL DEFAULT 0,
    created_at      timestamp with time zone NOT NULL DEFAULT now(),
    updated_at      timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_learning_activities_version
    ON public.learning_activities (version_id, module_id, lesson_id, sort_order);

DROP TRIGGER IF EXISTS trg_set_updated_at_learning_activities ON public.learning_activities;
CREATE TRIGGER trg_set_updated_at_learning_activities
    BEFORE UPDATE ON public.learning_activities
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.activity_prerequisites (
    activity_id             bigint NOT NULL REFERENCES public.learning_activities(activity_id) ON DELETE CASCADE,
    required_activity_id    bigint NOT NULL REFERENCES public.learning_activities(activity_id) ON DELETE CASCADE,
    created_at              timestamp with time zone NOT NULL DEFAULT now(),
    PRIMARY KEY (activity_id, required_activity_id),
    CONSTRAINT chk_no_self_prerequisite CHECK (activity_id <> required_activity_id)
);

-- Ampliación de course_resources para vincular recursos a versión, módulo, lección o actividad
ALTER TABLE public.course_resources
    ADD COLUMN IF NOT EXISTS version_id bigint NULL REFERENCES public.course_versions(version_id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS module_id bigint NULL REFERENCES public.course_modules(module_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS lesson_id bigint NULL REFERENCES public.course_lessons(lesson_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS activity_id bigint NULL REFERENCES public.learning_activities(activity_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS description text NULL;

-- -----------------------------------------------------------------------------
-- 6. PROMOCIONES / EDICIONES (course_cohorts) Y SESIONES PROGRAMADAS (cohort_sessions)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.course_cohorts (
    cohort_id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    course_id           bigint NOT NULL REFERENCES public.courses(course_id) ON DELETE RESTRICT,
    version_id          bigint NOT NULL REFERENCES public.course_versions(version_id) ON DELETE RESTRICT,
    cohort_code         character varying(40) NOT NULL,
    name                character varying(160) NOT NULL,
    delivery_mode       character varying(30) NOT NULL DEFAULT 'in_person'
                        CHECK (delivery_mode IN ('in_person', 'virtual_sync', 'virtual_async', 'hybrid')),
    start_date          date NULL,
    end_date            date NULL,
    schedule_summary    character varying(200) NULL,
    venue_name          character varying(160) NULL,
    venue_address       text NULL,
    meeting_link        text NULL,
    max_capacity        integer NULL CHECK (max_capacity IS NULL OR max_capacity > 0),
    price_override      numeric(10,2) NULL CHECK (price_override IS NULL OR price_override >= 0),
    status              character varying(20) NOT NULL DEFAULT 'planned'
                        CHECK (status IN ('planned', 'enrolling', 'in_progress', 'completed', 'cancelled')),
    created_at          timestamp with time zone NOT NULL DEFAULT now(),
    updated_at          timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_course_cohort_code UNIQUE (course_id, cohort_code)
);

CREATE INDEX IF NOT EXISTS idx_course_cohorts_course
    ON public.course_cohorts (course_id, status);

DROP TRIGGER IF EXISTS trg_set_updated_at_course_cohorts ON public.course_cohorts;
CREATE TRIGGER trg_set_updated_at_course_cohorts
    BEFORE UPDATE ON public.course_cohorts
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.cohort_sessions (
    cohort_session_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cohort_id           bigint NOT NULL REFERENCES public.course_cohorts(cohort_id) ON DELETE CASCADE,
    lesson_id           bigint NOT NULL REFERENCES public.course_lessons(lesson_id) ON DELETE RESTRICT,
    teacher_user_id     bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    session_number      smallint NOT NULL CHECK (session_number > 0),
    title_override      character varying(200) NULL,
    starts_at           timestamp with time zone NULL,
    ends_at             timestamp with time zone NULL,
    original_starts_at  timestamp with time zone NULL,
    room_or_link        text NULL,
    equipment_notes     text NULL,
    status              character varying(20) NOT NULL DEFAULT 'scheduled'
                        CHECK (status IN ('scheduled', 'in_progress', 'completed', 'rescheduled', 'cancelled')),
    created_at          timestamp with time zone NOT NULL DEFAULT now(),
    updated_at          timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_cohort_session_lesson UNIQUE (cohort_id, lesson_id)
);

CREATE INDEX IF NOT EXISTS idx_cohort_sessions_cohort
    ON public.cohort_sessions (cohort_id, session_number);
CREATE INDEX IF NOT EXISTS idx_cohort_sessions_teacher
    ON public.cohort_sessions (teacher_user_id, starts_at);

DROP TRIGGER IF EXISTS trg_set_updated_at_cohort_sessions ON public.cohort_sessions;
CREATE TRIGGER trg_set_updated_at_cohort_sessions
    BEFORE UPDATE ON public.cohort_sessions
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- -----------------------------------------------------------------------------
-- 7. EVALUACIONES, RÚBRICAS / CHECKLISTS Y ENTREGAS / CALIFICACIONES
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.assessment_configs (
    assessment_id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id              bigint NOT NULL REFERENCES public.course_versions(version_id) ON DELETE CASCADE,
    parent_assessment_id    bigint NULL REFERENCES public.assessment_configs(assessment_id) ON DELETE CASCADE,
    module_id               bigint NULL REFERENCES public.course_modules(module_id) ON DELETE SET NULL,
    lesson_id               bigint NULL REFERENCES public.course_lessons(lesson_id) ON DELETE SET NULL,
    activity_id             bigint NULL REFERENCES public.learning_activities(activity_id) ON DELETE SET NULL,
    code                    character varying(50) NOT NULL,
    title                   character varying(200) NOT NULL,
    description             text NULL,
    assessment_type         character varying(30) NOT NULL
                            CHECK (assessment_type IN (
                                'group',
                                'written_exam',
                                'practical_checklist',
                                'simulation',
                                'final_station',
                                'attitude',
                                'critical_competency',
                                'quiz'
                            )),
    weight_percent          numeric(5,2) NOT NULL DEFAULT 0 CHECK (weight_percent >= 0 AND weight_percent <= 100),
    max_score               numeric(5,2) NOT NULL DEFAULT 20.00 CHECK (max_score > 0),
    min_passing_score       numeric(5,2) NULL CHECK (min_passing_score IS NULL OR min_passing_score >= 0),
    is_critical_gatekeeper  boolean NOT NULL DEFAULT false,
    max_attempts            smallint NOT NULL DEFAULT 1 CHECK (max_attempts >= 1),
    sort_order              smallint NOT NULL DEFAULT 0,
    created_at              timestamp with time zone NOT NULL DEFAULT now(),
    updated_at              timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_assessment_version_code UNIQUE (version_id, code)
);

CREATE INDEX IF NOT EXISTS idx_assessment_configs_version
    ON public.assessment_configs (version_id, parent_assessment_id, sort_order);

DROP TRIGGER IF EXISTS trg_set_updated_at_assessment_configs ON public.assessment_configs;
CREATE TRIGGER trg_set_updated_at_assessment_configs
    BEFORE UPDATE ON public.assessment_configs
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.assessment_rubric_criteria (
    criterion_id        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    assessment_id       bigint NOT NULL REFERENCES public.assessment_configs(assessment_id) ON DELETE CASCADE,
    code                character varying(40) NULL,
    title               character varying(250) NOT NULL,
    description         text NULL,
    max_points          numeric(5,2) NULL CHECK (max_points IS NULL OR max_points >= 0),
    is_mandatory_step   boolean NOT NULL DEFAULT false,
    sort_order          smallint NOT NULL DEFAULT 0,
    created_at          timestamp with time zone NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_rubric_criteria_assessment
    ON public.assessment_rubric_criteria (assessment_id, sort_order);

-- -----------------------------------------------------------------------------
-- 8. EVOLUCIÓN DE MATRÍCULAS (enrollments), PAGOS (payments) Y CERTIFICADOS
-- -----------------------------------------------------------------------------
ALTER TABLE public.enrollments
    ADD COLUMN IF NOT EXISTS version_id bigint NULL REFERENCES public.course_versions(version_id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS cohort_id bigint NULL REFERENCES public.course_cohorts(cohort_id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS payment_summary_status character varying(30) NOT NULL DEFAULT 'pending'
        CHECK (payment_summary_status IN ('pending', 'partial', 'paid', 'exempt')),
    ADD COLUMN IF NOT EXISTS academic_status character varying(40) NOT NULL DEFAULT 'in_progress'
        CHECK (academic_status IN ('in_progress', 'approved', 'failed_eligible_participation', 'failed', 'withdrawn')),
    ADD COLUMN IF NOT EXISTS attendance_percent numeric(5,2) NULL,
    ADD COLUMN IF NOT EXISTS all_mandatory_practices_completed boolean NULL,
    ADD COLUMN IF NOT EXISTS complementary_hours_done numeric(6,2) NOT NULL DEFAULT 0 CHECK (complementary_hours_done >= 0),
    ADD COLUMN IF NOT EXISTS final_grade numeric(5,2) NULL,
    ADD COLUMN IF NOT EXISTS critical_competencies_passed boolean NULL,
    ADD COLUMN IF NOT EXISTS transferred_from_id bigint NULL REFERENCES public.enrollments(enrollment_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS notes text NULL;

-- Backfill de version_id y estados en matrículas históricas existentes
UPDATE public.enrollments e
SET version_id = c.active_version_id,
    payment_summary_status = CASE
        WHEN c.price = 0 THEN 'exempt'
        WHEN EXISTS (
            SELECT 1 FROM public.payments p
            WHERE p.enrollment_id = e.enrollment_id
              AND p.status = 'completed'
        ) THEN 'paid'
        WHEN e.certificate_status = 'issued' THEN 'paid'
        ELSE 'pending'
    END,
    academic_status = CASE
        WHEN e.status = 'completed' OR e.certificate_status = 'issued' THEN 'approved'
        ELSE 'in_progress'
    END
FROM public.courses c
WHERE c.course_id = e.course_id
  AND e.version_id IS NULL;

-- Reemplazar la restricción rígida uq_enrollment_course_student por índices parciales que soportan múltiples promociones
ALTER TABLE public.enrollments
    DROP CONSTRAINT IF EXISTS uq_enrollment_course_student;

CREATE UNIQUE INDEX IF NOT EXISTS uq_enrollment_course_student_no_cohort
    ON public.enrollments (course_id, student_id)
    WHERE cohort_id IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_enrollment_cohort_student
    ON public.enrollments (cohort_id, student_id)
    WHERE cohort_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_enrollments_cohort
    ON public.enrollments (cohort_id);


-- Evolución de payments para permitir cuotas (installments)
ALTER TABLE public.payments
    ADD COLUMN IF NOT EXISTS installment_number smallint NOT NULL DEFAULT 1 CHECK (installment_number >= 1),
    ADD COLUMN IF NOT EXISTS receipt_url text NULL,
    ADD COLUMN IF NOT EXISTS verified_by bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS notes text NULL;

DROP INDEX IF EXISTS public.uq_payment_completed_type_per_enrollment;
CREATE UNIQUE INDEX IF NOT EXISTS uq_payment_completed_type_per_enrollment
    ON public.payments (enrollment_id, payment_type, installment_number)
    WHERE (status = 'completed'::public.payment_status);


-- Evolución de certificates con campos de snapshot inmutable
ALTER TABLE public.certificates
    ADD COLUMN IF NOT EXISTS snapshot_hours numeric(6,2) NULL,
    ADD COLUMN IF NOT EXISTS snapshot_hours_unit character varying(40) NULL,
    ADD COLUMN IF NOT EXISTS snapshot_date_text character varying(160) NULL,
    ADD COLUMN IF NOT EXISTS snapshot_final_grade numeric(5,2) NULL,
    ADD COLUMN IF NOT EXISTS snapshot_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS revoked_at timestamp with time zone NULL,
    ADD COLUMN IF NOT EXISTS revoked_reason text NULL;

-- Backfill de snapshot en certificados históricos desde certificate_templates.config_json
UPDATE public.certificates cert
SET snapshot_hours = CASE
        WHEN (t.config_json->>'hours') ~ '^[0-9]+(\.[0-9]+)?$' THEN (t.config_json->>'hours')::numeric
        ELSE NULL
    END,
    snapshot_hours_unit = t.config_json->>'hours_unit',
    snapshot_date_text = t.config_json->>'course_date_text'
FROM public.course_certificate_config cfg
JOIN public.certificate_templates t ON t.template_id = cfg.template_id
WHERE cfg.course_certificate_config_id = cert.course_certificate_config_id
  AND cert.snapshot_hours IS NULL;

-- -----------------------------------------------------------------------------
-- 9. ASISTENCIAS, RECUPERACIONES, CALIFICACIONES Y PROGRESO DEL ESTUDIANTE
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.session_attendance (
    attendance_id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    enrollment_id       bigint NOT NULL REFERENCES public.enrollments(enrollment_id) ON DELETE RESTRICT,
    cohort_session_id   bigint NOT NULL REFERENCES public.cohort_sessions(cohort_session_id) ON DELETE RESTRICT,
    status              character varying(20) NOT NULL DEFAULT 'present'
                        CHECK (status IN ('present', 'late', 'absent', 'excused')),
    requires_makeup     boolean NOT NULL DEFAULT false,
    makeup_status       character varying(20) NOT NULL DEFAULT 'not_required'
                        CHECK (makeup_status IN ('not_required', 'pending', 'completed')),
    makeup_at           timestamp with time zone NULL,
    makeup_notes        text NULL,
    makeup_verified_by  bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    notes               text NULL,
    recorded_by         bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    recorded_at         timestamp with time zone NOT NULL DEFAULT now(),
    updated_at          timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_session_attendance_enrollment UNIQUE (enrollment_id, cohort_session_id)
);

CREATE INDEX IF NOT EXISTS idx_session_attendance_session
    ON public.session_attendance (cohort_session_id, status);
CREATE INDEX IF NOT EXISTS idx_session_attendance_enrollment
    ON public.session_attendance (enrollment_id);

DROP TRIGGER IF EXISTS trg_set_updated_at_session_attendance ON public.session_attendance;
CREATE TRIGGER trg_set_updated_at_session_attendance
    BEFORE UPDATE ON public.session_attendance
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.assessment_submissions (
    submission_id       bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    enrollment_id       bigint NOT NULL REFERENCES public.enrollments(enrollment_id) ON DELETE RESTRICT,
    assessment_id       bigint NOT NULL REFERENCES public.assessment_configs(assessment_id) ON DELETE RESTRICT,
    attempt_number      smallint NOT NULL DEFAULT 1 CHECK (attempt_number >= 1),
    is_official_grade   boolean NOT NULL DEFAULT true,
    score               numeric(5,2) NULL CHECK (score IS NULL OR score >= 0),
    passed              boolean NULL,
    rubric_evaluation   jsonb NOT NULL DEFAULT '[]'::jsonb,
    submission_payload  jsonb NOT NULL DEFAULT '{}'::jsonb,
    feedback            text NULL,
    graded_by           bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    graded_at           timestamp with time zone NULL,
    created_at          timestamp with time zone NOT NULL DEFAULT now(),
    updated_at          timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_submission_enrollment_attempt UNIQUE (enrollment_id, assessment_id, attempt_number)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_submission_official_grade
    ON public.assessment_submissions (enrollment_id, assessment_id)
    WHERE is_official_grade = true;

CREATE INDEX IF NOT EXISTS idx_submissions_enrollment
    ON public.assessment_submissions (enrollment_id);

DROP TRIGGER IF EXISTS trg_set_updated_at_assessment_submissions ON public.assessment_submissions;
CREATE TRIGGER trg_set_updated_at_assessment_submissions
    BEFORE UPDATE ON public.assessment_submissions
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();


CREATE TABLE IF NOT EXISTS public.enrollment_activity_progress (
    progress_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    enrollment_id   bigint NOT NULL REFERENCES public.enrollments(enrollment_id) ON DELETE RESTRICT,
    activity_id     bigint NOT NULL REFERENCES public.learning_activities(activity_id) ON DELETE RESTRICT,
    status          character varying(20) NOT NULL DEFAULT 'not_started'
                    CHECK (status IN ('not_started', 'in_progress', 'submitted', 'completed')),
    credited_hours  numeric(5,2) NOT NULL DEFAULT 0 CHECK (credited_hours >= 0),
    evidence_url    text NULL,
    notes           text NULL,
    completed_at    timestamp with time zone NULL,
    verified_by     bigint NULL REFERENCES public.users(user_id) ON DELETE SET NULL,
    created_at      timestamp with time zone NOT NULL DEFAULT now(),
    updated_at      timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_enrollment_activity_progress UNIQUE (enrollment_id, activity_id)
);

CREATE INDEX IF NOT EXISTS idx_activity_progress_enrollment
    ON public.enrollment_activity_progress (enrollment_id, status);

DROP TRIGGER IF EXISTS trg_set_updated_at_activity_progress ON public.enrollment_activity_progress;
CREATE TRIGGER trg_set_updated_at_activity_progress
    BEFORE UPDATE ON public.enrollment_activity_progress
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- -----------------------------------------------------------------------------
-- 10. PERMISOS PARA EL ROL DE APLICACIÓN (formasalud_user)
-- -----------------------------------------------------------------------------
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO formasalud_user;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO formasalud_user;

COMMIT;
