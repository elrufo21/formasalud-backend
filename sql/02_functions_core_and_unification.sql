-- =============================================================================
-- FORMASALUD LMS — SCRIPT 02: FUNCIONES CORE Y UNIFICACIÓN DE SERVICIOS (FASE 0)
-- Propósito: Eliminar el 100 % de consultas SQL directas de TeacherService,
--            CourseService y CertificateService centralizando en funciones fnc_*
--            con soporte de auditoría (p_context) y códigos de error HTTP (P04xx).
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. FUNCIÓN INTERNA DE AUDITORÍA: public.fnc_record_audit
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_record_audit(
    p_context       jsonb,
    p_function_name character varying,
    p_action_name   character varying,
    p_entity_table  character varying,
    p_entity_id     bigint,
    p_previous_data jsonb DEFAULT NULL,
    p_new_data      jsonb DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
AS $function$
DECLARE
    v_actor_id bigint;
BEGIN
    IF p_context IS NOT NULL AND (p_context->>'actor_user_id') ~ '^[0-9]+$' THEN
        v_actor_id := (p_context->>'actor_user_id')::bigint;
    END IF;

    INSERT INTO public.audit_logs (
        actor_user_id,
        actor_roles,
        function_name,
        action_name,
        entity_table,
        entity_id,
        previous_data,
        new_data,
        ip_address
    ) VALUES (
        v_actor_id,
        COALESCE(p_context->'actor_roles', '[]'::jsonb),
        p_function_name,
        p_action_name,
        p_entity_table,
        p_entity_id,
        p_previous_data,
        p_new_data,
        NULLIF(TRIM(p_context->>'ip_address'), '')
    );
END;
$function$;


-- -----------------------------------------------------------------------------
-- 2. FUNCIÓN DE DOMINIO DOCENTES: public.fnc_teachers
--    Absorbe todas las consultas y transacciones de TeacherService
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_teachers(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result            jsonb;
    v_user_id           bigint;
    v_email             text;
    v_name              text;
    v_last_name         text;
    v_password          text;
    v_phone             text;
    v_doc_type          text;
    v_doc_number        text;
    v_status            text;
    v_profession        text;
    v_specialty         text;
    v_biography         text;
    v_profile_photo_url text;
    v_cover_photo_url   text;
    v_signature_url     text;
BEGIN

    ----------------------------------------------------------------------------
    -- LISTAR TODOS LOS DOCENTES ('s')
    ----------------------------------------------------------------------------
    IF p_action = 's' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'user_id', u.user_id,
                    'name', u.name,
                    'last_name', u.last_name,
                    'email', u.email,
                    'phone', u.phone,
                    'document_type', u.document_type,
                    'document_number', u.document_number,
                    'photo_url', u.photo_url,
                    'status', u.status,
                    'profession', tp.profession,
                    'specialty', tp.specialty,
                    'biography', tp.biography,
                    'profile_photo_url', tp.profile_photo_url,
                    'cover_photo_url', tp.cover_photo_url,
                    'signature_url', tp.signature_url,
                    'created_at', COALESCE(tp.created_at, u.created_at)
                )
                ORDER BY u.last_name ASC, u.name ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.users u
        JOIN public.user_roles ur ON ur.user_id = u.user_id
        JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
        LEFT JOIN public.teacher_profiles tp ON tp.user_id = u.user_id;


    ----------------------------------------------------------------------------
    -- OBTENER UN DOCENTE POR ID ('s1')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1' THEN

        v_user_id := (p_data->>'user_id')::bigint;
        IF v_user_id IS NULL THEN
            RAISE EXCEPTION 'El identificador del docente es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT jsonb_build_object(
            'user_id', u.user_id,
            'name', u.name,
            'last_name', u.last_name,
            'email', u.email,
            'phone', u.phone,
            'document_type', u.document_type,
            'document_number', u.document_number,
            'photo_url', u.photo_url,
            'status', u.status,
            'profession', tp.profession,
            'specialty', tp.specialty,
            'biography', tp.biography,
            'profile_photo_url', tp.profile_photo_url,
            'cover_photo_url', tp.cover_photo_url,
            'signature_url', tp.signature_url,
            'created_at', COALESCE(tp.created_at, u.created_at)
        )
        INTO v_result
        FROM public.users u
        JOIN public.user_roles ur ON ur.user_id = u.user_id
        JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
        LEFT JOIN public.teacher_profiles tp ON tp.user_id = u.user_id
        WHERE u.user_id = v_user_id;

        IF v_result IS NULL THEN
            RAISE EXCEPTION 'Docente no encontrado' USING ERRCODE = 'P0404';
        END IF;


    ----------------------------------------------------------------------------
    -- CREAR DOCENTE Y PERFIL 1:1 ('i')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'i' THEN

        v_name              := NULLIF(TRIM(p_data->>'name'), '');
        v_last_name         := NULLIF(TRIM(p_data->>'last_name'), '');
        v_email             := NULLIF(LOWER(TRIM(p_data->>'email')), '');
        v_password          := NULLIF(p_data->>'password', '');
        v_phone             := NULLIF(TRIM(p_data->>'phone'), '');
        v_doc_type          := NULLIF(LOWER(TRIM(p_data->>'document_type')), '');
        v_doc_number        := NULLIF(TRIM(p_data->>'document_number'), '');
        v_status            := COALESCE(NULLIF(TRIM(p_data->>'status'), ''), 'active');
        v_profession        := NULLIF(TRIM(p_data->>'profession'), '');
        v_specialty         := NULLIF(TRIM(p_data->>'specialty'), '');
        v_biography         := NULLIF(TRIM(p_data->>'biography'), '');
        v_profile_photo_url := NULLIF(TRIM(p_data->>'profile_photo_url'), '');
        v_cover_photo_url   := NULLIF(TRIM(p_data->>'cover_photo_url'), '');
        v_signature_url     := NULLIF(TRIM(p_data->>'signature_url'), '');

        IF v_name IS NULL OR v_last_name IS NULL OR v_email IS NULL THEN
            RAISE EXCEPTION 'Nombre, apellidos y correo son obligatorios' USING ERRCODE = 'P0400';
        END IF;

        IF v_password IS NULL OR char_length(v_password) < 12 THEN
            RAISE EXCEPTION 'La contraseña inicial del docente debe tener al menos 12 caracteres' USING ERRCODE = 'P0400';
        END IF;

        IF EXISTS (SELECT 1 FROM public.users WHERE LOWER(email) = v_email) THEN
            RAISE EXCEPTION 'Ya existe una cuenta con ese correo' USING ERRCODE = 'P0409';
        END IF;

        IF v_doc_type IS NOT NULL AND v_doc_number IS NOT NULL THEN
            IF EXISTS (
                SELECT 1 FROM public.users
                WHERE document_type = v_doc_type::public.document_type
                  AND document_number = v_doc_number
            ) THEN
                RAISE EXCEPTION 'Ya existe un usuario con ese tipo y número de documento' USING ERRCODE = 'P0409';
            END IF;
        END IF;

        -- Crear usuario base mediante fnc_users
        PERFORM public.fnc_users(
            'i',
            jsonb_build_object(
                'name', v_name,
                'last_name', v_last_name,
                'email', v_email,
                'password', v_password,
                'phone', v_phone,
                'document_type', v_doc_type,
                'document_number', v_doc_number,
                'photo_url', v_profile_photo_url,
                'status', v_status,
                'role', 'teacher'
            ),
            p_context
        );

        SELECT u.user_id INTO v_user_id
        FROM public.users u
        JOIN public.user_roles ur ON ur.user_id = u.user_id
        JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
        WHERE LOWER(u.email) = v_email;

        INSERT INTO public.teacher_profiles (
            user_id,
            profession,
            specialty,
            biography,
            profile_photo_url,
            cover_photo_url,
            signature_url
        ) VALUES (
            v_user_id,
            v_profession,
            v_specialty,
            v_biography,
            v_profile_photo_url,
            v_cover_photo_url,
            v_signature_url
        )
        ON CONFLICT (user_id) DO UPDATE SET
            profession        = EXCLUDED.profession,
            specialty         = EXCLUDED.specialty,
            biography         = EXCLUDED.biography,
            profile_photo_url = EXCLUDED.profile_photo_url,
            cover_photo_url   = EXCLUDED.cover_photo_url,
            signature_url     = EXCLUDED.signature_url;

        PERFORM public.fnc_record_audit(p_context, 'fnc_teachers', 'i', 'teacher_profiles', v_user_id, NULL, p_data - 'password');

        v_result := public.fnc_teachers('s1', jsonb_build_object('user_id', v_user_id), p_context);


    ----------------------------------------------------------------------------
    -- ACTUALIZAR DOCENTE Y PERFIL ('u')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'u' THEN

        v_user_id           := (p_data->>'user_id')::bigint;
        v_name              := NULLIF(TRIM(p_data->>'name'), '');
        v_last_name         := NULLIF(TRIM(p_data->>'last_name'), '');
        v_email             := NULLIF(LOWER(TRIM(p_data->>'email')), '');
        v_password          := NULLIF(p_data->>'password', '');
        v_phone             := NULLIF(TRIM(p_data->>'phone'), '');
        v_doc_type          := NULLIF(LOWER(TRIM(p_data->>'document_type')), '');
        v_doc_number        := NULLIF(TRIM(p_data->>'document_number'), '');
        v_status            := COALESCE(NULLIF(TRIM(p_data->>'status'), ''), 'active');
        v_profession        := NULLIF(TRIM(p_data->>'profession'), '');
        v_specialty         := NULLIF(TRIM(p_data->>'specialty'), '');
        v_biography         := NULLIF(TRIM(p_data->>'biography'), '');
        v_profile_photo_url := NULLIF(TRIM(p_data->>'profile_photo_url'), '');
        v_cover_photo_url   := NULLIF(TRIM(p_data->>'cover_photo_url'), '');
        v_signature_url     := NULLIF(TRIM(p_data->>'signature_url'), '');

        IF v_user_id IS NULL THEN
            RAISE EXCEPTION 'El identificador del docente es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        IF NOT EXISTS (
            SELECT 1 FROM public.users u
            JOIN public.user_roles ur ON ur.user_id = u.user_id
            JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
            WHERE u.user_id = v_user_id
        ) THEN
            RAISE EXCEPTION 'Docente no encontrado' USING ERRCODE = 'P0404';
        END IF;

        IF v_email IS NOT NULL AND EXISTS (
            SELECT 1 FROM public.users WHERE LOWER(email) = v_email AND user_id <> v_user_id
        ) THEN
            RAISE EXCEPTION 'Ya existe otra cuenta con ese correo' USING ERRCODE = 'P0409';
        END IF;

        IF v_password IS NOT NULL AND char_length(v_password) < 12 THEN
            RAISE EXCEPTION 'La nueva contraseña del docente debe tener al menos 12 caracteres' USING ERRCODE = 'P0400';
        END IF;

        PERFORM public.fnc_users(
            'u',
            jsonb_build_object(
                'user_id', v_user_id,
                'name', v_name,
                'last_name', v_last_name,
                'email', v_email,
                'phone', v_phone,
                'document_type', v_doc_type,
                'document_number', v_doc_number,
                'photo_url', v_profile_photo_url,
                'status', v_status
            ),
            p_context
        );

        IF v_password IS NOT NULL THEN
            UPDATE public.users
            SET password_hash = crypt(v_password, gen_salt('bf', 8)),
                updated_at    = now()
            WHERE user_id = v_user_id;
        END IF;

        INSERT INTO public.teacher_profiles (
            user_id,
            profession,
            specialty,
            biography,
            profile_photo_url,
            cover_photo_url,
            signature_url
        ) VALUES (
            v_user_id,
            v_profession,
            v_specialty,
            v_biography,
            v_profile_photo_url,
            v_cover_photo_url,
            v_signature_url
        )
        ON CONFLICT (user_id) DO UPDATE SET
            profession        = EXCLUDED.profession,
            specialty         = EXCLUDED.specialty,
            biography         = EXCLUDED.biography,
            profile_photo_url = EXCLUDED.profile_photo_url,
            cover_photo_url   = EXCLUDED.cover_photo_url,
            signature_url     = EXCLUDED.signature_url;

        PERFORM public.fnc_record_audit(p_context, 'fnc_teachers', 'u', 'teacher_profiles', v_user_id, NULL, p_data - 'password');

        v_result := public.fnc_teachers('s1', jsonb_build_object('user_id', v_user_id), p_context);


    ----------------------------------------------------------------------------
    -- COMBO DE DOCENTES ACTIVOS ('sc')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'sc' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'value', u.user_id,
                    'label', concat_ws(' ', u.name, u.last_name),
                    'profession', tp.profession,
                    'specialty', tp.specialty
                )
                ORDER BY u.name ASC, u.last_name ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.users u
        JOIN public.user_roles ur ON ur.user_id = u.user_id
        JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
        LEFT JOIN public.teacher_profiles tp ON tp.user_id = u.user_id
        WHERE u.status = 'active';

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_teachers: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 3. FUNCIÓN DE DOMINIO CURSOS: public.fnc_courses (Ampliada y Unificada)
--    Absorbe las 24 consultas SQL directas de CourseService y soporta versiones
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_courses(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result                jsonb;
    v_course_id             bigint;
    v_version_id            bigint;
    v_title                 text;
    v_slug                  text;
    v_status                public.course_status;
    v_cert_included         boolean;
    v_cert_price            numeric;
    v_current_course        record;
    v_has_issued_certs      boolean;
    v_has_enrollments       boolean;
    v_teacher_ids           bigint[];
    v_current_teacher_ids   bigint[];
    v_teacher_id            bigint;
    v_resource              jsonb;
    v_config                jsonb;
BEGIN

    ----------------------------------------------------------------------------
    -- 1. INSERTAR CURSO + VERSIÓN CURRICULAR INICIAL v1.0 + RELACIONES ('i')
    ----------------------------------------------------------------------------
    IF p_action = 'i' THEN

        v_title := NULLIF(TRIM(p_data->>'title'), '');
        v_slug  := NULLIF(LOWER(TRIM(p_data->>'slug')), '');

        IF v_title IS NULL OR v_slug IS NULL THEN
            RAISE EXCEPTION 'El título y el slug son obligatorios para el curso' USING ERRCODE = 'P0400';
        END IF;

        IF EXISTS (SELECT 1 FROM public.courses WHERE slug = v_slug) THEN
            RAISE EXCEPTION 'Ya existe un curso con ese slug' USING ERRCODE = 'P0409';
        END IF;

        v_cert_included := COALESCE((p_data->>'certificate_included')::boolean, true);
        v_cert_price    := CASE WHEN v_cert_included THEN NULL ELSE COALESCE((p_data->>'certificate_price')::numeric, 0) END;
        v_status        := COALESCE((p_data->>'status')::public.course_status, 'draft'::public.course_status);

        INSERT INTO public.courses (
            title,
            slug,
            description,
            short_description,
            program_type,
            delivery_mode,
            target_audience,
            price,
            certificate_included,
            certificate_price,
            thumbnail_url,
            status,
            published_at
        ) VALUES (
            v_title,
            v_slug,
            NULLIF(TRIM(p_data->>'description'), ''),
            NULLIF(TRIM(p_data->>'short_description'), ''),
            COALESCE(NULLIF(TRIM(p_data->>'program_type'), ''), 'course'),
            COALESCE(NULLIF(TRIM(p_data->>'delivery_mode'), ''), 'virtual_async'),
            NULLIF(TRIM(p_data->>'target_audience'), ''),
            COALESCE((p_data->>'price')::numeric, 0),
            v_cert_included,
            v_cert_price,
            NULLIF(TRIM(p_data->>'thumbnail_url'), ''),
            v_status,
            CASE WHEN v_status = 'published' THEN now() ELSE NULL END
        )
        RETURNING course_id INTO v_course_id;

        -- Crear automáticamente la versión curricular v1.0 asociada
        INSERT INTO public.course_versions (
            course_id,
            version_code,
            title,
            total_academic_hours,
            synchronous_hours,
            complementary_hours,
            theory_hours,
            practice_hours,
            duration_weeks,
            recommended_frequency,
            min_passing_grade,
            min_attendance_percent,
            requires_all_practices_made_up,
            makeup_counts_as_attendance,
            requires_complementary_hours,
            requires_critical_competencies,
            issue_participation_on_academic_fail,
            status,
            published_at
        ) VALUES (
            v_course_id,
            COALESCE(NULLIF(TRIM(p_data->>'version_code'), ''), 'v1.0'),
            v_title,
            COALESCE((p_data->>'total_academic_hours')::numeric, 0),
            COALESCE((p_data->>'synchronous_hours')::numeric, 0),
            COALESCE((p_data->>'complementary_hours')::numeric, 0),
            COALESCE((p_data->>'theory_hours')::numeric, 0),
            COALESCE((p_data->>'practice_hours')::numeric, 0),
            (p_data->>'duration_weeks')::smallint,
            NULLIF(TRIM(p_data->>'recommended_frequency'), ''),
            (p_data->>'min_passing_grade')::numeric,
            (p_data->>'min_attendance_percent')::numeric,
            COALESCE((p_data->>'requires_all_practices_made_up')::boolean, false),
            COALESCE((p_data->>'makeup_counts_as_attendance')::boolean, true),
            COALESCE((p_data->>'requires_complementary_hours')::boolean, false),
            COALESCE((p_data->>'requires_critical_competencies')::boolean, false),
            COALESCE((p_data->>'issue_participation_on_academic_fail')::boolean, false),
            CASE WHEN v_status = 'published' THEN 'published' ELSE 'draft' END,
            CASE WHEN v_status = 'published' THEN now() ELSE NULL END
        )
        RETURNING version_id INTO v_version_id;

        UPDATE public.courses
        SET active_version_id = v_version_id
        WHERE course_id = v_course_id;

        -- Docentes del catálogo (si se envían)
        IF jsonb_typeof(p_data->'teacher_ids') = 'array' AND jsonb_array_length(p_data->'teacher_ids') > 0 THEN
            SELECT array_agg(DISTINCT (elem)::bigint ORDER BY (elem)::bigint)
            INTO v_teacher_ids
            FROM jsonb_array_elements_text(p_data->'teacher_ids') AS elem;

            IF (
                SELECT count(*)
                FROM public.users u
                JOIN public.user_roles ur ON ur.user_id = u.user_id
                JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
                WHERE u.user_id = ANY(v_teacher_ids) AND u.status = 'active'
            ) <> COALESCE(array_length(v_teacher_ids, 1), 0) THEN
                RAISE EXCEPTION 'Uno o más docentes no existen, no están activos o no tienen el rol docente' USING ERRCODE = 'P0400';
            END IF;

            FOREACH v_teacher_id IN ARRAY v_teacher_ids LOOP
                INSERT INTO public.course_teachers (course_id, user_id)
                VALUES (v_course_id, v_teacher_id)
                ON CONFLICT DO NOTHING;
            END LOOP;
        END IF;

        -- Recursos del curso (si se envían)
        IF jsonb_typeof(p_data->'resources') = 'array' THEN
            FOR v_resource IN SELECT * FROM jsonb_array_elements(p_data->'resources') LOOP
                INSERT INTO public.course_resources (
                    course_id,
                    version_id,
                    resource_type,
                    title,
                    file_url,
                    sort_order
                ) VALUES (
                    v_course_id,
                    v_version_id,
                    (v_resource->>'resource_type')::public.resource_type,
                    TRIM(v_resource->>'title'),
                    NULLIF(TRIM(v_resource->>'file_url'), ''),
                    COALESCE((v_resource->>'sort_order')::integer, 0)
                );
            END LOOP;
        END IF;

        -- Configuración de plantillas de certificado (si se envían)
        IF jsonb_typeof(p_data->'certificate_configs') = 'array' THEN
            FOR v_config IN SELECT * FROM jsonb_array_elements(p_data->'certificate_configs') LOOP
                IF NOT EXISTS (
                    SELECT 1 FROM public.certificate_templates
                    WHERE template_id = (v_config->>'template_id')::bigint
                      AND status = 'active'
                ) THEN
                    RAISE EXCEPTION 'La plantilla seleccionada no está activa' USING ERRCODE = 'P0400';
                END IF;

                INSERT INTO public.course_certificate_config (
                    course_id,
                    template_id,
                    certificate_type,
                    price
                ) VALUES (
                    v_course_id,
                    (v_config->>'template_id')::bigint,
                    (v_config->>'certificate_type')::public.certificate_type_enum,
                    (v_config->>'price')::numeric
                )
                ON CONFLICT (course_id, certificate_type) DO UPDATE SET
                    template_id = EXCLUDED.template_id,
                    price       = EXCLUDED.price,
                    updated_at  = now();
            END LOOP;
        END IF;

        PERFORM public.fnc_record_audit(p_context, 'fnc_courses', 'i', 'courses', v_course_id, NULL, p_data);

        v_result := public.fnc_courses('s1', jsonb_build_object('course_id', v_course_id), p_context);


    ----------------------------------------------------------------------------
    -- 2. ACTUALIZAR CURSO + VERSIÓN ACTIVA + RELACIONES ('u')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'u' THEN

        v_course_id := (p_data->>'course_id')::bigint;
        v_title     := NULLIF(TRIM(p_data->>'title'), '');
        v_slug      := NULLIF(LOWER(TRIM(p_data->>'slug')), '');

        IF v_course_id IS NULL OR v_title IS NULL OR v_slug IS NULL THEN
            RAISE EXCEPTION 'Datos principales del curso incompletos' USING ERRCODE = 'P0400';
        END IF;

        SELECT course_id, title, certificate_included, certificate_price, active_version_id
        INTO v_current_course
        FROM public.courses
        WHERE course_id = v_course_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'No se encontró el curso' USING ERRCODE = 'P0404';
        END IF;

        IF EXISTS (SELECT 1 FROM public.courses WHERE slug = v_slug AND course_id <> v_course_id) THEN
            RAISE EXCEPTION 'Ya existe otro curso con ese slug' USING ERRCODE = 'P0409';
        END IF;

        v_cert_included := COALESCE((p_data->>'certificate_included')::boolean, true);
        v_cert_price    := CASE WHEN v_cert_included THEN NULL ELSE COALESCE((p_data->>'certificate_price')::numeric, 0) END;
        v_status        := COALESCE((p_data->>'status')::public.course_status, 'draft'::public.course_status);

        SELECT EXISTS (
            SELECT 1 FROM public.certificates cert
            JOIN public.enrollments e ON e.enrollment_id = cert.enrollment_id
            WHERE e.course_id = v_course_id
        ) INTO v_has_issued_certs;

        SELECT EXISTS (
            SELECT 1 FROM public.enrollments WHERE course_id = v_course_id
        ) INTO v_has_enrollments;

        IF v_has_issued_certs AND v_current_course.title <> v_title THEN
            RAISE EXCEPTION 'No se puede cambiar el título de un curso con certificados emitidos para conservar su contenido histórico.' USING ERRCODE = 'P0409';
        END IF;

        IF v_has_enrollments AND (
            v_current_course.certificate_included <> v_cert_included OR
            COALESCE(v_current_course.certificate_price, 0) <> COALESCE(v_cert_price, 0)
        ) THEN
            RAISE EXCEPTION 'No se puede cambiar la regla de precio del certificado porque el curso ya tiene alumnos matriculados.' USING ERRCODE = 'P0409';
        END IF;

        UPDATE public.courses
        SET title                = v_title,
            slug                 = v_slug,
            short_description    = NULLIF(TRIM(p_data->>'short_description'), ''),
            description          = NULLIF(TRIM(p_data->>'description'), ''),
            program_type         = COALESCE(NULLIF(TRIM(p_data->>'program_type'), ''), program_type),
            delivery_mode        = COALESCE(NULLIF(TRIM(p_data->>'delivery_mode'), ''), delivery_mode),
            target_audience      = CASE WHEN p_data ? 'target_audience' THEN NULLIF(TRIM(p_data->>'target_audience'), '') ELSE target_audience END,
            price                = COALESCE((p_data->>'price')::numeric, price),
            certificate_included = v_cert_included,
            certificate_price    = v_cert_price,
            thumbnail_url        = CASE WHEN p_data ? 'thumbnail_url' THEN NULLIF(TRIM(p_data->>'thumbnail_url'), '') ELSE thumbnail_url END,
            status               = v_status,
            published_at         = CASE WHEN v_status = 'published' THEN COALESCE(published_at, now()) ELSE published_at END,
            updated_at           = now()
        WHERE course_id = v_course_id;

        -- Actualizar metadatos horarios/académicos en la versión activa si se envían
        IF v_current_course.active_version_id IS NOT NULL THEN
            UPDATE public.course_versions
            SET title                           = v_title,
                total_academic_hours            = COALESCE((p_data->>'total_academic_hours')::numeric, total_academic_hours),
                synchronous_hours               = COALESCE((p_data->>'synchronous_hours')::numeric, synchronous_hours),
                complementary_hours             = COALESCE((p_data->>'complementary_hours')::numeric, complementary_hours),
                theory_hours                    = COALESCE((p_data->>'theory_hours')::numeric, theory_hours),
                practice_hours                  = COALESCE((p_data->>'practice_hours')::numeric, practice_hours),
                duration_weeks                  = CASE WHEN p_data ? 'duration_weeks' THEN (p_data->>'duration_weeks')::smallint ELSE duration_weeks END,
                recommended_frequency           = CASE WHEN p_data ? 'recommended_frequency' THEN NULLIF(TRIM(p_data->>'recommended_frequency'), '') ELSE recommended_frequency END,
                min_passing_grade               = CASE WHEN p_data ? 'min_passing_grade' THEN (p_data->>'min_passing_grade')::numeric ELSE min_passing_grade END,
                min_attendance_percent          = CASE WHEN p_data ? 'min_attendance_percent' THEN (p_data->>'min_attendance_percent')::numeric ELSE min_attendance_percent END,
                requires_all_practices_made_up  = COALESCE((p_data->>'requires_all_practices_made_up')::boolean, requires_all_practices_made_up),
                makeup_counts_as_attendance     = COALESCE((p_data->>'makeup_counts_as_attendance')::boolean, makeup_counts_as_attendance),
                requires_complementary_hours    = COALESCE((p_data->>'requires_complementary_hours')::boolean, requires_complementary_hours),
                requires_critical_competencies  = COALESCE((p_data->>'requires_critical_competencies')::boolean, requires_critical_competencies),
                updated_at                      = now()
            WHERE version_id = v_current_course.active_version_id;
        END IF;

        -- Actualizar docentes del catálogo si se envía teacher_ids
        IF p_data ? 'teacher_ids' THEN
            SELECT COALESCE(array_agg(DISTINCT (elem)::bigint ORDER BY (elem)::bigint), ARRAY[]::bigint[])
            INTO v_teacher_ids
            FROM jsonb_array_elements_text(COALESCE(p_data->'teacher_ids', '[]'::jsonb)) AS elem;

            IF array_length(v_teacher_ids, 1) > 0 THEN
                IF (
                    SELECT count(*)
                    FROM public.users u
                    JOIN public.user_roles ur ON ur.user_id = u.user_id
                    JOIN public.roles r ON r.role_id = ur.role_id AND r.name = 'teacher'
                    WHERE u.user_id = ANY(v_teacher_ids) AND u.status = 'active'
                ) <> array_length(v_teacher_ids, 1) THEN
                    RAISE EXCEPTION 'Uno o más docentes no existen, no están activos o no tienen el rol docente' USING ERRCODE = 'P0400';
                END IF;
            END IF;

            DELETE FROM public.course_teachers WHERE course_id = v_course_id;
            IF array_length(v_teacher_ids, 1) > 0 THEN
                FOREACH v_teacher_id IN ARRAY v_teacher_ids LOOP
                    INSERT INTO public.course_teachers (course_id, user_id)
                    VALUES (v_course_id, v_teacher_id);
                END LOOP;
            END IF;
        END IF;

        -- Actualizar recursos de nivel curso si se envía resources
        IF p_data ? 'resources' AND jsonb_typeof(p_data->'resources') = 'array' THEN
            DELETE FROM public.course_resources
            WHERE course_id = v_course_id AND lesson_id IS NULL AND activity_id IS NULL;

            FOR v_resource IN SELECT * FROM jsonb_array_elements(p_data->'resources') LOOP
                INSERT INTO public.course_resources (
                    course_id,
                    version_id,
                    resource_type,
                    title,
                    file_url,
                    sort_order
                ) VALUES (
                    v_course_id,
                    v_current_course.active_version_id,
                    (v_resource->>'resource_type')::public.resource_type,
                    TRIM(v_resource->>'title'),
                    NULLIF(TRIM(v_resource->>'file_url'), ''),
                    COALESCE((v_resource->>'sort_order')::integer, 0)
                );
            END LOOP;
        END IF;

        -- Actualizar configuraciones de certificados si se envía certificate_configs
        IF p_data ? 'certificate_configs' AND jsonb_typeof(p_data->'certificate_configs') = 'array' THEN
            FOR v_config IN SELECT * FROM jsonb_array_elements(p_data->'certificate_configs') LOOP
                IF NOT EXISTS (
                    SELECT 1 FROM public.certificate_templates
                    WHERE template_id = (v_config->>'template_id')::bigint
                      AND status = 'active'
                ) THEN
                    RAISE EXCEPTION 'La plantilla seleccionada no está activa' USING ERRCODE = 'P0400';
                END IF;

                INSERT INTO public.course_certificate_config (
                    course_id,
                    template_id,
                    certificate_type,
                    price
                ) VALUES (
                    v_course_id,
                    (v_config->>'template_id')::bigint,
                    (v_config->>'certificate_type')::public.certificate_type_enum,
                    (v_config->>'price')::numeric
                )
                ON CONFLICT (course_id, certificate_type) DO UPDATE SET
                    template_id = EXCLUDED.template_id,
                    price       = EXCLUDED.price,
                    updated_at  = now();
            END LOOP;
        END IF;

        PERFORM public.fnc_record_audit(p_context, 'fnc_courses', 'u', 'courses', v_course_id, NULL, p_data);

        v_result := public.fnc_courses('s1', jsonb_build_object('course_id', v_course_id), p_context);


    ----------------------------------------------------------------------------
    -- 3. LISTAR TODOS LOS CURSOS PARA ADMIN ('s')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'course_id', c.course_id,
                    'title', c.title,
                    'slug', c.slug,
                    'description', c.description,
                    'short_description', c.short_description,
                    'program_type', c.program_type,
                    'delivery_mode', c.delivery_mode,
                    'target_audience', c.target_audience,
                    'price', c.price,
                    'certificate_included', c.certificate_included,
                    'certificate_price', c.certificate_price,
                    'thumbnail_url', c.thumbnail_url,
                    'status', c.status,
                    'active_version_id', c.active_version_id,
                    'total_academic_hours', cv.total_academic_hours,
                    'duration_weeks', cv.duration_weeks,
                    'published_at', c.published_at,
                    'created_at', c.created_at
                )
                ORDER BY c.course_id ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.courses c
        LEFT JOIN public.course_versions cv ON cv.version_id = c.active_version_id;


    ----------------------------------------------------------------------------
    -- 4. CATÁLOGO PÚBLICO DE CURSOS PUBLICADOS ('s_public')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's_public' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'course_id', c.course_id,
                    'title', c.title,
                    'slug', c.slug,
                    'description', c.description,
                    'short_description', c.short_description,
                    'program_type', c.program_type,
                    'delivery_mode', c.delivery_mode,
                    'target_audience', c.target_audience,
                    'price', c.price,
                    'certificate_included', c.certificate_included,
                    'certificate_price', c.certificate_price,
                    'thumbnail_url', c.thumbnail_url,
                    'published_at', c.published_at,
                    'total_academic_hours', cv.total_academic_hours,
                    'synchronous_hours', cv.synchronous_hours,
                    'complementary_hours', cv.complementary_hours,
                    'theory_hours', cv.theory_hours,
                    'practice_hours', cv.practice_hours,
                    'duration_weeks', cv.duration_weeks,
                    'recommended_frequency', cv.recommended_frequency,
                    'teachers', COALESCE(
                        (
                            SELECT jsonb_agg(
                                jsonb_build_object(
                                    'name', u.name,
                                    'last_name', u.last_name,
                                    'profession', tp.profession,
                                    'specialty', tp.specialty,
                                    'profile_photo_url', tp.profile_photo_url
                                )
                                ORDER BY u.name ASC, u.last_name ASC
                            )
                            FROM public.course_teachers ct
                            JOIN public.users u ON u.user_id = ct.user_id AND u.status = 'active'
                            LEFT JOIN public.teacher_profiles tp ON tp.user_id = u.user_id
                            WHERE ct.course_id = c.course_id
                        ),
                        '[]'::jsonb
                    )
                )
                ORDER BY c.course_id ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.courses c
        LEFT JOIN public.course_versions cv ON cv.version_id = c.active_version_id
        WHERE c.status = 'published';


    ----------------------------------------------------------------------------
    -- 5. DETALLE PÚBLICO DE UN CURSO CON SÍLABO Y PROMOCIONES ('s1_public')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1_public' THEN

        SELECT jsonb_build_object(
            'course_id', c.course_id,
            'title', c.title,
            'slug', c.slug,
            'description', c.description,
            'short_description', c.short_description,
            'program_type', c.program_type,
            'delivery_mode', c.delivery_mode,
            'target_audience', c.target_audience,
            'price', c.price,
            'certificate_included', c.certificate_included,
            'certificate_price', c.certificate_price,
            'thumbnail_url', c.thumbnail_url,
            'published_at', c.published_at,
            'total_academic_hours', cv.total_academic_hours,
            'synchronous_hours', cv.synchronous_hours,
            'complementary_hours', cv.complementary_hours,
            'theory_hours', cv.theory_hours,
            'practice_hours', cv.practice_hours,
            'duration_weeks', cv.duration_weeks,
            'recommended_frequency', cv.recommended_frequency,
            'min_passing_grade', cv.min_passing_grade,
            'min_attendance_percent', cv.min_attendance_percent,
            'teachers', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'name', u.name,
                            'last_name', u.last_name,
                            'profession', tp.profession,
                            'specialty', tp.specialty,
                            'profile_photo_url', tp.profile_photo_url
                        )
                        ORDER BY u.name ASC, u.last_name ASC
                    )
                    FROM public.course_teachers ct
                    JOIN public.users u ON u.user_id = ct.user_id AND u.status = 'active'
                    LEFT JOIN public.teacher_profiles tp ON tp.user_id = u.user_id
                    WHERE ct.course_id = c.course_id
                ),
                '[]'::jsonb
            ),
            'modules', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'module_id', m.module_id,
                            'module_number', m.module_number,
                            'title', m.title,
                            'description', m.description,
                            'lessons', COALESCE(
                                (
                                    SELECT jsonb_agg(
                                        jsonb_build_object(
                                            'lesson_id', l.lesson_id,
                                            'lesson_number', l.lesson_number,
                                            'week_number', l.week_number,
                                            'title', l.title,
                                            'lesson_type', l.lesson_type,
                                            'academic_hours', l.academic_hours,
                                            'syllabus_topics', l.syllabus_topics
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
                    WHERE m.version_id = c.active_version_id
                ),
                '[]'::jsonb
            ),
            'open_cohorts', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'cohort_id', ch.cohort_id,
                            'cohort_code', ch.cohort_code,
                            'name', ch.name,
                            'delivery_mode', ch.delivery_mode,
                            'start_date', ch.start_date,
                            'end_date', ch.end_date,
                            'schedule_summary', ch.schedule_summary,
                            'venue_name', ch.venue_name,
                            'price_override', ch.price_override,
                            'status', ch.status
                        )
                        ORDER BY ch.start_date ASC NULLS LAST
                    )
                    FROM public.course_cohorts ch
                    WHERE ch.course_id = c.course_id
                      AND ch.status IN ('planned', 'enrolling', 'in_progress')
                ),
                '[]'::jsonb
            )
        )
        INTO v_result
        FROM public.courses c
        LEFT JOIN public.course_versions cv ON cv.version_id = c.active_version_id
        WHERE c.status = 'published'
          AND (
              (p_data->>'course_id' IS NOT NULL AND c.course_id = (p_data->>'course_id')::bigint)
              OR (p_data->>'slug' IS NOT NULL AND c.slug = LOWER(TRIM(p_data->>'slug')))
          );


    ----------------------------------------------------------------------------
    -- 6. BUSCAR UNO POR ID O SLUG ('s1')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1' THEN

        SELECT jsonb_build_object(
            'course_id', c.course_id,
            'title', c.title,
            'slug', c.slug,
            'description', c.description,
            'short_description', c.short_description,
            'program_type', c.program_type,
            'delivery_mode', c.delivery_mode,
            'target_audience', c.target_audience,
            'price', c.price,
            'certificate_included', c.certificate_included,
            'certificate_price', c.certificate_price,
            'thumbnail_url', c.thumbnail_url,
            'status', c.status,
            'active_version_id', c.active_version_id,
            'total_academic_hours', cv.total_academic_hours,
            'synchronous_hours', cv.synchronous_hours,
            'complementary_hours', cv.complementary_hours,
            'theory_hours', cv.theory_hours,
            'practice_hours', cv.practice_hours,
            'duration_weeks', cv.duration_weeks,
            'recommended_frequency', cv.recommended_frequency,
            'min_passing_grade', cv.min_passing_grade,
            'min_attendance_percent', cv.min_attendance_percent,
            'published_at', c.published_at,
            'created_at', c.created_at
        )
        INTO v_result
        FROM public.courses c
        LEFT JOIN public.course_versions cv ON cv.version_id = c.active_version_id
        WHERE (p_data->>'course_id' IS NOT NULL AND c.course_id = (p_data->>'course_id')::bigint)
           OR (p_data->>'slug' IS NOT NULL AND c.slug = LOWER(TRIM(p_data->>'slug')));


    ----------------------------------------------------------------------------
    -- 7. OBTENER CURSO PARA EDICIÓN ADMIN ('s1_edit')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1_edit' THEN

        v_course_id := (p_data->>'course_id')::bigint;
        IF v_course_id IS NULL THEN
            RAISE EXCEPTION 'course_id es obligatorio' USING ERRCODE = 'P0400';
        END IF;

        SELECT jsonb_build_object(
            'course_id', c.course_id,
            'title', c.title,
            'slug', c.slug,
            'description', c.description,
            'short_description', c.short_description,
            'program_type', c.program_type,
            'delivery_mode', c.delivery_mode,
            'target_audience', c.target_audience,
            'price', c.price,
            'certificate_included', c.certificate_included,
            'certificate_price', c.certificate_price,
            'thumbnail_url', c.thumbnail_url,
            'status', c.status,
            'active_version_id', c.active_version_id,
            'total_academic_hours', cv.total_academic_hours,
            'synchronous_hours', cv.synchronous_hours,
            'complementary_hours', cv.complementary_hours,
            'theory_hours', cv.theory_hours,
            'practice_hours', cv.practice_hours,
            'duration_weeks', cv.duration_weeks,
            'recommended_frequency', cv.recommended_frequency,
            'min_passing_grade', cv.min_passing_grade,
            'min_attendance_percent', cv.min_attendance_percent,
            'requires_all_practices_made_up', cv.requires_all_practices_made_up,
            'makeup_counts_as_attendance', cv.makeup_counts_as_attendance,
            'requires_complementary_hours', cv.requires_complementary_hours,
            'requires_critical_competencies', cv.requires_critical_competencies,
            'published_at', c.published_at,
            'created_at', c.created_at,
            'teacher_ids', COALESCE(
                (
                    SELECT jsonb_agg(ct.user_id ORDER BY ct.user_id ASC)
                    FROM public.course_teachers ct
                    WHERE ct.course_id = c.course_id
                ),
                '[]'::jsonb
            ),
            'resources', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'resource_id', cr.resource_id,
                            'resource_type', cr.resource_type,
                            'title', cr.title,
                            'file_url', cr.file_url,
                            'sort_order', cr.sort_order
                        )
                        ORDER BY cr.sort_order ASC, cr.resource_id ASC
                    )
                    FROM public.course_resources cr
                    WHERE cr.course_id = c.course_id
                ),
                '[]'::jsonb
            ),
            'certificate_configs', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'certificate_type', cfg.certificate_type,
                            'template_id', cfg.template_id,
                            'price', cfg.price
                        )
                        ORDER BY cfg.certificate_type ASC
                    )
                    FROM public.course_certificate_config cfg
                    WHERE cfg.course_id = c.course_id AND cfg.template_id IS NOT NULL
                ),
                '[]'::jsonb
            )
        )
        INTO v_result
        FROM public.courses c
        LEFT JOIN public.course_versions cv ON cv.version_id = c.active_version_id
        WHERE c.course_id = v_course_id;

        IF v_result IS NULL THEN
            RAISE EXCEPTION 'No se encontró el curso' USING ERRCODE = 'P0404';
        END IF;


    ----------------------------------------------------------------------------
    -- 8. OPCIONES PARA FORMULARIO ADMIN ('form_options')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'form_options' THEN

        SELECT jsonb_build_object(
            'teachers', public.fnc_teachers('sc', '{}'::jsonb, p_context),
            'certificate_templates', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'template_id', t.template_id,
                            'name', t.name,
                            'status', t.status
                        )
                        ORDER BY t.name ASC
                    )
                    FROM public.certificate_templates t
                ),
                '[]'::jsonb
            )
        )
        INTO v_result;


    ----------------------------------------------------------------------------
    -- 9. COMBO DE CURSOS PUBLICADOS ('sc')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'sc' THEN

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'value', c.course_id,
                    'label', c.title
                )
                ORDER BY c.title ASC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.courses c
        WHERE c.status = 'published';

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_courses: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;


-- -----------------------------------------------------------------------------
-- 4. FUNCIÓN DE DOMINIO CERTIFICADOS: public.fnc_certificates (Evolucionada)
--    Absorbe el enriquecimiento de plantillas de CertificateService y evalúa
--    elegibilidad tanto financiera como académica.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fnc_certificates(
    p_action  character varying,
    p_data    jsonb DEFAULT '{}'::jsonb,
    p_context jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
AS $function$
DECLARE
    v_result            jsonb;
    v_enrollment_id     bigint;
    v_certificate_id    bigint;
    v_student_id        bigint;
    v_course_id         bigint;
    v_cohort_id         bigint;
    v_version_id        bigint;
    v_cert_config_id    bigint;
    v_template_id       bigint;
    v_code              text;
    v_cert_type         public.certificate_type_enum;
    v_exists            boolean;

    -- Reglas financieras y académicas
    v_course_price      numeric;
    v_cert_included     boolean;
    v_cert_price        numeric;
    v_course_paid       boolean := false;
    v_cert_paid         boolean := false;
    v_financial_ok      boolean := false;
    v_academic_ok       boolean := true;
    v_can_issue         boolean := false;
    v_business_case     text;
    v_reason            text;
    v_validate_payment  boolean;
    v_validate_academic boolean;
    v_payment_method    text;
    v_transaction_code  text;

    -- Snapshot inmutable
    v_snap_hours        numeric;
    v_snap_hours_unit   text;
    v_snap_date_text    text;
    v_snap_grade        numeric;
    v_version_rec       record;
    v_enrollment_rec    record;
BEGIN

    ----------------------------------------------------------------------------
    -- 1. GENERAR / EMITIR CERTIFICADO ('generate' o 'i')
    ----------------------------------------------------------------------------
    IF p_action IN ('generate', 'i') THEN

        v_student_id        := (p_data->>'student_id')::bigint;
        v_course_id         := (p_data->>'course_id')::bigint;
        v_cohort_id         := (p_data->>'cohort_id')::bigint;
        v_enrollment_id     := (p_data->>'enrollment_id')::bigint;
        v_cert_type         := COALESCE((p_data->>'certificate_type')::public.certificate_type_enum, 'approval'::public.certificate_type_enum);
        v_validate_payment  := COALESCE((p_data->>'validate_payment')::boolean, false);
        v_validate_academic := COALESCE((p_data->>'validate_academic')::boolean, false);
        v_payment_method    := COALESCE(NULLIF(TRIM(p_data->>'payment_method'), ''), 'manual_admin');
        v_transaction_code  := COALESCE(NULLIF(TRIM(p_data->>'transaction_code'), ''), 'TX-' || to_char(now(), 'YYYYMMDD-HH24MISS'));

        IF v_enrollment_id IS NOT NULL THEN
            SELECT enrollment_id, student_id, course_id, cohort_id, version_id, academic_status, final_grade
            INTO v_enrollment_rec
            FROM public.enrollments
            WHERE enrollment_id = v_enrollment_id;

            IF NOT FOUND THEN
                RAISE EXCEPTION 'La matrícula con ID % no existe', v_enrollment_id USING ERRCODE = 'P0404';
            END IF;

            v_student_id := v_enrollment_rec.student_id;
            v_course_id  := v_enrollment_rec.course_id;
            v_cohort_id  := v_enrollment_rec.cohort_id;
            v_version_id := v_enrollment_rec.version_id;
        END IF;

        IF v_student_id IS NULL OR v_course_id IS NULL THEN
            RAISE EXCEPTION 'student_id y course_id son obligatorios para emitir un certificado' USING ERRCODE = 'P0400';
        END IF;

        IF NOT EXISTS (SELECT 1 FROM public.users WHERE user_id = v_student_id) THEN
            RAISE EXCEPTION 'El alumno con ID % no existe', v_student_id USING ERRCODE = 'P0404';
        END IF;

        SELECT price, certificate_included, COALESCE(certificate_price, 0), active_version_id
        INTO v_course_price, v_cert_included, v_cert_price, v_version_id
        FROM public.courses
        WHERE course_id = v_course_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'El curso con ID % no existe', v_course_id USING ERRCODE = 'P0404';
        END IF;

        -- Obtener o crear matrícula en enrollments (retrocompatible)
        IF v_enrollment_id IS NULL THEN
            SELECT enrollment_id, version_id, academic_status, final_grade
            INTO v_enrollment_id, v_version_id, v_enrollment_rec.academic_status, v_enrollment_rec.final_grade
            FROM public.enrollments
            WHERE course_id = v_course_id
              AND student_id = v_student_id
              AND (v_cohort_id IS NULL OR cohort_id = v_cohort_id)
            ORDER BY enrollment_id DESC
            LIMIT 1;
        END IF;

        IF v_enrollment_id IS NULL THEN
            INSERT INTO public.enrollments (
                course_id,
                version_id,
                cohort_id,
                student_id,
                status,
                certificate_status,
                enrolled_at
            ) VALUES (
                v_course_id,
                v_version_id,
                v_cohort_id,
                v_student_id,
                'active'::public.enrollment_status,
                CASE
                    WHEN v_cert_included THEN 'included'::public.certificate_status_enum
                    WHEN v_cert_price > 0 THEN 'not_purchased'::public.certificate_status_enum
                    ELSE 'not_applicable'::public.certificate_status_enum
                END,
                now()
            )
            RETURNING enrollment_id INTO v_enrollment_id;
        END IF;

        -- Si se solicita validación académica estricta, evaluar según las reglas de la versión curricular
        IF v_validate_academic AND v_version_id IS NOT NULL THEN
            SELECT * INTO v_version_rec FROM public.course_versions WHERE version_id = v_version_id;
            IF FOUND AND (
                v_version_rec.min_passing_grade IS NOT NULL OR
                v_version_rec.min_attendance_percent IS NOT NULL OR
                v_version_rec.requires_critical_competencies
            ) THEN
                SELECT * INTO v_enrollment_rec FROM public.enrollments WHERE enrollment_id = v_enrollment_id;
                IF v_cert_type = 'approval' AND v_enrollment_rec.academic_status <> 'approved' THEN
                    RAISE EXCEPTION 'El estudiante aún no cumple todos los requisitos académicos para el Certificado de Aprobación (Estado actual: %)', v_enrollment_rec.academic_status USING ERRCODE = 'P0409';
                END IF;
            END IF;
        END IF;

        -- Verificar pagos completados
        SELECT EXISTS(
            SELECT 1 FROM public.payments
            WHERE enrollment_id = v_enrollment_id
              AND payment_type IN ('course', 'bundle')
              AND status = 'completed'
        ) INTO v_course_paid;

        SELECT EXISTS(
            SELECT 1 FROM public.payments
            WHERE enrollment_id = v_enrollment_id
              AND payment_type IN ('certificate', 'bundle')
              AND status = 'completed'
        ) INTO v_cert_paid;

        IF v_course_price = 0 THEN v_course_paid := true; END IF;
        IF NOT v_cert_included AND v_cert_price = 0 THEN v_cert_paid := true; END IF;

        -- Reglas financieras
        IF v_cert_included THEN
            v_business_case := 'certificate_included_in_course';
            IF v_course_paid THEN
                v_can_issue := true;
                v_reason := 'Certificado incluido: El curso se encuentra pagado.';
            ELSE
                IF v_validate_payment THEN
                    RAISE EXCEPTION 'Regla de negocio: El certificado está incluido en el curso, pero el curso aún no está pagado (Monto requerido: S/ %).', v_course_price USING ERRCODE = 'P0409';
                ELSE
                    INSERT INTO public.payments (
                        enrollment_id, payment_type, installment_number, amount, currency, payment_method, transaction_code, status, paid_at
                    ) VALUES (
                        v_enrollment_id, 'course', 1, v_course_price, 'PEN', v_payment_method, v_transaction_code, 'completed'::public.payment_status, now()
                    )
                    ON CONFLICT (enrollment_id, payment_type, installment_number) WHERE status = 'completed' DO NOTHING;

                    v_course_paid := true;
                    v_can_issue := true;
                    v_reason := 'Certificado incluido: Pago del curso registrado automáticamente en modo rápido.';
                END IF;
            END IF;
        ELSE
            v_business_case := 'certificate_paid_separately';
            IF NOT v_course_paid THEN
                IF v_validate_payment THEN
                    RAISE EXCEPTION 'Regla de negocio: Para acceder al certificado debe pagar primero el curso (Monto curso: S/ %).', v_course_price USING ERRCODE = 'P0409';
                ELSE
                    INSERT INTO public.payments (
                        enrollment_id, payment_type, installment_number, amount, currency, payment_method, transaction_code, status, paid_at
                    ) VALUES (
                        v_enrollment_id, 'course', 1, v_course_price, 'PEN', v_payment_method, v_transaction_code, 'completed'::public.payment_status, now()
                    )
                    ON CONFLICT (enrollment_id, payment_type, installment_number) WHERE status = 'completed' DO NOTHING;
                    v_course_paid := true;
                END IF;
            END IF;

            IF v_cert_paid THEN
                v_can_issue := true;
                v_reason := 'Certificado separado: Certificado y curso pagados satisfactoriamente.';
            ELSE
                IF v_validate_payment THEN
                    RAISE EXCEPTION 'Regla de negocio: Este certificado se adquiere por separado (Monto certificado: S/ %). Pago pendiente.', v_cert_price USING ERRCODE = 'P0409';
                ELSE
                    INSERT INTO public.payments (
                        enrollment_id, payment_type, installment_number, amount, currency, payment_method, transaction_code, status, paid_at
                    ) VALUES (
                        v_enrollment_id, 'certificate', 1, v_cert_price, 'PEN', v_payment_method, v_transaction_code || '-CERT', 'completed'::public.payment_status, now()
                    )
                    ON CONFLICT (enrollment_id, payment_type, installment_number) WHERE status = 'completed' DO NOTHING;

                    v_cert_paid := true;
                    v_can_issue := true;
                    v_reason := 'Certificado separado: Pago del certificado registrado automáticamente en modo rápido.';
                END IF;
            END IF;
        END IF;

        -- Configuración de plantilla
        SELECT course_certificate_config_id, template_id
        INTO v_cert_config_id, v_template_id
        FROM public.course_certificate_config
        WHERE course_id = v_course_id AND certificate_type = v_cert_type;

        IF v_cert_config_id IS NULL THEN
            SELECT template_id INTO v_template_id FROM public.certificate_templates WHERE status = 'active' LIMIT 1;
            IF v_template_id IS NULL THEN
                INSERT INTO public.certificate_templates (name, config_json, status)
                VALUES ('Plantilla Oficial FormaSalud', '{"institution": "FormaSalud"}'::jsonb, 'active')
                RETURNING template_id INTO v_template_id;
            END IF;

            INSERT INTO public.course_certificate_config (course_id, template_id, certificate_type, price)
            VALUES (v_course_id, v_template_id, v_cert_type, v_cert_price)
            RETURNING course_certificate_config_id INTO v_cert_config_id;
        END IF;

        -- Preparar Snapshot inmutable de horas y fecha desde plantilla o versión curricular
        SELECT
            COALESCE(
                NULLIF((t.config_json->>'hours')::numeric, 0),
                cv.total_academic_hours
            ),
            COALESCE(
                NULLIF(TRIM(t.config_json->>'hours_unit'), ''),
                'horas académicas'
            ),
            t.config_json->>'course_date_text',
            e.final_grade
        INTO v_snap_hours, v_snap_hours_unit, v_snap_date_text, v_snap_grade
        FROM public.enrollments e
        LEFT JOIN public.course_versions cv ON cv.version_id = e.version_id
        LEFT JOIN public.certificate_templates t ON t.template_id = v_template_id
        WHERE e.enrollment_id = v_enrollment_id;

        -- Generar código único FS-2026-XXXX si no se envía
        IF NULLIF(TRIM(p_data->>'certificate_code'), '') IS NOT NULL THEN
            v_code := UPPER(TRIM(p_data->>'certificate_code'));
        ELSE
            LOOP
                v_code := 'FS-2026-' || LPAD((FLOOR(RANDOM() * 9000 + 1000))::text, 4, '0');
                SELECT EXISTS(SELECT 1 FROM public.certificates WHERE certificate_code = v_code) INTO v_exists;
                EXIT WHEN NOT v_exists;
            END LOOP;
        END IF;

        UPDATE public.enrollments
        SET status             = 'completed'::public.enrollment_status,
            certificate_status = 'issued'::public.certificate_status_enum,
            payment_summary_status = CASE WHEN v_course_paid THEN 'paid' ELSE payment_summary_status END,
            updated_at         = now()
        WHERE enrollment_id = v_enrollment_id;

        INSERT INTO public.certificates (
            enrollment_id,
            course_certificate_config_id,
            certificate_code,
            certificate_type,
            snapshot_hours,
            snapshot_hours_unit,
            snapshot_date_text,
            snapshot_final_grade,
            status,
            issued_at
        ) VALUES (
            v_enrollment_id,
            v_cert_config_id,
            v_code,
            v_cert_type,
            v_snap_hours,
            v_snap_hours_unit,
            v_snap_date_text,
            v_snap_grade,
            'active'::public.issued_certificate_status,
            now()
        )
        ON CONFLICT (enrollment_id, certificate_type) DO UPDATE
        SET status               = 'active'::public.issued_certificate_status,
            snapshot_hours       = COALESCE(EXCLUDED.snapshot_hours, certificates.snapshot_hours),
            snapshot_hours_unit  = COALESCE(EXCLUDED.snapshot_hours_unit, certificates.snapshot_hours_unit),
            snapshot_date_text   = COALESCE(EXCLUDED.snapshot_date_text, certificates.snapshot_date_text),
            snapshot_final_grade = COALESCE(EXCLUDED.snapshot_final_grade, certificates.snapshot_final_grade),
            updated_at           = now()
        RETURNING certificate_id, certificate_code INTO v_certificate_id, v_code;

        PERFORM public.fnc_record_audit(p_context, 'fnc_certificates', 'generate', 'certificates', v_certificate_id, NULL, jsonb_build_object('code', v_code, 'enrollment_id', v_enrollment_id));

        v_result := public.fnc_certificates('s1', jsonb_build_object('certificate_id', v_certificate_id), p_context)
                    || jsonb_build_object(
                        'business_rule', jsonb_build_object(
                            'case', v_business_case,
                            'reason', v_reason,
                            'course_paid', v_course_paid,
                            'certificate_paid', v_cert_paid,
                            'validation_mode', CASE WHEN v_validate_payment THEN 'strict' ELSE 'fast_tracked' END
                        )
                    );


    ----------------------------------------------------------------------------
    -- 2. VERIFICAR ELEGIBILIDAD FINANCIERA Y ACADÉMICA ('check_eligibility')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'check_eligibility' THEN

        v_student_id := (p_data->>'student_id')::bigint;
        v_course_id  := (p_data->>'course_id')::bigint;

        IF v_student_id IS NULL OR v_course_id IS NULL THEN
            RAISE EXCEPTION 'student_id y course_id son obligatorios para consultar elegibilidad' USING ERRCODE = 'P0400';
        END IF;

        SELECT price, certificate_included, COALESCE(certificate_price, 0), active_version_id
        INTO v_course_price, v_cert_included, v_cert_price, v_version_id
        FROM public.courses
        WHERE course_id = v_course_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'El curso no existe' USING ERRCODE = 'P0404';
        END IF;

        SELECT * INTO v_enrollment_rec
        FROM public.enrollments
        WHERE course_id = v_course_id AND student_id = v_student_id
        ORDER BY enrollment_id DESC
        LIMIT 1;

        IF v_enrollment_rec.enrollment_id IS NOT NULL THEN
            SELECT EXISTS(
                SELECT 1 FROM public.payments
                WHERE enrollment_id = v_enrollment_rec.enrollment_id
                  AND payment_type IN ('course', 'bundle')
                  AND status = 'completed'
            ) INTO v_course_paid;

            SELECT EXISTS(
                SELECT 1 FROM public.payments
                WHERE enrollment_id = v_enrollment_rec.enrollment_id
                  AND payment_type IN ('certificate', 'bundle')
                  AND status = 'completed'
            ) INTO v_cert_paid;
        END IF;

        IF v_course_price = 0 THEN v_course_paid := true; END IF;
        IF NOT v_cert_included AND v_cert_price = 0 THEN v_cert_paid := true; END IF;

        v_financial_ok := CASE WHEN v_cert_included THEN v_course_paid ELSE (v_course_paid AND v_cert_paid) END;
        v_can_issue    := v_financial_ok;

        IF v_cert_included THEN
            v_reason := CASE
                WHEN v_course_paid THEN 'Certificado incluido: Curso pagado. Listo para emitir.'
                ELSE 'Certificado incluido: Falta realizar el pago del curso.'
            END;
        ELSE
            v_reason := CASE
                WHEN NOT v_course_paid THEN 'Certificado separado: Falta realizar el pago del curso.'
                WHEN NOT v_cert_paid THEN 'Certificado separado: Falta comprar el certificado adicional.'
                ELSE 'Certificado separado: Curso y certificado pagados. Listo para emitir.'
            END;
        END IF;

        v_result := jsonb_build_object(
            'student_id', v_student_id,
            'course_id', v_course_id,
            'enrollment_id', v_enrollment_rec.enrollment_id,
            'certificate_included', v_cert_included,
            'course_price', v_course_price,
            'certificate_price', v_cert_price,
            'course_paid', v_course_paid,
            'certificate_paid', v_cert_paid,
            'academic_status', COALESCE(v_enrollment_rec.academic_status, 'in_progress'),
            'final_grade', v_enrollment_rec.final_grade,
            'attendance_percent', v_enrollment_rec.attendance_percent,
            'critical_competencies_passed', v_enrollment_rec.critical_competencies_passed,
            'can_issue_certificate', v_can_issue,
            'recommended_certificate_type', CASE
                WHEN v_enrollment_rec.academic_status = 'failed_eligible_participation' THEN 'participation'
                ELSE 'approval'
            END,
            'reason', v_reason
        );


    ----------------------------------------------------------------------------
    -- 3. VERIFICACIÓN PÚBLICA DE CERTIFICADO ('verify')
    --    Incluye template_key, hours, hours_unit y omite documento personal
    ----------------------------------------------------------------------------
    ELSIF p_action = 'verify' THEN

        v_code := UPPER(TRIM(COALESCE(p_data->>'code', p_data->>'certificate_code', '')));

        IF v_code = '' THEN
            RAISE EXCEPTION 'El código de certificado es obligatorio para verificación' USING ERRCODE = 'P0400';
        END IF;

        SELECT jsonb_build_object(
            'valid', (c.status = 'active'),
            'certificate_id', c.certificate_id,
            'certificate_code', c.certificate_code,
            'certificate_type', c.certificate_type,
            'status', c.status,
            'issued_at', c.issued_at,
            'course_id', cr.course_id,
            'course_title', cr.title,
            'student_name', concat_ws(' ', u.name, u.last_name),
            'hours', COALESCE(c.snapshot_hours, (t.config_json->>'hours')::numeric, cv.total_academic_hours),
            'hours_unit', COALESCE(c.snapshot_hours_unit, t.config_json->>'hours_unit', 'horas académicas'),
            'course_date_text', COALESCE(c.snapshot_date_text, t.config_json->>'course_date_text'),
            'template_key', t.config_json->>'layout',
            'student', jsonb_build_object(
                'full_name', concat_ws(' ', u.name, u.last_name)
            ),
            'course', jsonb_build_object(
                'course_id', cr.course_id,
                'title', cr.title,
                'slug', cr.slug,
                'short_description', cr.short_description
            )
        )
        INTO v_result
        FROM public.certificates c
        JOIN public.enrollments e ON e.enrollment_id = c.enrollment_id
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses cr ON cr.course_id = e.course_id
        LEFT JOIN public.course_versions cv ON cv.version_id = COALESCE(e.version_id, cr.active_version_id)
        LEFT JOIN public.course_certificate_config cfg ON cfg.course_certificate_config_id = c.course_certificate_config_id
        LEFT JOIN public.certificate_templates t ON t.template_id = cfg.template_id
        WHERE UPPER(c.certificate_code) = v_code;

        IF v_result IS NULL THEN
            v_result := jsonb_build_object(
                'valid', false,
                'message', 'Certificado no encontrado con el código especificado'
            );
        END IF;


    ----------------------------------------------------------------------------
    -- 4. LISTAR CERTIFICADOS EMITIDOS ('s') Y MIS CERTIFICADOS ('mine')
    ----------------------------------------------------------------------------
    ELSIF p_action IN ('s', 'mine') THEN

        IF p_action = 'mine' THEN
            v_student_id := COALESCE(
                (p_data->>'student_id')::bigint,
                (p_context->>'actor_user_id')::bigint
            );
        END IF;

        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object(
                    'certificate_id', c.certificate_id,
                    'certificate_code', c.certificate_code,
                    'certificate_type', c.certificate_type,
                    'status', c.status,
                    'issued_at', c.issued_at,
                    'student_id', u.user_id,
                    'student_name', concat_ws(' ', u.name, u.last_name),
                    'document_number', u.document_number,
                    'course_id', cr.course_id,
                    'course_title', cr.title,
                    'hours', COALESCE(c.snapshot_hours, (t.config_json->>'hours')::numeric, cv.total_academic_hours),
                    'hours_unit', COALESCE(c.snapshot_hours_unit, t.config_json->>'hours_unit', 'horas académicas'),
                    'course_date_text', COALESCE(c.snapshot_date_text, t.config_json->>'course_date_text'),
                    'template_key', t.config_json->>'layout'
                )
                ORDER BY c.issued_at DESC
            ),
            '[]'::jsonb
        )
        INTO v_result
        FROM public.certificates c
        JOIN public.enrollments e ON e.enrollment_id = c.enrollment_id
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses cr ON cr.course_id = e.course_id
        LEFT JOIN public.course_versions cv ON cv.version_id = COALESCE(e.version_id, cr.active_version_id)
        LEFT JOIN public.course_certificate_config cfg ON cfg.course_certificate_config_id = c.course_certificate_config_id
        LEFT JOIN public.certificate_templates t ON t.template_id = cfg.template_id
        WHERE (p_action = 's' OR u.user_id = v_student_id);


    ----------------------------------------------------------------------------
    -- 5. BUSCAR UNO POR ID O CÓDIGO ('s1')
    ----------------------------------------------------------------------------
    ELSIF p_action = 's1' THEN

        SELECT jsonb_build_object(
            'certificate_id', c.certificate_id,
            'certificate_code', c.certificate_code,
            'certificate_type', c.certificate_type,
            'status', c.status,
            'issued_at', c.issued_at,
            'hours', COALESCE(c.snapshot_hours, (t.config_json->>'hours')::numeric, cv.total_academic_hours),
            'hours_unit', COALESCE(c.snapshot_hours_unit, t.config_json->>'hours_unit', 'horas académicas'),
            'course_date_text', COALESCE(c.snapshot_date_text, t.config_json->>'course_date_text'),
            'template_key', t.config_json->>'layout',
            'student', jsonb_build_object(
                'user_id', u.user_id,
                'name', concat_ws(' ', u.name, u.last_name),
                'document_type', u.document_type,
                'document_number', u.document_number,
                'email', u.email
            ),
            'course', jsonb_build_object(
                'course_id', cr.course_id,
                'title', cr.title,
                'slug', cr.slug
            )
        )
        INTO v_result
        FROM public.certificates c
        JOIN public.enrollments e ON e.enrollment_id = c.enrollment_id
        JOIN public.users u ON u.user_id = e.student_id
        JOIN public.courses cr ON cr.course_id = e.course_id
        LEFT JOIN public.course_versions cv ON cv.version_id = COALESCE(e.version_id, cr.active_version_id)
        LEFT JOIN public.course_certificate_config cfg ON cfg.course_certificate_config_id = c.course_certificate_config_id
        LEFT JOIN public.certificate_templates t ON t.template_id = cfg.template_id
        WHERE (p_data->>'certificate_id' IS NOT NULL AND c.certificate_id = (p_data->>'certificate_id')::bigint)
           OR (p_data->>'certificate_code' IS NOT NULL AND UPPER(c.certificate_code) = UPPER(TRIM(p_data->>'certificate_code')));


    ----------------------------------------------------------------------------
    -- 6. REVOCAR CERTIFICADO ('revoke')
    ----------------------------------------------------------------------------
    ELSIF p_action = 'revoke' THEN

        v_certificate_id := (p_data->>'certificate_id')::bigint;
        IF v_certificate_id IS NULL THEN
            RAISE EXCEPTION 'certificate_id es obligatorio para revocar' USING ERRCODE = 'P0400';
        END IF;

        UPDATE public.certificates
        SET status         = 'revoked'::public.issued_certificate_status,
            revoked_at     = now(),
            revoked_reason = NULLIF(TRIM(p_data->>'reason'), ''),
            updated_at     = now()
        WHERE certificate_id = v_certificate_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Certificado no encontrado' USING ERRCODE = 'P0404';
        END IF;

        PERFORM public.fnc_record_audit(p_context, 'fnc_certificates', 'revoke', 'certificates', v_certificate_id, NULL, p_data);

        v_result := public.fnc_certificates('s1', jsonb_build_object('certificate_id', v_certificate_id), p_context);

    ELSE
        RAISE EXCEPTION 'Acción no válida para fnc_certificates: %', p_action USING ERRCODE = 'P0400';
    END IF;

    RETURN COALESCE(v_result, '{}'::jsonb);
END;
$function$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO formasalud_user;

COMMIT;
