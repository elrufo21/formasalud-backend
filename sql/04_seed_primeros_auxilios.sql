-- =============================================================================
-- FORMASALUD LMS — SCRIPT 04: CARGA CURRICULAR "PRIMEROS AUXILIOS" (VÍA fnc_execute)
-- Curso: "Primeros Auxilios y Respuesta Rápida ante Emergencias Comunes"
-- Garantía: Idempotente. Si el curso ya existe por su slug, actualiza su
--           versión curricular v1.0, sus 3 módulos, 12 clases y evaluaciones.
-- =============================================================================

BEGIN;

DO $$
DECLARE
    v_course_res    jsonb;
    v_course_id     bigint;
    v_version_id    bigint;
    v_mod1_id       bigint;
    v_mod2_id       bigint;
    v_mod3_id       bigint;
    v_grp_prac_id   bigint;
    v_grp_exam_id   bigint;
    v_grp_sim_id    bigint;
    v_grp_fin_id    bigint;
    v_grp_act_id    bigint;
    v_slug          constant text := 'primeros-auxilios-y-respuesta-rapida-ante-emergencias-comunes';
BEGIN

    -- 1. Crear o actualizar el curso comercial y su versión curricular v1.0
    SELECT course_id INTO v_course_id FROM public.courses WHERE slug = v_slug;

    IF v_course_id IS NULL THEN
        v_course_res := public.fnc_execute(
            'fnc_courses',
            'i',
            jsonb_build_object(
                'title', 'Primeros Auxilios y Respuesta Rápida ante Emergencias Comunes',
                'slug', v_slug,
                'short_description', 'Capacitación teórica y práctica para evaluar escenas de emergencia, controlar signos vitales, atender traumatismos, hemorragias, inyectables, amagos de incendio y ejecutar RCP/DEA y maniobra de Heimlich.',
                'description', 'Las emergencias domésticas, laborales y en la vía pública ocurren con frecuencia, y los primeros minutos son decisivos. Este curso capacita a personas sin formación sanitaria para evaluar una escena con seguridad, activar la cadena de ayuda, brindar atención inicial y actuar con rapidez en situaciones comunes hasta la llegada de personal especializado.',
                'program_type', 'course',
                'delivery_mode', 'hybrid',
                'target_audience', 'Público en general',
                'price', 0,
                'certificate_included', true,
                'status', 'draft',
                'version_code', 'v1.0',
                'total_academic_hours', 50,
                'synchronous_hours', 36,
                'complementary_hours', 14,
                'theory_hours', 19,
                'practice_hours', 31,
                'duration_weeks', 12,
                'recommended_frequency', '1 sesión semanal, los días sábados (3 horas académicas por sesión)',
                'min_passing_grade', 14.00,
                'min_attendance_percent', 80.00,
                'requires_all_practices_made_up', true,
                'makeup_counts_as_attendance', true,
                'requires_complementary_hours', true,
                'requires_critical_competencies', true,
                'issue_participation_on_academic_fail', true
            ),
            '{"actor_roles": ["admin"]}'::jsonb
        );
        v_course_id := (v_course_res->>'course_id')::bigint;
    ELSE
        v_course_res := public.fnc_execute(
            'fnc_courses',
            'u',
            jsonb_build_object(
                'course_id', v_course_id,
                'title', 'Primeros Auxilios y Respuesta Rápida ante Emergencias Comunes',
                'slug', v_slug,
                'short_description', 'Capacitación teórica y práctica para evaluar escenas de emergencia, controlar signos vitales, atender traumatismos, hemorragias, inyectables, amagos de incendio y ejecutar RCP/DEA y maniobra de Heimlich.',
                'description', 'Las emergencias domésticas, laborales y en la vía pública ocurren con frecuencia, y los primeros minutos son decisivos. Este curso capacita a personas sin formación sanitaria para evaluar una escena con seguridad, activar la cadena de ayuda, brindar atención inicial y actuar con rapidez en situaciones comunes hasta la llegada de personal especializado.',
                'program_type', 'course',
                'delivery_mode', 'hybrid',
                'target_audience', 'Público en general',
                'total_academic_hours', 50,
                'synchronous_hours', 36,
                'complementary_hours', 14,
                'theory_hours', 19,
                'practice_hours', 31,
                'duration_weeks', 12,
                'recommended_frequency', '1 sesión semanal, los días sábados (3 horas académicas por sesión)',
                'min_passing_grade', 14.00,
                'min_attendance_percent', 80.00,
                'requires_all_practices_made_up', true,
                'makeup_counts_as_attendance', true,
                'requires_complementary_hours', true,
                'requires_critical_competencies', true
            ),
            '{"actor_roles": ["admin"]}'::jsonb
        );
    END IF;

    SELECT active_version_id INTO v_version_id FROM public.courses WHERE course_id = v_course_id;

    -- 2. Crear los 3 Módulos Curriculares
    v_mod1_id := (public.fnc_execute('fnc_curriculum', 'save_module', jsonb_build_object(
        'version_id', v_version_id,
        'module_number', 1,
        'title', 'MÓDULO I: Fundamentos de Primeros Auxilios y Atención Inicial',
        'description', 'Evaluación de la escena, monitoreo de signos vitales y manejo inicial de lesiones, hemorragias, quemaduras e inmovilizaciones.'
    ))->>'module_id')::bigint;

    v_mod2_id := (public.fnc_execute('fnc_curriculum', 'save_module', jsonb_build_object(
        'version_id', v_version_id,
        'module_number', 2,
        'title', 'MÓDULO II: Procedimientos de Atención Inmediata y Respuesta ante Emergencias',
        'description', 'Fundamentos y práctica de bioseguridad, administración de inyectables de urgencia, control inicial de incendios, uso de extintores y evacuación.'
    ))->>'module_id')::bigint;

    v_mod3_id := (public.fnc_execute('fnc_curriculum', 'save_module', jsonb_build_object(
        'version_id', v_version_id,
        'module_number', 3,
        'title', 'MÓDULO III: Respuesta ante Emergencias Críticas y Soporte Inicial',
        'description', 'Emergencias cardiovasculares y neurológicas, RCP de calidad, uso del DEA, maniobra de Heimlich, simulacro integrador y evaluación final.'
    ))->>'module_id')::bigint;

    -- 3. Crear las 12 Clases (course_lessons) con su temario oficial
    -- MÓDULO I (Clases 1 a 4)
    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod1_id,
        'lesson_number', 1, 'week_number', 1, 'month_number', 1,
        'title', 'Clase 1: Evaluación inicial y reconocimiento de signos vitales',
        'lesson_type', 'theory', 'academic_hours', 3, 'is_mandatory_practice', false,
        'syllabus_topics', jsonb_build_array(
            'Evaluación de la escena y seguridad del rescatista.',
            'Activación del sistema de emergencias (qué informar, cómo y a quién llamar).',
            'Reconocimiento y parámetros de los signos vitales esenciales (pulso, respiración, presión arterial, temperatura, saturación y glucosa) en adultos, niños y lactantes.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod1_id,
        'lesson_number', 2, 'week_number', 2, 'month_number', 1,
        'title', 'Clase 2: Control y monitoreo de signos vitales',
        'lesson_type', 'practice', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Toma de pulso, frecuencia respiratoria, saturación de oxígeno.',
            'Toma de presión arterial y control de temperatura.',
            'Toma de glucosa capilar y reconocimiento de alteraciones (hipoglucemia e hiperglucemia).'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod1_id,
        'lesson_number', 3, 'week_number', 3, 'month_number', 1,
        'title', 'Clase 3: Manejo inicial de lesiones y accidentes frecuentes',
        'lesson_type', 'theory', 'academic_hours', 3, 'is_mandatory_practice', false,
        'syllabus_topics', jsonb_build_array(
            'Atención de caídas y traumatismos.',
            'Manejo de cortes y hemorragias.',
            'Atención inicial de quemaduras.',
            'Lesiones por accidentes domésticos.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod1_id,
        'lesson_number', 4, 'week_number', 4, 'month_number', 1,
        'title', 'Clase 4: Control de hemorragias, quemaduras e inmovilización',
        'lesson_type', 'practice', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Técnicas de vendaje y control de sangrado.',
            'Inmovilización inicial de extremidades.',
            'Manejo práctico de quemaduras.',
            'Uso práctico del botiquín de primeros auxilios.',
            'Evaluación: Primera evaluación escrita del Módulo I (clases 1 a 4).'
        )
    ));

    -- MÓDULO II (Clases 5 a 8)
    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod2_id,
        'lesson_number', 5, 'week_number', 5, 'month_number', 2,
        'title', 'Clase 5: Fundamentos de administración de inyectables y bioseguridad',
        'lesson_type', 'theory', 'academic_hours', 3, 'is_mandatory_practice', false,
        'syllabus_topics', jsonb_build_array(
            'Principios de bioseguridad y manejo de materiales punzocortantes.',
            'Tipos de medicamentos de urgencia y vías de administración.',
            'Técnica y zonas de aplicación subcutánea en pacientes diabéticos.',
            'Técnica y zonas de aplicación intramuscular en situaciones frecuentes.',
            'Complicaciones y medidas de seguridad durante la administración de inyectables.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod2_id,
        'lesson_number', 6, 'week_number', 6, 'month_number', 2,
        'title', 'Clase 6: Aplicación práctica de inyectables en urgencias',
        'lesson_type', 'practice', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Preparación de materiales y bioseguridad.',
            'Manejo inicial ante reacciones adversas inmediatas.',
            'Simulación práctica de preparación y aplicación de medicamentos.',
            'Técnica práctica de administración subcutánea.',
            'Técnica práctica de administración intramuscular.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod2_id,
        'lesson_number', 7, 'week_number', 7, 'month_number', 2,
        'title', 'Clase 7: Control inicial de incendios y seguridad en emergencias',
        'lesson_type', 'theory', 'academic_hours', 3, 'is_mandatory_practice', false,
        'syllabus_topics', jsonb_build_array(
            'Tipos de fuego y riesgos asociados.',
            'Clasificación y uso de extintores.',
            'Prevención de incendios en hogar y trabajo.',
            'Protocolos de evacuación y zonas seguras.',
            'Organización de respuesta ante emergencias comunes.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod2_id,
        'lesson_number', 8, 'week_number', 8, 'month_number', 2,
        'title', 'Clase 8: Manejo de extintores, evacuación y respuesta organizada',
        'lesson_type', 'practice', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Uso práctico de extintores.',
            'Simulación de control de incendio inicial.',
            'Evaluación práctica de la escena y del paciente.',
            'Identificación de alteraciones del estado de conciencia y posición lateral de seguridad.',
            'Técnicas operativas de evacuación.',
            'Evaluación: Segunda evaluación escrita (clases 5 a 8).'
        )
    ));

    -- MÓDULO III (Clases 9 a 12)
    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'lesson_number', 9, 'week_number', 9, 'month_number', 3,
        'title', 'Clase 9: Identificación de emergencias cardiovasculares y neurológicas',
        'lesson_type', 'theory', 'academic_hours', 3, 'is_mandatory_practice', false,
        'syllabus_topics', jsonb_build_array(
            'Identificación del paro cardiorrespiratorio.',
            'Signos de infarto y accidente cerebrovascular.',
            'Manejo inicial de desmayos y convulsiones.',
            'Identificación de asfixia (parcial vs. total).',
            'Activación oportuna del sistema de emergencias.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'lesson_number', 10, 'week_number', 10, 'month_number', 3,
        'title', 'Clase 10: Reanimación cardiopulmonar (RCP) para respuesta inmediata',
        'lesson_type', 'practice', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Ejecución de RCP en situaciones de emergencia.',
            'Coordinación correcta de compresiones torácicas.',
            'Manejo del DEA en pacientes adultos, pediátricos y lactantes.',
            'Simulación práctica de paro cardiorrespiratorio.',
            'Maniobra de Heimlich en adultos, niños, lactantes, embarazadas, personas con obesidad y Auto-Heimlich.',
            'Evaluación: Tercera evaluación escrita (clases 9 y 10).'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'lesson_number', 11, 'week_number', 11, 'month_number', 3,
        'title', 'Clase 11: Simulacro integrador de emergencias',
        'lesson_type', 'simulation', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Escenarios combinados (accidente doméstico, atragantamiento, paro cardiorrespiratorio, incendio con heridos).',
            'Trabajo en equipo, roles y comunicación en la escena.',
            'Repaso de puntos críticos y retroalimentación individual.'
        )
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_lesson', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'lesson_number', 12, 'week_number', 12, 'month_number', 3,
        'title', 'Clase 12: Evaluación final y certificación',
        'lesson_type', 'final_evaluation', 'academic_hours', 3, 'is_mandatory_practice', true,
        'syllabus_topics', jsonb_build_array(
            'Evaluación práctica final por estaciones (signos vitales, hemorragias e inmovilización, inyectables, extintor, RCP/DEA y Heimlich).',
            'Evaluación escrita final.',
            'Retroalimentación, encuesta de satisfacción y ceremonia de entrega de certificados.'
        )
    ));

    -- 4. Configurar el Sistema de Evaluación Ponderado (35% + 25% + 10% + 25% + 5% = 100%)
    --    más las 2 Competencias Críticas Obligatorias (Gatekeepers)

    -- GRUPO 1: Evaluaciones prácticas (35 %)
    v_grp_prac_id := (public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'code', 'GRP_PRACTICAS',
        'title', 'Evaluaciones prácticas (Clases 2, 4, 6, 8 y 10)',
        'assessment_type', 'group', 'weight_percent', 35.00, 'sort_order', 1
    ))->>'assessment_id')::bigint;

    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_prac_id, 'module_id', v_mod1_id,
        'code', 'PRAC_C2', 'title', 'Práctica 1 (Clase 2): Control y monitoreo de signos vitales',
        'assessment_type', 'practical_checklist', 'weight_percent', 20.00, 'sort_order', 1
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_prac_id, 'module_id', v_mod1_id,
        'code', 'PRAC_C4', 'title', 'Práctica 2 (Clase 4): Control de hemorragias, quemaduras e inmovilización',
        'assessment_type', 'practical_checklist', 'weight_percent', 20.00, 'sort_order', 2
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_prac_id, 'module_id', v_mod2_id,
        'code', 'PRAC_C6', 'title', 'Práctica 3 (Clase 6): Aplicación práctica de inyectables en urgencias',
        'assessment_type', 'practical_checklist', 'weight_percent', 20.00, 'sort_order', 3
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_prac_id, 'module_id', v_mod2_id,
        'code', 'PRAC_C8', 'title', 'Práctica 4 (Clase 8): Manejo de extintores, evacuación y respuesta organizada',
        'assessment_type', 'practical_checklist', 'weight_percent', 20.00, 'sort_order', 4
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_prac_id, 'module_id', v_mod3_id,
        'code', 'PRAC_C10', 'title', 'Práctica 5 (Clase 10): Ejecución de RCP, DEA y maniobra de Heimlich',
        'assessment_type', 'practical_checklist', 'weight_percent', 20.00, 'sort_order', 5
    ));

    -- GRUPO 2: Evaluaciones escritas de módulo (25 %)
    v_grp_exam_id := (public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'code', 'GRP_ESCRITAS_MODULO',
        'title', 'Evaluaciones escritas de módulo (3)',
        'assessment_type', 'group', 'weight_percent', 25.00, 'sort_order', 2
    ))->>'assessment_id')::bigint;

    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_exam_id, 'module_id', v_mod1_id,
        'code', 'EXAM_MOD1', 'title', 'Primera evaluación escrita — Módulo I (Clases 1 a 4)',
        'assessment_type', 'written_exam', 'weight_percent', 33.33, 'sort_order', 1
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_exam_id, 'module_id', v_mod2_id,
        'code', 'EXAM_MOD2', 'title', 'Segunda evaluación escrita — Módulo II (Clases 5 a 8)',
        'assessment_type', 'written_exam', 'weight_percent', 33.33, 'sort_order', 2
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_exam_id, 'module_id', v_mod3_id,
        'code', 'EXAM_MOD3', 'title', 'Tercera evaluación escrita — Módulo III (Clases 9 y 10)',
        'assessment_type', 'written_exam', 'weight_percent', 33.34, 'sort_order', 3
    ));

    -- GRUPO 3: Simulacro integrador (10 %)
    v_grp_sim_id := (public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id, 'code', 'GRP_SIMULACRO',
        'title', 'Simulacro integrador de emergencias (Clase 11)',
        'assessment_type', 'simulation', 'weight_percent', 10.00, 'sort_order', 3
    ))->>'assessment_id')::bigint;

    -- GRUPO 4: Evaluación final práctica y escrita (25 % -> 15 % estaciones + 10 % escrita)
    v_grp_fin_id := (public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id, 'code', 'GRP_EVAL_FINAL',
        'title', 'Evaluación final práctica y escrita (Clase 12)',
        'assessment_type', 'group', 'weight_percent', 25.00, 'sort_order', 4
    ))->>'assessment_id')::bigint;

    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_fin_id, 'module_id', v_mod3_id,
        'code', 'FIN_ESTACIONES',
        'title', 'Evaluación práctica final por estaciones (15 % del curso / 60 % de evaluación final)',
        'assessment_type', 'final_station', 'weight_percent', 60.00, 'sort_order', 1
    ));
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'parent_assessment_id', v_grp_fin_id, 'module_id', v_mod3_id,
        'code', 'FIN_ESCRITA',
        'title', 'Evaluación escrita final (10 % del curso / 40 % de evaluación final)',
        'assessment_type', 'written_exam', 'weight_percent', 40.00, 'sort_order', 2
    ));

    -- GRUPO 5: Participación y actitud (5 %)
    v_grp_act_id := (public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'code', 'GRP_ACTITUD',
        'title', 'Participación y actitud',
        'assessment_type', 'attitude', 'weight_percent', 5.00, 'sort_order', 5
    ))->>'assessment_id')::bigint;

    -- COMPETENCIAS CRÍTICAS OBLIGATORIAS (Gatekeepers — Aprobación obligatoria >= 14.00)
    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'code', 'CRIT_RCP_DEA',
        'title', 'Competencia Crítica Obligatoria: RCP de calidad y uso del DEA (Adulto, Niño y Lactante)',
        'assessment_type', 'critical_competency',
        'weight_percent', 0.00, 'max_score', 20.00, 'min_passing_score', 14.00,
        'is_critical_gatekeeper', true, 'sort_order', 6
    ));

    PERFORM public.fnc_execute('fnc_curriculum', 'save_assessment', jsonb_build_object(
        'version_id', v_version_id, 'module_id', v_mod3_id,
        'code', 'CRIT_HEIMLICH',
        'title', 'Competencia Crítica Obligatoria: Maniobra de Heimlich (Adultos, Niños, Lactantes, Embarazadas y Auto-Heimlich)',
        'assessment_type', 'critical_competency',
        'weight_percent', 0.00, 'max_score', 20.00, 'min_passing_score', 14.00,
        'is_critical_gatekeeper', true, 'sort_order', 7
    ));

END $$;

COMMIT;
