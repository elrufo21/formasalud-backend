-- =============================================================================
-- 05_payment_vouchers.sql
-- Tabla de códigos / vouchers de pago de un solo uso (desarrollo / Yape manual)
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.payment_vouchers (
    voucher_id              BIGSERIAL PRIMARY KEY,
    code                    VARCHAR(64) NOT NULL UNIQUE,
    course_id               BIGINT NOT NULL REFERENCES public.courses(course_id) ON DELETE RESTRICT,
    payment_type            public.payment_type_enum NOT NULL CHECK (payment_type IN ('course', 'certificate')),
    amount                  NUMERIC(10, 2) NOT NULL CHECK (amount >= 0),
    currency                VARCHAR(10) NOT NULL DEFAULT 'PEN',
    status                  VARCHAR(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'redeemed', 'revoked')),
    created_by              BIGINT REFERENCES public.users(user_id) ON DELETE SET NULL,
    redeemed_by             BIGINT REFERENCES public.users(user_id) ON DELETE SET NULL,
    redeemed_enrollment_id  BIGINT REFERENCES public.enrollments(enrollment_id) ON DELETE SET NULL,
    redeemed_payment_id     BIGINT REFERENCES public.payments(payment_id) ON DELETE SET NULL,
    notes                   TEXT,
    created_at              TIMESTAMPTZ NOT NULL DEFAULT now(),
    redeemed_at             TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_payment_vouchers_course_status
    ON public.payment_vouchers (course_id, status);

CREATE INDEX IF NOT EXISTS idx_payment_vouchers_redeemed_by
    ON public.payment_vouchers (redeemed_by);
