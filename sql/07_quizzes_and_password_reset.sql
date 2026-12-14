-- =============================================================================
-- 07_quizzes_and_password_reset.sql
-- Preguntas de opción múltiple para evaluaciones y tokens de recuperación
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.assessment_questions (
    question_id         BIGSERIAL PRIMARY KEY,
    assessment_id       BIGINT NOT NULL REFERENCES public.assessment_configs(assessment_id) ON DELETE CASCADE,
    prompt              TEXT NOT NULL,
    options             JSONB NOT NULL,
    correct_option_id   VARCHAR(32) NOT NULL,
    points              NUMERIC(5, 2) NOT NULL DEFAULT 1.00 CHECK (points > 0),
    sort_order          SMALLINT NOT NULL DEFAULT 0,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_assessment_questions_assessment
    ON public.assessment_questions (assessment_id, sort_order, question_id);

CREATE TABLE IF NOT EXISTS public.password_reset_tokens (
    reset_id    BIGSERIAL PRIMARY KEY,
    user_id     BIGINT NOT NULL REFERENCES public.users(user_id) ON DELETE CASCADE,
    token_hash  VARCHAR(128) NOT NULL UNIQUE,
    expires_at  TIMESTAMPTZ NOT NULL,
    used_at     TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_password_reset_tokens_user
    ON public.password_reset_tokens (user_id);
