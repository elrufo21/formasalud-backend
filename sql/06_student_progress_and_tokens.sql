-- =============================================================================
-- 06_student_progress_and_tokens.sql
-- Seguimiento de progreso por lección del alumno (auth_refresh_tokens ya existe)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.lesson_completions (
    completion_id   BIGSERIAL PRIMARY KEY,
    enrollment_id   BIGINT NOT NULL REFERENCES public.enrollments(enrollment_id) ON DELETE CASCADE,
    lesson_id       BIGINT NOT NULL REFERENCES public.course_lessons(lesson_id) ON DELETE CASCADE,
    completed_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (enrollment_id, lesson_id)
);

CREATE INDEX IF NOT EXISTS idx_lesson_completions_enrollment
    ON public.lesson_completions (enrollment_id);
