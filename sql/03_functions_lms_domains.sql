-- =============================================================================
-- FORMASALUD LMS — SCRIPT 03: FUNCIONES PL/pgSQL DE DOMINIOS LMS Y ROUTER
-- Funciones: fnc_curriculum, fnc_cohorts, fnc_enrollments, fnc_payments,
--            fnc_attendance, fnc_assessments, fnc_academic_progress, fnc_execute
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. MOTOR DE PROGRESO Y CÁLCULO ACADÉMICO: public.fnc_academic_progress
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_academic_progress(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result                        jsonb;
    v_enrollment_id                 bigint;
    v_activity_id                   bigint;
    v_Enrollment                    record;
    v_version                       record;
    v_total_sessions                integer := 0;
    v_effective_attended            integer := 0;
    v_pending_practice_makeups      integer := 0;
    v_attendance_pct                numeric(5,2) := 100.00;
    v_all_practices_ok              boolean := true;
    v_comp_hours                    numeric(6,2) := 0;
    v_final_grade                   numeric(5,2) := 0;
    v_total_gatekeepers             integer := 0;
    v_passed_gatekeepers            integer := 0;
    v_critical_ok                   boolean := true;
    v_graded_items_count            integer := 0;
    v_new_academic_status           character varying(40);
BEGIN

    ----------------------------------------------------------------------------
    -- A. COMPLETAR ACTIVIDAD / ACREDITAR HORAS COMPLEMENTARIAS ('complete_activity')
    ----------------------------------------------------------------------------
    IF p_action = 'complete_activity' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        v_activity_id   := (p_data->>'activity_id')::bigint;

        IF v_enrollment_id IS NULL OR v_activity_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id y activity_id son obligatorios' USING ERRCODE = 'P0400';
        END IF;

        INSERT INTO public.enrollment_activity_progress (
            enrollment_id,
            activity_id,
            status,
            credited_hours,
            evidence_url,
            notes,
            completed_at,
            verified_by
        )
        SELECT
            v_enrollment_id,
            la.activity_id,
            COALESCE(NULLIF(TRIM(p_data->>'status'), ''), 'completed'),
            COALESCE((p_data->>'credited_hours')::numeric, la.credit_hours),
            NULLIF(TRIM(p_data->>'evidence_url'), ''),
            NULLIF(TRIM(p_data->>'notes'), ''),
            now(),
            (p_context->>'actor_user_id')::bigint
        FROM public.learning_activities la
        WHERE la.activity_id = v_activity_id
        ON CONFLICT (enrollment_id, activity_id) DO UPDATE SET
            status         = EXCLUDED.status,
            credited_hours = EXCLUDED.credited_hours,
            evidence_url   = COALESCE(EXCLUDED.evidence_url, enrollment_activity_progress.evidence_url),
            notes          = COALESCE(EXCLUDED.notes, enrollment_activity_progress.notes),
            completed_at   = now(),
            verified_by    = EXCLUDED.verified_by,
            updated_at     = now();

        v_result := public.fnc_academic_progress(
            'recalculate_enrollment',
            jsonb_build_object('enrollment_id', v_enrollment_id),
            p_context
        );


    ----------------------------------------------------------------------------
    -- B. RECALCULAR ESTADO ACADÉMICO DE UNA MATRÍCULA ('recalculate_enrollment')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'recalculate_enrollment' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        IF v_enrollment_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id es obligatorio para recalcular progreso' USING ERRCODE = 'P0400';
        END IF;

        SELECT * INTO v_Enrollment
        FROM public.enrollments
        WHERE enrollment_id = v_enrollment_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Matrícula no encontrada' USING ERRCODE = 'P0404';
        END IF;

        SELECT * INTO v_version
        FROM public.course_versions
        WHERE version_id = COALESCE(
            v_Enrollment.version_id,
            (SELECT active_version_id FROM public.courses WHERE course_id = v_Enrollment.course_id)
        );

        -- 1. Cálculo de Asistencia y Recuperación de Prácticas Obligatorias
        IF v_Enrollment.cohort_id IS NOT NULL THEN
            SELECT count(*)::integer
            INTO v_total_sessions
            FROM public.cohort_sessions cs
            WHERE cs.cohort_id = v_Enrollment.cohort_id
              AND cs.status <> 'cancelled';

            IF v_total_sessions > 0 THEN
                SELECT count(*)::integer
                INTO v_effective_attended
                FROM public.cohort_sessions cs
                JOIN public.session_attendance sa
                  ON sa.cohort_session_id = cs.cohort_session_id
                 AND sa.enrollment_id = v_enrollment_id
                WHERE cs.cohort_id = v_Enrollment.cohort_id
                  AND cs.status <> 'cancelled'
                  AND (
                      sa.status IN ('present', 'late', 'excused')
                      OR (
                          COALESCE(v_version.makeup_counts_as_attendance, true) = true
                          AND sa.makeup_status = 'completed'
                      )
                  );

                v_attendance_pct := ROUND((v_effective_attended::numeric / v_total_sessions::numeric) * 100.0, 2);
            END IF;

            -- Verificar si alguna clase práctica obligatoria estuvo ausente y aún no fue recuperada
            SELECT count(*)::integer
            INTO v_pending_practice_makeups
            FROM public.cohort_sessions cs
            JOIN public.course_lessons cl ON cl.lesson_id = cs.lesson_id
            LEFT JOIN public.session_attendance sa
              ON sa.cohort_session_id = cs.cohort_session_id
             AND sa.enrollment_id = v_enrollment_id
            WHERE cs.cohort_id = v_Enrollment.cohort_id
              AND cs.status = 'completed'
              AND cl.is_mandatory_practice = true
              AND COALESCE(sa.status, 'absent') IN ('absent', 'excused')
              AND COALESCE(sa.makeup_status, 'pending') <> 'completed';

            v_all_practices_ok := (v_pending_practice_makeups = 0);
        END IF;

        -- 2. Cálculo de Horas Complementarias Acreditadas
        SELECT COALESCE(SUM(eap.credited_hours), v_Enrollment.complementary_hours_done, 0)
        INTO v_comp_hours
        FROM public.enrollment_activity_progress eap
        JOIN public.learning_activities la ON la.activity_id = eap.activity_id
        WHERE eap.enrollment_id = v_enrollment_id
          AND eap.status = 'completed'
          AND la.activity_type IN ('complementary_work', 'assignment', 'reading', 'video', 'quiz');

        IF (p_data->>'complementary_hours_done') IS NOT NULL THEN
            v_comp_hours := (p_data->>'complementary_hours_done')::numeric;
        END IF;

        -- 3. Cálculo de Promedio Ponderado sobre la escala (20.00)
        --    Soporta grupos padre (ej. 35%, 25%, 10%, 25%, 5%) con instrumentos hijos
        WITH group_scores AS (
            SELECT
                grp.assessment_id AS group_id,
                grp.weight_percent AS group_weight,
                CASE
                    WHEN EXISTS (
                        SELECT 1 FROM public.assessment_configs child
                        WHERE child.parent_assessment_id = grp.assessment_id
                          AND child.is_critical_gatekeeper = false
                    ) THEN (
                        SELECT
                            CASE
                                WHEN SUM(child.weight_percent) > 0 THEN
                                    SUM(COALESCE(sub.score, 0) * child.weight_percent) / SUM(child.weight_percent)
                                ELSE
                                    AVG(COALESCE(sub.score, 0))
                            END
                        FROM public.assessment_configs child
                        LEFT JOIN public.assessment_submissions sub
                          ON sub.assessment_id = child.assessment_id
                         AND sub.enrollment_id = v_enrollment_id
                         AND sub.is_official_grade = true
                        WHERE child.parent_assessment_id = grp.assessment_id
                          AND child.is_critical_gatekeeper = false
                    )
                    ELSE (
                        SELECT COALESCE(sub.score, 0)
                        FROM public.assessment_submissions sub
                        WHERE sub.assessment_id = grp.assessment_id
                          AND sub.enrollment_id = v_enrollment_id
                          AND sub.is_official_grade = true
                    )
                END AS computed_group_score
            FROM public.assessment_configs grp
            WHERE grp.version_id = v_version.version_id
              AND grp.parent_assessment_id IS NULL
              AND grp.is_critical_gatekeeper = false
              AND grp.weight_percent > 0
        )
        SELECT
            COALESCE(ROUND(SUM(computed_group_score * (group_weight / 100.0)), 2), 0)
        INTO v_final_grade
        FROM group_scores;

        SELECT count(*)::integer
        INTO v_graded_items_count
        FROM public.assessment_submissions sub
        WHERE sub.enrollment_id = v_enrollment_id
          AND sub.is_official_grade = true;

        -- 4. Verificación de Competencias Críticas Obligatorias (Gatekeepers: RCP/DEA y Heimlich)
        SELECT
            count(*)::integer,
            count(*) FILTER (
                WHERE sub.passed = true
                  AND (ac.min_passing_score IS NULL OR COALESCE(sub.score, 0) >= ac.min_passing_score)
            )::integer
        INTO v_total_gatekeepers, v_passed_gatekeepers
        FROM public.assessment_configs ac
        LEFT JOIN public.assessment_submissions sub
          ON sub.assessment_id = ac.assessment_id
         AND sub.enrollment_id = v_enrollment_id
         AND sub.is_official_grade = true
        WHERE ac.version_id = v_version.version_id
          AND ac.is_critical_gatekeeper = true;

        IF v_total_gatekeepers > 0 THEN
            v_critical_ok := (v_passed_gatekeepers = v_total_gatekeepers);
        ELSE
            v_critical_ok := true;
        END IF;

        -- 5. Determinación del Estado Académico Resultante
        IF v_Enrollment.status = 'withdrawn' THEN
            v_new_academic_status := 'withdrawn';
        ELSIF (
            (v_version.min_passing_grade IS NULL OR v_final_grade >= v_version.min_passing_grade)
            AND (v_version.min_attendance_percent IS NULL OR v_attendance_pct >= v_version.min_attendance_percent)
            AND (NOT COALESCE(v_version.requires_all_practices_made_up, false) OR v_all_practices_ok = true)
            AND (NOT COALESCE(v_version.requires_complementary_hours, false) OR v_comp_hours >= COALESCE(v_version.complementary_hours, 0))
            AND (NOT COALESCE(v_version.requires_critical_competencies, false) OR v_critical_ok = true)
            AND (v_graded_items_count > 0 OR v_version.min_passing_grade IS NULL)
        ) THEN
            v_new_academic_status := 'approved';
        ELSIF COALESCE(p_data->>'close_evaluation', 'false')::boolean = true THEN
            IF COALESCE(v_version.issue_participation_on_academic_fail, false) = true
               AND v_attendance_pct >= COALESCE(v_version.min_attendance_for_participation, 50.00) THEN
                v_new_academic_status := 'failed_eligible_participation';
            ELSE
                v_new_academic_status := 'failed';
            END IF;
        ELSE
            v_new_academic_status := 'in_progress';
        END IF;

        UPDATE public.enrollments
        SET attendance_percent                = v_attendance_pct,
            all_mandatory_practices_completed = v_all_practices_ok,
            complementary_hours_done          = v_comp_hours,
            final_grade                       = v_final_grade,
            critical_competencies_passed      = v_critical_ok,
            academic_status                   = v_new_academic_status,
            updated_at                        = now()
        WHERE enrollment_id = v_enrollment_id;

        v_result := jsonb_build_object(
            'enrollment_id', v_enrollment_id,
            'attendance_percent', v_attendance_pct,
            'all_mandatory_practices_completed', v_all_practices_ok,
            'pending_practice_makeups', v_pending_practice_makeups,
            'complementary_hours_done', v_comp_hours,
            'complementary_hours_required', v_version.complementary_hours,
            'final_grade', v_final_grade,
            'min_passing_grade', v_version.min_passing_grade,
            'critical_competencies_passed', v_critical_ok,
            'passed_gatekeepers', v_passed_gatekeepers,
            'total_gatekeepers', v_total_gatekeepers,
            'academic_status', v_new_academic_status
        );

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_academic_progress: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 2. DISEÑO CURRICULAR Y VERSIONADO: public.fnc_curriculum
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_curriculum(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result        jsonb;
    v_course_id     bigint;
    v_version_id    bigint;
    v_module_id     bigint;
    v_lesson_id     bigint;
    v_activity_id   bigint;
    v_assessment_id bigint;
BEGIN

    ----------------------------------------------------------------------------
    -- OBTENER ÁRBOL CURRICULAR COMPLETO DE UN CURSO / VERSIÓN ('get_syllabus')
    ----------------------------------------------------------------------------
    IF p_action = 'get_syllabus' THEN

        v_version_id := (p_data->>'version_id')::bigint;
        v_course_id  := (p_data->>'course_id')::bigint;

        IF v_version_id IS NULL AND v_course_id IS NOT NULL THEN
            SELECT active_version_id INTO v_version_id
            FROM public.courses WHERE course_id = v_course_id;
        END IF;

        IF v_version_id IS NULL THEN
            RAISE EXCEPTION 'Debe indicar course_id o version_id válido' USING ERRCODE = 'P0404';
        END IF;

        SELECT jsonb_build_object(
            'version_id', cv.version_id,
            'course_id', cv.course_id,
            'version_code', cv.version_code,
            'title', cv.title,
            'total_academic_hours', cv.total_academic_hours,
            'synchronous_hours', cv.synchronous_hours,
            'complementary_hours', cv.complementary_hours,
            'theory_hours', cv.theory_hours,
            'practice_hours', cv.practice_hours,
            'duration_weeks', cv.duration_weeks,
            'recommended_frequency', cv.recommended_frequency,
            'grading_scale_max', cv.grading_scale_max,
            'min_passing_grade', cv.min_passing_grade,
            'min_attendance_percent', cv.min_attendance_percent,
            'requires_all_practices_made_up', cv.requires_all_practices_made_up,
            'makeup_counts_as_attendance', cv.makeup_counts_as_attendance,
            'requires_complementary_hours', cv.requires_complementary_hours,
            'requires_critical_competencies', cv.requires_critical_competencies,
            'issue_participation_on_academic_fail', cv.issue_participation_on_academic_fail,
            'min_attendance_for_participation', cv.min_attendance_for_participation,
            'status', cv.status,
            'modules', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'module_id', m.module_id,
                            'module_number', m.module_number,
                            'title', m.title,
                            'description', m.description,
                            'sort_order', m.sort_order,
                            'lessons', COALESCE(
                                (
                                    SELECT jsonb_agg(
                                        jsonb_build_object(
                                            'lesson_id', l.lesson_id,
                                            'lesson_number', l.lesson_number,
                                            'week_number', l.week_number,
                                            'month_number', l.month_number,
                                            'title', l.title,
                                            'summary', l.summary,
                                            'lesson_type', l.lesson_type,
                                            'academic_hours', l.academic_hours,
                                            'is_mandatory_practice', l.is_mandatory_practice,
                                            'syllabus_topics', l.syllabus_topics,
                                            'required_materials', l.required_materials,
                                            'sort_order', l.sort_order,
                                            'activities', COALESCE(
                                                (
                                                    SELECT jsonb_agg(
                                                        jsonb_build_object(
                                                            'activity_id', la.activity_id,
                                                            'activity_type', la.activity_type,
                                                            'title', la.title,
                                                            'instructions', la.instructions,
                                                            'credit_hours', la.credit_hours,
                                                            'is_mandatory', la.is_mandatory,
                                                            'content_config', la.content_config
                                                        )
                                                        ORDER BY la.sort_order ASC, la.activity_id ASC
                                                    )
                                                    FROM public.learning_activities la
                                                    WHERE la.lesson_id = l.lesson_id
                                                ),
                                                '[]'::jsonb
                                            )
                                        )
                                        ORDER BY l.sort_order ASC, l.lesson_number ASC
                                    )
                                    FROM public.course_lessons l
                                    WHERE l.module_id = m.module_id
                                ),
                                '[]'::jsonb
                            )
                        )
                        ORDER BY m.sort_order ASC, m.module_number ASC
                    )
                    FROM public.course_modules m
                    WHERE m.version_id = cv.version_id
                ),
                '[]'::jsonb
            ),
            'assessments', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'assessment_id', ac.assessment_id,
                            'parent_assessment_id', ac.parent_assessment_id,
                            'module_id', ac.module_id,
                            'lesson_id', ac.lesson_id,
                            'code', ac.code,
                            'title', ac.title,
                            'description', ac.description,
                            'assessment_type', ac.assessment_type,
                            'weight_percent', ac.weight_percent,
                            'max_score', ac.max_score,
                            'min_passing_score', ac.min_passing_score,
                            'is_critical_gatekeeper', ac.is_critical_gatekeeper,
                            'max_attempts', ac.max_attempts,
                            'sort_order', ac.sort_order,
                            'rubric_criteria', COALESCE(
                                (
                                    SELECT jsonb_agg(
                                        jsonb_build_object(
                                            'criterion_id', rc.criterion_id,
                                            'code', rc.code,
                                            'title', rc.title,
                                            'max_points', rc.max_points,
                                            'is_mandatory_step', rc.is_mandatory_step,
                                            'sort_order', rc.sort_order
                                        )
                                        ORDER BY rc.sort_order ASC
                                    )
                                    FROM public.assessment_rubric_criteria rc
                                    WHERE rc.assessment_id = ac.assessment_id
                                ),
                                '[]'::jsonb
                            )
                        )
                        ORDER BY ac.sort_order ASC, ac.assessment_id ASC
                    )
                    FROM public.assessment_configs ac
                    WHERE ac.version_id = cv.version_id
                ),
                '[]'::jsonb
            )
        )
        INTO v_result
        FROM public.course_versions cv
        WHERE cv.version_id = v_version_id;


    ----------------------------------------------------------------------------
    -- GUARDAR MÓDULO ('save_module')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'save_module' THEN

        v_version_id := (p_data->>'version_id')::bigint;
        v_course_id  := (p_data->>'course_id')::bigint;
        v_module_id  := (p_data->>'module_id')::bigint;

        IF v_version_id IS NULL AND v_course_id IS NOT NULL THEN
            SELECT active_version_id INTO v_version_id
            FROM public.courses WHERE course_id = v_course_id;
        END IF;

        IF v_version_id IS NULL THEN
            RAISE EXCEPTION 'version_id o course_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        IF v_module_id IS NOT NULL THEN
            UPDATE public.course_modules
            SET module_number = COALESCE((p_data->>'module_number')::smallint, module_number),
                title         = COALESCE(NULLIF(TRIM(p_data->>'title'), ''), title),
                description   = NULLIF(TRIM(p_data->>'description'), ''),
                sort_order    = COALESCE((p_data->>'sort_order')::smallint, (p_data->>'module_number')::smallint, sort_order),
                updated_at    = now()
            WHERE module_id = v_module_id AND version_id = v_version_id
            RETURNING module_id INTO v_module_id;
        ELSE
            INSERT INTO public.course_modules (
                version_id,
                module_number,
                title,
                description,
                sort_order
            ) VALUES (
                v_version_id,
                (p_data->>'module_number')::smallint,
                TRIM(p_data->>'title'),
                NULLIF(TRIM(p_data->>'description'), ''),
                COALESCE((p_data->>'sort_order')::smallint, (p_data->>'module_number')::smallint)
            )
            ON CONFLICT (version_id, module_number) DO UPDATE SET
                title       = EXCLUDED.title,
                description = EXCLUDED.description,
                sort_order  = EXCLUDED.sort_order,
                updated_at  = now()
            RETURNING module_id INTO v_module_id;
        END IF;

        v_result := jsonb_build_object('module_id', v_module_id);


    ----------------------------------------------------------------------------
    -- ELIMINAR MÓDULO ('delete_module')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'delete_module' THEN

        v_module_id := (p_data->>'module_id')::bigint;
        IF v_module_id IS NULL THEN
            RAISE EXCEPTION 'module_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        DELETE FROM public.course_modules WHERE module_id = v_module_id;
        v_result := jsonb_build_object('deleted', true, 'module_id', v_module_id);


    ----------------------------------------------------------------------------
    -- GUARDAR LECCIÓN / CLASE ('save_lesson')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'save_lesson' THEN

        v_version_id := (p_data->>'version_id')::bigint;
        v_course_id  := (p_data->>'course_id')::bigint;
        v_lesson_id  := (p_data->>'lesson_id')::bigint;

        IF v_version_id IS NULL AND v_course_id IS NOT NULL THEN
            SELECT active_version_id INTO v_version_id
            FROM public.courses WHERE course_id = v_course_id;
        END IF;

        IF v_version_id IS NULL THEN
            RAISE EXCEPTION 'version_id o course_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        IF v_lesson_id IS NOT NULL THEN
            UPDATE public.course_lessons
            SET module_id             = (p_data->>'module_id')::bigint,
                lesson_number         = COALESCE((p_data->>'lesson_number')::smallint, lesson_number),
                week_number           = (p_data->>'week_number')::smallint,
                month_number          = (p_data->>'month_number')::smallint,
                title                 = COALESCE(NULLIF(TRIM(p_data->>'title'), ''), title),
                summary               = NULLIF(TRIM(p_data->>'summary'), ''),
                lesson_type           = COALESCE(NULLIF(TRIM(p_data->>'lesson_type'), ''), lesson_type),
                academic_hours        = COALESCE((p_data->>'academic_hours')::numeric, academic_hours),
                is_mandatory_practice = COALESCE((p_data->>'is_mandatory_practice')::boolean, is_mandatory_practice),
                syllabus_topics       = COALESCE(p_data->'syllabus_topics', syllabus_topics),
                required_materials    = COALESCE(p_data->'required_materials', required_materials),
                sort_order            = COALESCE((p_data->>'sort_order')::smallint, (p_data->>'lesson_number')::smallint, sort_order),
                updated_at            = now()
            WHERE lesson_id = v_lesson_id AND version_id = v_version_id
            RETURNING lesson_id INTO v_lesson_id;
        ELSE
            INSERT INTO public.course_lessons (
                version_id,
                module_id,
                lesson_number,
                week_number,
                month_number,
                title,
                summary,
                lesson_type,
                academic_hours,
                is_mandatory_practice,
                syllabus_topics,
                required_materials,
                sort_order
            ) VALUES (
                v_version_id,
                (p_data->>'module_id')::bigint,
                (p_data->>'lesson_number')::smallint,
                (p_data->>'week_number')::smallint,
                (p_data->>'month_number')::smallint,
                TRIM(p_data->>'title'),
                NULLIF(TRIM(p_data->>'summary'), ''),
                COALESCE(NULLIF(TRIM(p_data->>'lesson_type'), ''), 'theory'),
                COALESCE((p_data->>'academic_hours')::numeric, 3.00),
                COALESCE((p_data->>'is_mandatory_practice')::boolean, false),
                COALESCE(p_data->'syllabus_topics', '[]'::jsonb),
                COALESCE(p_data->'required_materials', '[]'::jsonb),
                COALESCE((p_data->>'sort_order')::smallint, (p_data->>'lesson_number')::smallint)
            )
            ON CONFLICT (version_id, lesson_number) DO UPDATE SET
                module_id             = EXCLUDED.module_id,
                week_number           = EXCLUDED.week_number,
                month_number          = EXCLUDED.month_number,
                title                 = EXCLUDED.title,
                summary               = EXCLUDED.summary,
                lesson_type           = EXCLUDED.lesson_type,
                academic_hours        = EXCLUDED.academic_hours,
                is_mandatory_practice = EXCLUDED.is_mandatory_practice,
                syllabus_topics       = EXCLUDED.syllabus_topics,
                required_materials    = EXCLUDED.required_materials,
                sort_order            = EXCLUDED.sort_order,
                updated_at            = now()
            RETURNING lesson_id INTO v_lesson_id;
        END IF;

        v_result := jsonb_build_object('lesson_id', v_lesson_id);


    ----------------------------------------------------------------------------
    -- ELIMINAR LECCIÓN / CLASE ('delete_lesson')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'delete_lesson' THEN

        v_lesson_id := (p_data->>'lesson_id')::bigint;
        IF v_lesson_id IS NULL THEN
            RAISE EXCEPTION 'lesson_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        DELETE FROM public.course_lessons WHERE lesson_id = v_lesson_id;
        v_result := jsonb_build_object('deleted', true, 'lesson_id', v_lesson_id);


    ----------------------------------------------------------------------------
    -- GUARDAR CONFIGURACIÓN DE EVALUACIÓN ('save_assessment')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'save_assessment' THEN

        v_version_id    := (p_data->>'version_id')::bigint;
        v_course_id     := (p_data->>'course_id')::bigint;
        v_assessment_id := (p_data->>'assessment_id')::bigint;

        IF v_version_id IS NULL AND v_course_id IS NOT NULL THEN
            SELECT active_version_id INTO v_version_id
            FROM public.courses WHERE course_id = v_course_id;
        END IF;

        IF v_version_id IS NULL OR COALESCE(TRIM(p_data->>'code'), '') = '' THEN
            RAISE EXCEPTION 'version_id/course_id y code son obligatorios para configurar una evaluación' USING ERRCODE = 'P0400';
        END IF;

        IF v_assessment_id IS NOT NULL THEN
            UPDATE public.assessment_configs
            SET parent_assessment_id   = (p_data->>'parent_assessment_id')::bigint,
                module_id              = (p_data->>'module_id')::bigint,
                lesson_id              = (p_data->>'lesson_id')::bigint,
                code                   = UPPER(TRIM(p_data->>'code')),
                title                  = TRIM(p_data->>'title'),
                description            = NULLIF(TRIM(p_data->>'description'), ''),
                assessment_type        = COALESCE(NULLIF(TRIM(p_data->>'assessment_type'), ''), assessment_type),
                weight_percent         = COALESCE((p_data->>'weight_percent')::numeric, 0),
                max_score              = COALESCE((p_data->>'max_score')::numeric, 20.00),
                min_passing_score      = (p_data->>'min_passing_score')::numeric,
                is_critical_gatekeeper = COALESCE((p_data->>'is_critical_gatekeeper')::boolean, false),
                max_attempts           = COALESCE((p_data->>'max_attempts')::smallint, 1),
                sort_order             = COALESCE((p_data->>'sort_order')::smallint, sort_order),
                updated_at             = now()
            WHERE assessment_id = v_assessment_id AND version_id = v_version_id
            RETURNING assessment_id INTO v_assessment_id;
        ELSE
            INSERT INTO public.assessment_configs (
                version_id,
                parent_assessment_id,
                module_id,
                lesson_id,
                activity_id,
                code,
                title,
                description,
                assessment_type,
                weight_percent,
                max_score,
                min_passing_score,
                is_critical_gatekeeper,
                max_attempts,
                sort_order
            ) VALUES (
                v_version_id,
                (p_data->>'parent_assessment_id')::bigint,
                (p_data->>'module_id')::bigint,
                (p_data->>'lesson_id')::bigint,
                (p_data->>'activity_id')::bigint,
                UPPER(TRIM(p_data->>'code')),
                TRIM(p_data->>'title'),
                NULLIF(TRIM(p_data->>'description'), ''),
                COALESCE(NULLIF(TRIM(p_data->>'assessment_type'), ''), 'practical_checklist'),
                COALESCE((p_data->>'weight_percent')::numeric, 0),
                COALESCE((p_data->>'max_score')::numeric, 20.00),
                (p_data->>'min_passing_score')::numeric,
                COALESCE((p_data->>'is_critical_gatekeeper')::boolean, false),
                COALESCE((p_data->>'max_attempts')::smallint, 1),
                COALESCE((p_data->>'sort_order')::smallint, 0)
            )
            ON CONFLICT (version_id, code) DO UPDATE SET
                parent_assessment_id   = EXCLUDED.parent_assessment_id,
                module_id              = EXCLUDED.module_id,
                lesson_id              = EXCLUDED.lesson_id,
                title                  = EXCLUDED.title,
                description            = EXCLUDED.description,
                assessment_type        = EXCLUDED.assessment_type,
                weight_percent         = EXCLUDED.weight_percent,
                max_score              = EXCLUDED.max_score,
                min_passing_score      = EXCLUDED.min_passing_score,
                is_critical_gatekeeper = EXCLUDED.is_critical_gatekeeper,
                max_attempts           = EXCLUDED.max_attempts,
                sort_order             = EXCLUDED.sort_order,
                updated_at             = now()
            RETURNING assessment_id INTO v_assessment_id;
        END IF;

        v_result := jsonb_build_object('assessment_id', v_assessment_id);


    ----------------------------------------------------------------------------
    -- ELIMINAR CONFIGURACIÓN DE EVALUACIÓN ('delete_assessment')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'delete_assessment' THEN

        v_assessment_id := (p_data->>'assessment_id')::bigint;
        IF v_assessment_id IS NULL THEN
            RAISE EXCEPTION 'assessment_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        DELETE FROM public.assessment_configs WHERE assessment_id = v_assessment_id;
        v_result := jsonb_build_object('deleted', true, 'assessment_id', v_assessment_id);

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_curriculum: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 3. PROMOCIONES Y CALENDARIO DE SESIONES: public.fnc_cohorts
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_cohorts(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result            jsonb;
    v_cohort_id         bigint;
    v_course_id         bigint;
    v_version_id        bigint;
    v_start_date        date;
    v_cohort_session_id bigint;
BEGIN

    ----------------------------------------------------------------------------
    -- CREAR PROMOCIÓN Y AUTO-GENERAR SESIONES DEL CALENDARIO ('i')
    ----------------------------------------------------------------------------
    IF p_action = 'i' THEN

        v_course_id  := (p_data->>'course_id')::bigint;
        v_version_id := COALESCE(
            (p_data->>'version_id')::bigint,
            (SELECT active_version_id FROM public.courses WHERE course_id = v_course_id)
        );
        v_start_date := (p_data->>'start_date')::date;

        IF v_course_id IS NULL OR v_version_id IS NULL OR COALESCE(TRIM(p_data->>'cohort_code'), '') = '' THEN
            RAISE EXCEPTION 'course_id y cohort_code son obligatorios para crear una promoción' USING ERRCODE = 'P0400';
        END IF;

        INSERT INTO public.course_cohorts (
            course_id,
            version_id,
            cohort_code,
            name,
            delivery_mode,
            start_date,
            end_date,
            schedule_summary,
            venue_name,
            venue_address,
            meeting_link,
            max_capacity,
            price_override,
            status
        ) VALUES (
            v_course_id,
            v_version_id,
            UPPER(TRIM(p_data->>'cohort_code')),
            COALESCE(NULLIF(TRIM(p_data->>'name'), ''), UPPER(TRIM(p_data->>'cohort_code'))),
            COALESCE(NULLIF(TRIM(p_data->>'delivery_mode'), ''), 'in_person'),
            v_start_date,
            (p_data->>'end_date')::date,
            NULLIF(TRIM(p_data->>'schedule_summary'), ''),
            NULLIF(TRIM(p_data->>'venue_name'), ''),
            NULLIF(TRIM(p_data->>'venue_address'), ''),
            NULLIF(TRIM(p_data->>'meeting_link'), ''),
            (p_data->>'max_capacity')::integer,
            (p_data->>'price_override')::numeric,
            COALESCE(NULLIF(TRIM(p_data->>'status'), ''), 'enrolling')
        )
        ON CONFLICT (course_id, cohort_code) DO UPDATE SET
            name             = EXCLUDED.name,
            start_date       = EXCLUDED.start_date,
            end_date         = EXCLUDED.end_date,
            schedule_summary = EXCLUDED.schedule_summary,
            venue_name       = EXCLUDED.venue_name,
            max_capacity     = EXCLUDED.max_capacity,
            status           = EXCLUDED.status,
            updated_at       = now()
        RETURNING cohort_id INTO v_cohort_id;

        -- Auto-instanciar las sesiones del calendario desde course_lessons
        INSERT INTO public.cohort_sessions (
            cohort_id,
            lesson_id,
            session_number,
            starts_at,
            ends_at,
            room_or_link,
            status
        )
        SELECT
            v_cohort_id,
            cl.lesson_id,
            cl.lesson_number,
            CASE
                WHEN v_start_date IS NOT NULL THEN
                    (v_start_date + ((cl.lesson_number - 1) * 7))::timestamp AT TIME ZONE 'America/Lima' + interval '9 hours'
                ELSE NULL
            END,
            CASE
                WHEN v_start_date IS NOT NULL THEN
                    (v_start_date + ((cl.lesson_number - 1) * 7))::timestamp AT TIME ZONE 'America/Lima' + interval '9 hours' + (cl.academic_hours || ' hours')::interval
                ELSE NULL
            END,
            NULLIF(TRIM(p_data->>'venue_name'), ''),
            'scheduled'
        FROM public.course_lessons cl
        WHERE cl.version_id = v_version_id
        ORDER BY cl.lesson_number ASC
        ON CONFLICT (cohort_id, lesson_id) DO NOTHING;

        PERFORM public.fnc_record_audit(p_context, 'fnc_cohorts', 'i', 'course_cohorts', v_cohort_id, NULL, p_data);

        v_result := public.fnc_cohorts('s1', jsonb_build_object('cohort_id', v_cohort_id), p_context);


    ----------------------------------------------------------------------------
    -- LISTAR PROMOCIONES ('s')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's' THEN

        v_course_id := (p_data->>'course_id')::bigint;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'cohort_id', ch.cohort_id,
                    'course_id', ch.course_id,
                    'course_title', c.title,
                    'version_id', ch.version_id,
                    'cohort_code', ch.cohort_code,
                    'name', ch.name,
                    'delivery_mode', ch.delivery_mode,
                    'start_date', ch.start_date,
                    'end_date', ch.end_date,
                    'schedule_summary', ch.schedule_summary,
                    'venue_name', ch.venue_name,
                    'max_capacity', ch.max_capacity,
                    'enrolled_count', (
                        SELECT count(*)::integer FROM public.enrollments e
                        WHERE e.cohort_id = ch.cohort_id AND e.status NOT IN ('cancelled', 'withdrawn')
                    ),
                    'status', ch.status
                )
                ORDER BY ch.start_date DESC NULLS LAST, ch.cohort_id DESC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.course_cohorts ch
        JOIN public.courses c ON c.course_id = ch.course_id
        WHERE (v_course_id IS NULL OR ch.course_id = v_course_id);


    ----------------------------------------------------------------------------
    -- OBTENER UNA PROMOCIÓN Y SUS 12 SESIONES PROGRAMADAS ('s1')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1' THEN

        v_cohort_id := (p_data->>'cohort_id')::bigint;
        IF v_cohort_id IS NULL THEN
            RAISE EXCEPTION 'cohort_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT jsonb_build_object(
            'cohort_id', ch.cohort_id,
            'course_id', ch.course_id,
            'course_title', c.title,
            'version_id', ch.version_id,
            'cohort_code', ch.cohort_code,
            'name', ch.name,
            'delivery_mode', ch.delivery_mode,
            'start_date', ch.start_date,
            'end_date', ch.end_date,
            'schedule_summary', ch.schedule_summary,
            'venue_name', ch.venue_name,
            'venue_address', ch.venue_address,
            'meeting_link', ch.meeting_link,
            'max_capacity', ch.max_capacity,
            'price_override', ch.price_override,
            'status', ch.status,
            'sessions', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'cohort_session_id', cs.cohort_session_id,
                            'lesson_id', cs.lesson_id,
                            'session_number', cs.session_number,
                            'week_number', cl.week_number,
                            'title', COALESCE(cs.title_override, cl.title),
                            'lesson_type', cl.lesson_type,
                            'academic_hours', cl.academic_hours,
                            'is_mandatory_practice', cl.is_mandatory_practice,
                            'teacher_user_id', cs.teacher_user_id,
                            'teacher_name', concat_ws(' ', u.name, u.last_name),
                            'starts_at', cs.starts_at,
                            'ends_at', cs.ends_at,
                            'room_or_link', cs.room_or_link,
                            'status', cs.status
                        )
                        ORDER BY cs.session_number ASC
                    )
                    FROM public.cohort_sessions cs
                    JOIN public.course_lessons cl ON cl.lesson_id = cs.lesson_id
                    LEFT JOIN public.users u ON u.user_id = cs.teacher_user_id
                    WHERE cs.cohort_id = ch.cohort_id
                ),
                '[]'::jsonb
            )
        )
        INTO v_result
        FROM public.course_cohorts ch
        JOIN public.courses c ON c.course_id = ch.course_id
        WHERE ch.cohort_id = v_cohort_id;

        IF v_result IS NULL THEN
            RAISE EXCEPTION 'Promoción no encontrada' USING ERRCODE = 'P0404';
        END IF;


    ----------------------------------------------------------------------------
    -- ASIGNAR DOCENTE O REPROGRAMAR UNA SESIÓN ('update_session')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'update_session' THEN

        v_cohort_session_id := (p_data->>'cohort_session_id')::bigint;
        IF v_cohort_session_id IS NULL THEN
            RAISE EXCEPTION 'cohort_session_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        UPDATE public.cohort_sessions
        SET teacher_user_id    = CASE WHEN p_data ? 'teacher_user_id' THEN (p_data->>'teacher_user_id')::bigint ELSE teacher_user_id END,
            original_starts_at = CASE WHEN p_data ? 'starts_at' AND original_starts_at IS NULL THEN starts_at ELSE original_starts_at END,
            starts_at          = COALESCE((p_data->>'starts_at')::timestamptz, starts_at),
            ends_at            = COALESCE((p_data->>'ends_at')::timestamptz, ends_at),
            room_or_link       = CASE WHEN p_data ? 'room_or_link' THEN NULLIF(TRIM(p_data->>'room_or_link'), '') ELSE room_or_link END,
            status             = COALESCE(NULLIF(TRIM(p_data->>'status'), ''), status),
            updated_at         = now()
        WHERE cohort_session_id = v_cohort_session_id;

        v_result := jsonb_build_object('success', true, 'cohort_session_id', v_cohort_session_id);

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_cohorts: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 4. MATRÍCULAS Y AULA DEL ESTUDIANTE: public.fnc_enrollments
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_enrollments(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result        jsonb;
    v_enrollment_id bigint;
    v_course_id     bigint;
    v_cohort_id     bigint;
    v_version_id    bigint;
    v_student_id    bigint;
    v_course        record;
    v_cohort        record;
    v_enrolled_cnt  integer;
BEGIN

    ----------------------------------------------------------------------------
    -- MATRICULAR ESTUDIANTE ('i' o 'enroll')
    ----------------------------------------------------------------------------
    IF p_action IN ('i', 'enroll') THEN

        v_student_id := COALESCE((p_data->>'student_id')::bigint, (p_context->>'actor_user_id')::bigint);
        v_course_id  := (p_data->>'course_id')::bigint;
        v_cohort_id  := (p_data->>'cohort_id')::bigint;

        IF v_cohort_id IS NOT NULL AND v_course_id IS NULL THEN
            SELECT course_id, version_id INTO v_course_id, v_version_id
            FROM public.course_cohorts WHERE cohort_id = v_cohort_id;
        END IF;

        IF v_student_id IS NULL OR v_course_id IS NULL THEN
            RAISE EXCEPTION 'student_id y course_id son obligatorios para matricular' USING ERRCODE = 'P0400';
        END IF;

        SELECT * INTO v_course FROM public.courses WHERE course_id = v_course_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Curso no encontrado' USING ERRCODE = 'P0404';
        END IF;

        IF v_cohort_id IS NOT NULL THEN
            SELECT * INTO v_cohort FROM public.course_cohorts WHERE cohort_id = v_cohort_id FOR UPDATE;
            IF NOT FOUND THEN
                RAISE EXCEPTION 'La promoción seleccionada no existe' USING ERRCODE = 'P0404';
            END IF;

            IF v_cohort.max_capacity IS NOT NULL THEN
                SELECT count(*)::integer INTO v_enrolled_cnt
                FROM public.enrollments
                WHERE cohort_id = v_cohort_id AND status NOT IN ('cancelled', 'withdrawn');

                IF v_enrolled_cnt >= v_cohort.max_capacity THEN
                    RAISE EXCEPTION 'La promoción ha alcanzado su cupo máximo de % vacantes', v_cohort.max_capacity USING ERRCODE = 'P0409';
                END IF;
            END IF;

            v_version_id := v_cohort.version_id;
        ELSE
            v_version_id := v_course.active_version_id;
        END IF;

        INSERT INTO public.enrollments (
            course_id,
            version_id,
            cohort_id,
            student_id,
            status,
            payment_summary_status,
            academic_status,
            certificate_status,
            enrolled_at
        ) VALUES (
            v_course_id,
            v_version_id,
            v_cohort_id,
            v_student_id,
            COALESCE((p_data->>'status')::public.enrollment_status, 'active'::public.enrollment_status),
            CASE WHEN v_course.price = 0 THEN 'exempt' ELSE 'pending' END,
            'in_progress',
            CASE
                WHEN v_course.certificate_included THEN 'included'::public.certificate_status_enum
                WHEN COALESCE(v_course.certificate_price, 0) > 0 THEN 'not_purchased'::public.certificate_status_enum
                ELSE 'not_applicable'::public.certificate_status_enum
            END,
            now()
        )
        RETURNING enrollment_id INTO v_enrollment_id;

        PERFORM public.fnc_record_audit(p_context, 'fnc_enrollments', 'i', 'enrollments', v_enrollment_id, NULL, p_data);

        v_result := public.fnc_enrollments('s1', jsonb_build_object('enrollment_id', v_enrollment_id), p_context);


    ----------------------------------------------------------------------------
    -- MIS CURSOS MATRICULADOS PARA EL AULA VIRTUAL ('mine')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'mine' THEN

        v_student_id := COALESCE((p_data->>'student_id')::bigint, (p_context->>'actor_user_id')::bigint);
        IF v_student_id IS NULL THEN
            RAISE EXCEPTION 'No se identificó al estudiante' USING ERRCODE = 'P0400';
        END IF;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'enrollment_id', e.enrollment_id,
                    'course_id', c.course_id,
                    'course_title', c.title,
                    'course_slug', c.slug,
                    'thumbnail_url', c.thumbnail_url,
                    'delivery_mode', COALESCE(ch.delivery_mode, c.delivery_mode),
                    'cohort_id', ch.cohort_id,
                    'cohort_name', ch.name,
                    'schedule_summary', ch.schedule_summary,
                    'start_date', ch.start_date,
                    'status', e.status,
                    'payment_summary_status', e.payment_summary_status,
                    'academic_status', e.academic_status,
                    'attendance_percent', e.attendance_percent,
                    'complementary_hours_done', e.complementary_hours_done,
                    'total_academic_hours', cv.total_academic_hours,
                    'final_grade', e.final_grade,
                    'certificate_status', e.certificate_status,
                    'certificate_code', (
                        SELECT cert.certificate_code
                        FROM public.certificates cert
                        WHERE cert.enrollment_id = e.enrollment_id
                          AND cert.status = 'active'
                        ORDER BY cert.issued_at DESC
                        LIMIT 1
                    ),
                    'enrolled_at', e.enrolled_at
                )
                ORDER BY e.enrolled_at DESC NULLS LAST, e.enrollment_id DESC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.enrollments e
        JOIN public.courses c ON c.course_id = e.course_id
        LEFT JOIN public.course_versions cv ON cv.version_id = COALESCE(e.version_id, c.active_version_id)
        LEFT JOIN public.course_cohorts ch ON ch.cohort_id = e.cohort_id
        WHERE e.student_id = v_student_id
          AND e.status <> 'cancelled';


    ----------------------------------------------------------------------------
    -- FICHA DETALLADA DE MATRÍCULA ('s1')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        IF v_enrollment_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT jsonb_build_object(
            'enrollment_id', e.enrollment_id,
            'student_id', u.user_id,
            'student_name', concat_ws(' ', u.name, u.last_name),
            'document_number', u.document_number,
            'course_id', c.course_id,
            'course_title', c.title,
            'course_slug', c.slug,
            'version_id', e.version_id,
            'cohort_id', e.cohort_id,
            'cohort_name', ch.name,
            'status', e.status,
            'payment_summary_status', e.payment_summary_status,
            'academic_status', e.academic_status,
            'attendance_percent', e.attendance_percent,
            'all_mandatory_practices_completed', e.all_mandatory_practices_completed,
            'complementary_hours_done', e.complementary_hours_done,
            'final_grade', e.final_grade,
            'critical_competencies_passed', e.critical_competencies_passed,
            'certificate_status', e.certificate_status,
            'enrolled_at', e.enrolled_at
        )
        INTO v_result
        FROM public.enrollments e
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses c ON c.course_id = e.course_id
        LEFT JOIN public.course_cohorts ch ON ch.cohort_id = e.cohort_id
        WHERE e.enrollment_id = v_enrollment_id;


    ----------------------------------------------------------------------------
    -- LISTAR MATRÍCULAS POR CURSO O PROMOCIÓN ('s')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'enrollment_id', e.enrollment_id,
                    'student_id', u.user_id,
                    'student_name', concat_ws(' ', u.name, u.last_name),
                    'document_number', u.document_number,
                    'email', u.email,
                    'course_id', c.course_id,
                    'course_title', c.title,
                    'cohort_id', e.cohort_id,
                    'cohort_name', ch.name,
                    'status', e.status,
                    'payment_summary_status', e.payment_summary_status,
                    'academic_status', e.academic_status,
                    'attendance_percent', e.attendance_percent,
                    'complementary_hours_done', e.complementary_hours_done,
                    'final_grade', e.final_grade,
                    'critical_competencies_passed', e.critical_competencies_passed,
                    'certificate_status', e.certificate_status,
                    'enrolled_at', e.enrolled_at
                )
                ORDER BY u.last_name ASC, u.name ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.enrollments e
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses c ON c.course_id = e.course_id
        LEFT JOIN public.course_cohorts ch ON ch.cohort_id = e.cohort_id
        WHERE ((p_data->>'course_id') IS NULL OR e.course_id = (p_data->>'course_id')::bigint)
          AND ((p_data->>'cohort_id') IS NULL OR e.cohort_id = (p_data->>'cohort_id')::bigint);

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_enrollments: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 5. ASISTENCIAS Y RECUPERACIÓN DE PRÁCTICAS: public.fnc_attendance
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_attendance(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result                jsonb;
    v_cohort_session_id     bigint;
    v_enrollment_id         bigint;
    v_is_mandatory_practice boolean;
    v_status                text;
    v_item                  jsonb;
BEGIN

    ----------------------------------------------------------------------------
    -- REGISTRAR ASISTENCIA DE UNA SESIÓN (INDIVIDUAL O LOTE 'record_session')
    ----------------------------------------------------------------------------
    IF p_action = 'record_session' THEN

        v_cohort_session_id := (p_data->>'cohort_session_id')::bigint;
        IF v_cohort_session_id IS NULL THEN
            RAISE EXCEPTION 'cohort_session_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT cl.is_mandatory_practice
        INTO v_is_mandatory_practice
        FROM public.cohort_sessions cs
        JOIN public.course_lessons cl ON cl.lesson_id = cs.lesson_id
        WHERE cs.cohort_session_id = v_cohort_session_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'La sesión programada no existe' USING ERRCODE = 'P0404';
        END IF;

        FOR v_item IN
            SELECT * FROM jsonb_array_elements(
                CASE
                    WHEN jsonb_typeof(p_data->'records') = 'array' THEN p_data->'records'
                    ELSE jsonb_build_array(p_data)
                END
            )
        LOOP
            v_enrollment_id := (v_item->>'enrollment_id')::bigint;
            v_status        := COALESCE(NULLIF(TRIM(v_item->>'status'), ''), 'present');

            INSERT INTO public.session_attendance (
                enrollment_id,
                cohort_session_id,
                status,
                requires_makeup,
                makeup_status,
                notes,
                recorded_by,
                recorded_at
            ) VALUES (
                v_enrollment_id,
                v_cohort_session_id,
                v_status,
                (v_is_mandatory_practice AND v_status IN ('absent', 'excused')),
                CASE
                    WHEN v_is_mandatory_practice AND v_status IN ('absent', 'excused') THEN 'pending'
                    ELSE 'not_required'
                END,
                NULLIF(TRIM(v_item->>'notes'), ''),
                (p_context->>'actor_user_id')::bigint,
                now()
            )
            ON CONFLICT (enrollment_id, cohort_session_id) DO UPDATE SET
                status          = EXCLUDED.status,
                requires_makeup = EXCLUDED.requires_makeup,
                makeup_status   = CASE
                    WHEN session_attendance.makeup_status = 'completed' THEN 'completed'
                    ELSE EXCLUDED.makeup_status
                END,
                notes           = COALESCE(EXCLUDED.notes, session_attendance.notes),
                recorded_by     = EXCLUDED.recorded_by,
                updated_at      = now();

            PERFORM public.fnc_academic_progress(
                'recalculate_enrollment',
                jsonb_build_object('enrollment_id', v_enrollment_id),
                p_context
            );
        END LOOP;

        UPDATE public.cohort_sessions
        SET status     = 'completed',
            updated_at = now()
        WHERE cohort_session_id = v_cohort_session_id;

        v_result := jsonb_build_object('success', true, 'cohort_session_id', v_cohort_session_id);


    ----------------------------------------------------------------------------
    -- REGISTRAR RECUPERACIÓN DE SESIÓN PRÁCTICA ('record_makeup')
    -- Convalida la falta y suma al 80% de asistencia según configuración
    ----------------------------------------------------------------------------
    ELSIF p_action = 'record_makeup' THEN

        v_enrollment_id     := (p_data->>'enrollment_id')::bigint;
        v_cohort_session_id := (p_data->>'cohort_session_id')::bigint;

        IF v_enrollment_id IS NULL OR v_cohort_session_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id y cohort_session_id son obligatorios' USING ERRCODE = 'P0400';
        END IF;

        UPDATE public.session_attendance
        SET makeup_status      = 'completed',
            makeup_at          = COALESCE((p_data->>'makeup_at')::timestamptz, now()),
            makeup_notes       = NULLIF(TRIM(p_data->>'makeup_notes'), ''),
            makeup_verified_by = (p_context->>'actor_user_id')::bigint,
            updated_at         = now()
        WHERE enrollment_id = v_enrollment_id
          AND cohort_session_id = v_cohort_session_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'No existe registro de inasistencia previo para recuperar en esta sesión' USING ERRCODE = 'P0404';
        END IF;

        PERFORM public.fnc_record_audit(p_context, 'fnc_attendance', 'record_makeup', 'session_attendance', v_enrollment_id, NULL, p_data);

        v_result := public.fnc_academic_progress(
            'recalculate_enrollment',
            jsonb_build_object('enrollment_id', v_enrollment_id),
            p_context
        );


    ----------------------------------------------------------------------------
    -- LISTAR ASISTENCIA DE UNA SESIÓN ('s_by_session')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's_by_session' THEN

        v_cohort_session_id := (p_data->>'cohort_session_id')::bigint;
        IF v_cohort_session_id IS NULL THEN
            RAISE EXCEPTION 'cohort_session_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'enrollment_id', e.enrollment_id,
                    'student_id', u.user_id,
                    'student_name', concat_ws(' ', u.name, u.last_name),
                    'document_number', u.document_number,
                    'status', COALESCE(sa.status, 'present'),
                    'has_record', (sa.attendance_id IS NOT NULL),
                    'requires_makeup', COALESCE(sa.requires_makeup, false),
                    'makeup_status', COALESCE(sa.makeup_status, 'not_required'),
                    'notes', sa.notes,
                    'makeup_notes', sa.makeup_notes,
                    'makeup_at', sa.makeup_at
                )
                ORDER BY u.last_name ASC, u.name ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.cohort_sessions cs
        JOIN public.enrollments e ON e.cohort_id = cs.cohort_id AND e.status NOT IN ('cancelled', 'withdrawn')
        JOIN public.users u ON u.user_id = e.student_id
        LEFT JOIN public.session_attendance sa
          ON sa.cohort_session_id = cs.cohort_session_id
         AND sa.enrollment_id = e.enrollment_id
        WHERE cs.cohort_session_id = v_cohort_session_id;

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_attendance: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 6. EVALUACIONES Y CALIFICACIONES: public.fnc_assessments
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_assessments(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result        jsonb;
    v_enrollment_id bigint;
    v_assessment_id bigint;
    v_score         numeric(5,2);
    v_passed        boolean;
    v_config        record;
BEGIN

    ----------------------------------------------------------------------------
    -- CALIFICAR INSTRUMENTO O COMPETENCIA CRÍTICA ('grade_submission')
    ----------------------------------------------------------------------------
    IF p_action = 'grade_submission' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        v_assessment_id := (p_data->>'assessment_id')::bigint;
        v_score         := (p_data->>'score')::numeric;

        IF v_enrollment_id IS NULL OR v_assessment_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id y assessment_id son obligatorios' USING ERRCODE = 'P0400';
        END IF;

        SELECT * INTO v_config
        FROM public.assessment_configs
        WHERE assessment_id = v_assessment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Configuración de evaluación no encontrada' USING ERRCODE = 'P0404';
        END IF;

        IF v_score IS NOT NULL AND (v_score < 0 OR v_score > v_config.max_score) THEN
            RAISE EXCEPTION 'La calificación (%) está fuera de la escala permitida (0 a %)', v_score, v_config.max_score USING ERRCODE = 'P0400';
        END IF;

        v_passed := COALESCE(
            (p_data->>'passed')::boolean,
            CASE
                WHEN v_config.min_passing_score IS NOT NULL AND v_score IS NOT NULL THEN (v_score >= v_config.min_passing_score)
                ELSE true
            END
        );

        INSERT INTO public.assessment_submissions (
            enrollment_id,
            assessment_id,
            attempt_number,
            is_official_grade,
            score,
            passed,
            rubric_evaluation,
            feedback,
            graded_by,
            graded_at
        ) VALUES (
            v_enrollment_id,
            v_assessment_id,
            COALESCE((p_data->>'attempt_number')::smallint, 1),
            true,
            v_score,
            v_passed,
            COALESCE(p_data->'rubric_evaluation', '[]'::jsonb),
            NULLIF(TRIM(p_data->>'feedback'), ''),
            (p_context->>'actor_user_id')::bigint,
            now()
        )
        ON CONFLICT (enrollment_id, assessment_id, attempt_number) DO UPDATE SET
            score             = EXCLUDED.score,
            passed            = EXCLUDED.passed,
            rubric_evaluation = EXCLUDED.rubric_evaluation,
            feedback          = EXCLUDED.feedback,
            graded_by         = EXCLUDED.graded_by,
            graded_at         = now(),
            updated_at        = now();

        PERFORM public.fnc_record_audit(p_context, 'fnc_assessments', 'grade_submission', 'assessment_submissions', v_enrollment_id, NULL, p_data);

        v_result := public.fnc_academic_progress(
            'recalculate_enrollment',
            jsonb_build_object('enrollment_id', v_enrollment_id),
            p_context
        );


    ----------------------------------------------------------------------------
    -- OBTENER LIBRETA DE EVALUACIONES DE UN MATRICULADO ('s_by_enrollment')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's_by_enrollment' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        IF v_enrollment_id IS NULL THEN
            RAISE EXCEPTION 'enrollment_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'assessment_id', ac.assessment_id,
                    'parent_assessment_id', ac.parent_assessment_id,
                    'code', ac.code,
                    'title', ac.title,
                    'assessment_type', ac.assessment_type,
                    'weight_percent', ac.weight_percent,
                    'max_score', ac.max_score,
                    'min_passing_score', ac.min_passing_score,
                    'is_critical_gatekeeper', ac.is_critical_gatekeeper,
                    'sort_order', ac.sort_order,
                    'score', sub.score,
                    'passed', sub.passed,
                    'feedback', sub.feedback,
                    'graded_at', sub.graded_at
                )
                ORDER BY ac.sort_order ASC, ac.assessment_id ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.enrollments e
        JOIN public.courses c ON c.course_id = e.course_id
        JOIN public.assessment_configs ac ON ac.version_id = COALESCE(e.version_id, c.active_version_id)
        LEFT JOIN public.assessment_submissions sub
          ON sub.assessment_id = ac.assessment_id
         AND sub.enrollment_id = e.enrollment_id
         AND sub.is_official_grade = true
        WHERE e.enrollment_id = v_enrollment_id;

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_assessments: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 7. GESTIÓN DE PAGOS Y CUOTAS: public.fnc_payments
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_payments(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result        jsonb;
    v_enrollment_id bigint;
    v_payment_id    bigint;
    v_total_paid    numeric(10,2);
    v_course_price  numeric(10,2);
BEGIN

    IF p_action = 'i' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        IF v_enrollment_id IS NULL OR (p_data->>'amount') IS NULL THEN
            RAISE EXCEPTION 'enrollment_id y amount son obligatorios' USING ERRCODE = 'P0400';
        END IF;

        INSERT INTO public.payments (
            enrollment_id,
            payment_type,
            installment_number,
            amount,
            currency,
            payment_method,
            transaction_code,
            receipt_url,
            status,
            verified_by,
            paid_at,
            notes
        ) VALUES (
            v_enrollment_id,
            COALESCE((p_data->>'payment_type')::public.payment_type_enum, 'course'::public.payment_type_enum),
            COALESCE((p_data->>'installment_number')::smallint, 1),
            (p_data->>'amount')::numeric,
            COALESCE(NULLIF(TRIM(p_data->>'currency'), ''), 'PEN'),
            COALESCE(NULLIF(TRIM(p_data->>'payment_method'), ''), 'manual_admin'),
            NULLIF(TRIM(p_data->>'transaction_code'), ''),
            NULLIF(TRIM(p_data->>'receipt_url'), ''),
            COALESCE((p_data->>'status')::public.payment_status, 'completed'::public.payment_status),
            (p_context->>'actor_user_id')::bigint,
            now(),
            NULLIF(TRIM(p_data->>'notes'), '')
        )
        RETURNING payment_id INTO v_payment_id;

        -- Actualizar resumen financiero de la matrícula
        SELECT COALESCE(SUM(p.amount), 0)
        INTO v_total_paid
        FROM public.payments p
        WHERE p.enrollment_id = v_enrollment_id
          AND p.payment_type IN ('course', 'bundle')
          AND p.status = 'completed';

        SELECT COALESCE(ch.price_override, c.price, 0)
        INTO v_course_price
        FROM public.enrollments e
        JOIN public.courses c ON c.course_id = e.course_id
        LEFT JOIN public.course_cohorts ch ON ch.cohort_id = e.cohort_id
        WHERE e.enrollment_id = v_enrollment_id;

        UPDATE public.enrollments
        SET payment_summary_status = CASE
                WHEN v_course_price = 0 THEN 'exempt'
                WHEN v_total_paid >= v_course_price THEN 'paid'
                WHEN v_total_paid > 0 THEN 'partial'
                ELSE 'pending'
            END,
            updated_at = now()
        WHERE enrollment_id = v_enrollment_id;

        PERFORM public.fnc_record_audit(p_context, 'fnc_payments', 'i', 'payments', v_payment_id, NULL, p_data);

        v_result := jsonb_build_object(
            'payment_id', v_payment_id,
            'enrollment_id', v_enrollment_id,
            'total_course_paid', v_total_paid,
            'course_price', v_course_price
        );

    ELSIF p_action = 's_by_enrollment' THEN

        v_enrollment_id := (p_data->>'enrollment_id')::bigint;
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'payment_id', p.payment_id,
                    'enrollment_id', p.enrollment_id,
                    'payment_type', p.payment_type,
                    'installment_number', p.installment_number,
                    'amount', p.amount,
                    'currency', p.currency,
                    'payment_method', p.payment_method,
                    'transaction_code', p.transaction_code,
                    'status', p.status,
                    'paid_at', p.paid_at
                )
                ORDER BY p.installment_number ASC, p.created_at ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.payments p
        WHERE p.enrollment_id = v_enrollment_id;

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_payments: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 8. ROUTER CENTRAL ACTUALIZADO: public.fnc_execute
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_execute(
    p_function character varying,
    p_action   character varying,
    p_data     jsonb DEFAULT '{}'::jsonb,
    p_context  jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result jsonb;
BEGIN

    CASE p_function

        WHEN 'fnc_authenticate' THEN
            SELECT public.fnc_authenticate(
                p_data->>'email',
                p_data->>'password'
            ) INTO v_result;

        WHEN 'fnc_users' THEN
            SELECT public.fnc_users(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_teachers' THEN
            SELECT public.fnc_teachers(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_courses' THEN
            SELECT public.fnc_courses(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_curriculum' THEN
            SELECT public.fnc_curriculum(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_cohorts' THEN
            SELECT public.fnc_cohorts(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_enrollments' THEN
            SELECT public.fnc_enrollments(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_payments' THEN
            SELECT public.fnc_payments(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_attendance' THEN
            SELECT public.fnc_attendance(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_assessments' THEN
            SELECT public.fnc_assessments(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_academic_progress' THEN
            SELECT public.fnc_academic_progress(p_action, p_data, p_context) INTO v_result;

        WHEN 'fnc_certificates' THEN
            SELECT public.fnc_certificates(p_action, p_data, p_context) INTO v_result;

        ELSE
            RAISE EXCEPTION 'Función no permitida: %', p_function USING ERRCODE = 'P0403';

    END CASE;

    RETURN v_result;
END;
$function$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO formasalud_user;

COMMIT;
