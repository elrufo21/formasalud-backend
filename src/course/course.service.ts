import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { ExecuteService } from '../execute/execute.service';
import { DatabaseService } from '../database/database.service';
import {
  CreateCourseDto,
  CreateCourseEnrollmentDto,
  GradeEnrollmentAssessmentDto,
  RecalculateEnrollmentDto,
  RecordSessionAttendanceDto,
  RecordSessionMakeupDto,
  SaveCourseAssessmentDto,
  SaveCourseCohortDto,
  SaveCourseLessonDto,
  SaveCourseModuleDto,
  UpdateCohortSessionDto,
} from './course.dto';

@Injectable()
export class CourseService {
  constructor(
    private readonly executeService: ExecuteService,
    private readonly databaseService: DatabaseService,
  ) {}

  async create(createCourseDto: CreateCourseDto) {
    const teacherIds = this.normalizeTeacherIds(createCourseDto.teacher_ids ?? []);
    this.validateRelations(
      teacherIds,
      createCourseDto.resources ?? [],
      createCourseDto.certificate_configs ?? [],
    );

    const normalizedDurationWeeks =
      createCourseDto.duration_weeks != null && Number(createCourseDto.duration_weeks) > 0
        ? Number(createCourseDto.duration_weeks)
        : null;

    return this.executeService.execute('courses', 'i', {
      ...createCourseDto,
      duration_weeks: normalizedDurationWeeks,
      teacher_ids: teacherIds,
    } as unknown as Record<string, unknown>);
  }

  getFormOptions() {
    return this.executeService.execute('courses', 'form_options');
  }

  findForEdit(courseId: number) {
    return this.executeService.execute('courses', 's1_edit', {
      course_id: courseId,
    });
  }

  async update(courseId: number, dto: CreateCourseDto) {
    const teacherIds = this.normalizeTeacherIds(dto.teacher_ids ?? []);
    this.validateRelations(
      teacherIds,
      dto.resources ?? [],
      dto.certificate_configs ?? [],
    );

    if (
      !dto.title?.trim() ||
      !dto.slug?.trim() ||
      !Number.isFinite(Number(dto.price ?? 0)) ||
      Number(dto.price ?? 0) < 0
    ) {
      throw new BadRequestException('Los datos principales del curso no son válidos');
    }

    const normalizedDurationWeeks =
      dto.duration_weeks != null && Number(dto.duration_weeks) > 0
        ? Number(dto.duration_weeks)
        : null;

    return this.executeService.execute('courses', 'u', {
      ...dto,
      duration_weeks: normalizedDurationWeeks,
      course_id: courseId,
      teacher_ids: teacherIds,
    } as unknown as Record<string, unknown>);
  }

  findAll() {
    return this.executeService.execute('courses', 's');
  }

  async assertCourseTeacherOrAdmin(
    courseId: number,
    user: { user_id: number; roles: string[] },
  ) {
    if (user.roles?.includes('admin')) {
      return;
    }
    const res = await this.databaseService.query(
      `SELECT 1 FROM public.course_teachers
       WHERE course_id = $1 AND teacher_id = $2
       LIMIT 1`,
      [courseId, user.user_id],
    );
    if ((res.rowCount ?? 0) === 0) {
      throw new ForbiddenException(
        'No estás asignado como docente en este curso.',
      );
    }
  }

  async findAssignedToTeacher(teacherId: number) {
    const res = await this.databaseService.query(
      `SELECT
         c.course_id,
         c.title,
         c.slug,
         c.short_description,
         c.description,
         c.price,
         c.certificate_included,
         c.certificate_price,
         c.thumbnail_url,
         c.status,
         c.program_type,
         c.delivery_mode,
         c.total_academic_hours,
         c.duration_weeks,
         c.published_at,
         c.created_at
       FROM public.courses c
       JOIN public.course_teachers ct ON ct.course_id = c.course_id
       WHERE ct.teacher_id = $1
       ORDER BY c.course_id DESC`,
      [teacherId],
    );
    return res.rows;
  }

  findPublished() {
    return this.executeService.execute('courses', 's_public');
  }

  async findPublishedOne(slug: string) {
    const result = await this.executeService.execute('courses', 's1_public', {
      slug,
    });
    if (!result || (typeof result === 'object' && !('course_id' in result))) {
      return null;
    }
    return result;
  }

  getCombo() {
    return this.executeService.execute('courses', 'sc');
  }

  findOne(idOrSlug: string) {
    const isNum = !isNaN(Number(idOrSlug));
    return this.executeService.execute(
      'courses',
      's1',
      isNum ? { course_id: Number(idOrSlug) } : { slug: idOrSlug },
    );
  }

  // --- Estructura Curricular (Módulos, Clases, Evaluaciones) ---
  getSyllabus(courseId: number, versionId?: number) {
    return this.executeService.execute('curriculum', 'get_syllabus', {
      course_id: courseId,
      ...(versionId ? { version_id: versionId } : {}),
    });
  }

  saveModule(dto: SaveCourseModuleDto) {
    return this.executeService.execute(
      'curriculum',
      'save_module',
      dto as unknown as Record<string, unknown>,
    );
  }

  deleteModule(moduleId: number) {
    return this.executeService.execute('curriculum', 'delete_module', {
      module_id: moduleId,
    });
  }

  saveLesson(dto: SaveCourseLessonDto) {
    return this.executeService.execute(
      'curriculum',
      'save_lesson',
      dto as unknown as Record<string, unknown>,
    );
  }

  deleteLesson(lessonId: number) {
    return this.executeService.execute('curriculum', 'delete_lesson', {
      lesson_id: lessonId,
    });
  }

  saveAssessment(dto: SaveCourseAssessmentDto) {
    return this.executeService.execute(
      'curriculum',
      'save_assessment',
      dto as unknown as Record<string, unknown>,
    );
  }

  deleteAssessment(assessmentId: number) {
    return this.executeService.execute('curriculum', 'delete_assessment', {
      assessment_id: assessmentId,
    });
  }

  // --- Promociones / Ediciones (Cohorts) ---
  getCohorts(courseId?: number) {
    return this.executeService.execute(
      'cohorts',
      's',
      courseId ? { course_id: courseId } : {},
    );
  }

  getCohortDetail(cohortId: number) {
    return this.executeService.execute('cohorts', 's1', {
      cohort_id: cohortId,
    });
  }

  saveCohort(dto: SaveCourseCohortDto) {
    return this.executeService.execute(
      'cohorts',
      'i',
      dto as unknown as Record<string, unknown>,
    );
  }

  updateCohortSession(cohortSessionId: number, dto: UpdateCohortSessionDto) {
    return this.executeService.execute('cohorts', 'update_session', {
      ...dto,
      cohort_session_id: cohortSessionId,
    } as unknown as Record<string, unknown>);
  }

  getCourseEnrollments(courseId: number, cohortId?: number) {
    return this.executeService.execute('enrollments', 's', {
      course_id: courseId,
      ...(cohortId ? { cohort_id: cohortId } : {}),
    });
  }

  getMyEnrollments(studentId: number) {
    return this.executeService.execute('enrollments', 'mine', {
      student_id: studentId,
    });
  }

  async enrollFreeStudent(courseId: number, studentId: number) {
    const course = (await this.executeService.execute('courses', 's1', {
      course_id: courseId,
    })) as Record<string, unknown> | null;
    if (!course || !('course_id' in course)) {
      throw new NotFoundException('Curso no encontrado');
    }
    if (course.status !== 'published') {
      throw new BadRequestException(
        'Este curso no está disponible para matrícula en este momento',
      );
    }
    if (Number(course.price ?? 0) > 0) {
      throw new BadRequestException(
        'Este programa requiere pago. Confirma tu inscripción con un asesor.',
      );
    }

    const existingList = (await this.getMyEnrollments(studentId)) as
      | Array<Record<string, unknown>>
      | undefined;
    const existing = Array.isArray(existingList)
      ? existingList.find((item) => Number(item.course_id) === courseId)
      : undefined;
    if (existing) {
      return existing;
    }

    return this.executeService.execute('enrollments', 'enroll', {
      course_id: courseId,
      student_id: studentId,
    });
  }

  async getStudentCourseMaterial(
    courseId: number,
    studentId: number,
    isAdmin: boolean,
  ) {
    const enrollments = (await this.getMyEnrollments(studentId)) as
      | Array<Record<string, unknown>>
      | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId) ?? null
      : null;

    if (!enrollment && !isAdmin) {
      throw new ForbiddenException(
        'Debes estar matriculado en este curso para acceder al material.',
      );
    }

    const course = (await this.executeService.execute('courses', 's1_edit', {
      course_id: courseId,
    })) as Record<string, unknown> | null;
    if (!course || !('course_id' in course)) {
      throw new NotFoundException('Curso no encontrado');
    }

    const syllabus = await this.getSyllabus(courseId).catch(() => null);

    let certificatePaid =
      Boolean(course.certificate_included) ||
      Number(course.certificate_price ?? 0) === 0;

    if (!certificatePaid && enrollment?.enrollment_id) {
      const paidRes = await this.databaseService.query(
        `SELECT 1 FROM public.payments
         WHERE enrollment_id = $1
           AND payment_type IN ('certificate', 'bundle')
           AND status = 'completed'
         LIMIT 1`,
        [Number(enrollment.enrollment_id)],
      );
      certificatePaid = (paidRes.rowCount ?? 0) > 0;
    }

    let completedLessonIds: number[] = [];
    if (enrollment?.enrollment_id) {
      const compRes = await this.databaseService.query<{ lesson_id: number }>(
        `SELECT lesson_id FROM public.lesson_completions WHERE enrollment_id = $1`,
        [Number(enrollment.enrollment_id)],
      );
      completedLessonIds = compRes.rows.map((r) => Number(r.lesson_id));
    }

    return {
      course,
      syllabus,
      enrollment,
      certificate_paid: certificatePaid,
      completed_lesson_ids: completedLessonIds,
    };
  }

  async setLessonCompletion(
    courseId: number,
    lessonId: number,
    studentId: number,
    completed: boolean,
  ) {
    const enrollments = (await this.getMyEnrollments(studentId)) as
      | Array<Record<string, unknown>>
      | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId) ?? null
      : null;

    if (!enrollment?.enrollment_id) {
      throw new ForbiddenException(
        'Debes estar matriculado en este curso para registrar tu progreso.',
      );
    }

    const lessonCheck = await this.databaseService.query(
      `SELECT l.lesson_id
       FROM public.course_lessons l
       JOIN public.course_modules m ON m.module_id = l.module_id
       JOIN public.course_versions v ON v.version_id = m.version_id
       WHERE l.lesson_id = $1 AND v.course_id = $2
       LIMIT 1`,
      [lessonId, courseId],
    );
    if ((lessonCheck.rowCount ?? 0) === 0) {
      throw new NotFoundException('La lección no pertenece a este curso.');
    }

    const enrollmentId = Number(enrollment.enrollment_id);
    if (completed) {
      await this.databaseService.query(
        `INSERT INTO public.lesson_completions (enrollment_id, lesson_id)
         VALUES ($1, $2)
         ON CONFLICT (enrollment_id, lesson_id) DO NOTHING`,
        [enrollmentId, lessonId],
      );
    } else {
      await this.databaseService.query(
        `DELETE FROM public.lesson_completions
         WHERE enrollment_id = $1 AND lesson_id = $2`,
        [enrollmentId, lessonId],
      );
    }

    const compRes = await this.databaseService.query<{ lesson_id: number }>(
      `SELECT lesson_id FROM public.lesson_completions WHERE enrollment_id = $1`,
      [enrollmentId],
    );
    return {
      completed_lesson_ids: compRes.rows.map((r) => Number(r.lesson_id)),
    };
  }

  async getAssessmentQuestions(courseId: number, assessmentId: number) {
    const check = await this.databaseService.query(
      `SELECT ac.assessment_id, ac.title, ac.max_score, ac.min_passing_score, ac.max_attempts
       FROM public.assessment_configs ac
       JOIN public.course_versions v ON v.version_id = ac.version_id
       WHERE ac.assessment_id = $1 AND v.course_id = $2
       LIMIT 1`,
      [assessmentId, courseId],
    );
    if ((check.rowCount ?? 0) === 0) {
      throw new NotFoundException('Evaluación no encontrada en este curso.');
    }

    const qRes = await this.databaseService.query(
      `SELECT question_id, assessment_id, prompt, options, correct_option_id, points, sort_order
       FROM public.assessment_questions
       WHERE assessment_id = $1
       ORDER BY sort_order ASC, question_id ASC`,
      [assessmentId],
    );

    return {
      assessment: check.rows[0],
      questions: qRes.rows.map((q) => ({
        ...q,
        points: Number(q.points ?? 1),
      })),
    };
  }

  async saveAssessmentQuestions(
    courseId: number,
    assessmentId: number,
    questions: Array<{
      prompt: string;
      options: Array<{ id: string; text: string }>;
      correct_option_id: string;
      points?: number;
      sort_order?: number;
    }>,
  ) {
    if (!Array.isArray(questions)) {
      throw new BadRequestException('El listado de preguntas no es válido.');
    }

    for (const q of questions) {
      if (!q.prompt?.trim()) {
        throw new BadRequestException('Todas las preguntas deben tener enunciado.');
      }
      if (!Array.isArray(q.options) || q.options.length < 2) {
        throw new BadRequestException(
          'Cada pregunta debe tener al menos 2 opciones.',
        );
      }
      if (q.options.some((o) => !o.id?.trim() || !o.text?.trim())) {
        throw new BadRequestException('Todas las opciones deben tener texto.');
      }
      if (!q.options.some((o) => o.id === q.correct_option_id)) {
        throw new BadRequestException(
          'La opción correcta debe coincidir con una de las opciones.',
        );
      }
      if (q.points != null && (!Number.isFinite(Number(q.points)) || Number(q.points) <= 0)) {
        throw new BadRequestException('El puntaje de cada pregunta debe ser mayor a 0.');
      }
    }

    return this.databaseService.transaction(async (client) => {
      const check = await client.query(
        `SELECT ac.assessment_id
         FROM public.assessment_configs ac
         JOIN public.course_versions v ON v.version_id = ac.version_id
         WHERE ac.assessment_id = $1 AND v.course_id = $2
         LIMIT 1`,
        [assessmentId, courseId],
      );
      if ((check.rowCount ?? 0) === 0) {
        throw new NotFoundException('Evaluación no encontrada en este curso.');
      }

      await client.query(
        `DELETE FROM public.assessment_questions WHERE assessment_id = $1`,
        [assessmentId],
      );

      const inserted: unknown[] = [];
      for (let i = 0; i < questions.length; i++) {
        const q = questions[i];
        const res = await client.query(
          `INSERT INTO public.assessment_questions (
             assessment_id, prompt, options, correct_option_id, points, sort_order
           ) VALUES ($1, $2, $3::jsonb, $4, $5, $6)
           RETURNING question_id, assessment_id, prompt, options, correct_option_id, points, sort_order`,
          [
            assessmentId,
            q.prompt.trim(),
            JSON.stringify(
              q.options.map((o) => ({ id: o.id.trim(), text: o.text.trim() })),
            ),
            q.correct_option_id.trim(),
            Number(q.points ?? 1),
            q.sort_order ?? i + 1,
          ],
        );
        inserted.push({
          ...res.rows[0],
          points: Number(res.rows[0].points),
        });
      }

      return inserted;
    });
  }

  async getStudentAssessments(courseId: number, studentId: number) {
    const enrollments = (await this.getMyEnrollments(studentId)) as
      | Array<Record<string, unknown>>
      | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId) ?? null
      : null;

    if (!enrollment?.enrollment_id) {
      throw new ForbiddenException(
        'Debes estar matriculado en este curso para ver las evaluaciones.',
      );
    }

    const enrollmentId = Number(enrollment.enrollment_id);
    const versionRes = await this.databaseService.query<{
      version_id: number | null;
    }>(
      `SELECT COALESCE(e.version_id, c.active_version_id) AS version_id
       FROM public.enrollments e
       JOIN public.courses c ON c.course_id = e.course_id
       WHERE e.enrollment_id = $1`,
      [enrollmentId],
    );
    const versionId = versionRes.rows[0]?.version_id;
    if (!versionId) return [];

    const assessmentsRes = await this.databaseService.query(
      `SELECT
         ac.assessment_id,
         ac.code,
         ac.title,
         ac.description,
         ac.assessment_type,
         ac.weight_percent,
         ac.max_score,
         ac.min_passing_score,
         ac.max_attempts,
         (SELECT COUNT(*)::int FROM public.assessment_questions aq WHERE aq.assessment_id = ac.assessment_id) AS question_count,
         (SELECT COUNT(*)::int FROM public.assessment_submissions s WHERE s.enrollment_id = $1 AND s.assessment_id = ac.assessment_id) AS attempts_used,
         sub.score AS official_score,
         sub.passed AS official_passed,
         sub.feedback AS official_feedback,
         sub.graded_at AS official_graded_at
       FROM public.assessment_configs ac
       LEFT JOIN public.assessment_submissions sub
         ON sub.enrollment_id = $1
        AND sub.assessment_id = ac.assessment_id
        AND sub.is_official_grade = true
       WHERE ac.version_id = $2
       ORDER BY ac.sort_order ASC, ac.assessment_id ASC`,
      [enrollmentId, versionId],
    );

    const assessmentIds = assessmentsRes.rows.map((a) => Number(a.assessment_id));
    let questionsByAssessment = new Map<number, unknown[]>();
    if (assessmentIds.length > 0) {
      const qRes = await this.databaseService.query(
        `SELECT question_id, assessment_id, prompt, options, points, sort_order
         FROM public.assessment_questions
         WHERE assessment_id = ANY($1::bigint[])
         ORDER BY sort_order ASC, question_id ASC`,
        [assessmentIds],
      );
      for (const row of qRes.rows) {
        const key = Number(row.assessment_id);
        const list = questionsByAssessment.get(key) ?? [];
        list.push({
          question_id: Number(row.question_id),
          prompt: row.prompt,
          options: row.options,
          points: Number(row.points ?? 1),
        });
        questionsByAssessment.set(key, list);
      }
    }

    return assessmentsRes.rows.map((a) => ({
      ...a,
      assessment_id: Number(a.assessment_id),
      weight_percent: Number(a.weight_percent ?? 0),
      max_score: Number(a.max_score ?? 20),
      min_passing_score:
        a.min_passing_score != null ? Number(a.min_passing_score) : null,
      official_score:
        a.official_score != null ? Number(a.official_score) : null,
      questions: questionsByAssessment.get(Number(a.assessment_id)) ?? [],
    }));
  }

  async submitStudentAssessment(
    courseId: number,
    assessmentId: number,
    studentId: number,
    answers: Record<string, string>,
  ) {
    const enrollments = (await this.getMyEnrollments(studentId)) as
      | Array<Record<string, unknown>>
      | undefined;
    const enrollment = Array.isArray(enrollments)
      ? enrollments.find((item) => Number(item.course_id) === courseId) ?? null
      : null;

    if (!enrollment?.enrollment_id) {
      throw new ForbiddenException(
        'Debes estar matriculado en este curso para rendir la evaluación.',
      );
    }

    const enrollmentId = Number(enrollment.enrollment_id);

    const result = await this.databaseService.transaction(async (client) => {
      const assessRes = await client.query<{
        assessment_id: number;
        max_score: string;
        min_passing_score: string | null;
        max_attempts: number;
      }>(
        `SELECT ac.assessment_id, ac.max_score, ac.min_passing_score, ac.max_attempts
         FROM public.assessment_configs ac
         JOIN public.course_versions v ON v.version_id = ac.version_id
         WHERE ac.assessment_id = $1 AND v.course_id = $2
         LIMIT 1`,
        [assessmentId, courseId],
      );
      const assessment = assessRes.rows[0];
      if (!assessment) {
        throw new NotFoundException('Evaluación no encontrada.');
      }

      const qRes = await client.query<{
        question_id: number;
        correct_option_id: string;
        points: string;
      }>(
        `SELECT question_id, correct_option_id, points
         FROM public.assessment_questions
         WHERE assessment_id = $1`,
        [assessmentId],
      );
      if (qRes.rows.length === 0) {
        throw new BadRequestException(
          'Esta evaluación no tiene preguntas configuradas para autocalificación.',
        );
      }

      const attemptsRes = await client.query<{ max_attempt: number }>(
        `SELECT COALESCE(MAX(attempt_number), 0)::int AS max_attempt
         FROM public.assessment_submissions
         WHERE enrollment_id = $1 AND assessment_id = $2`,
        [enrollmentId, assessmentId],
      );
      const nextAttempt = (attemptsRes.rows[0]?.max_attempt ?? 0) + 1;
      if (nextAttempt > Number(assessment.max_attempts ?? 1)) {
        throw new BadRequestException(
          'Ya alcanzaste el número máximo de intentos permitidos.',
        );
      }

      let totalPoints = 0;
      let earnedPoints = 0;
      let correctCount = 0;
      for (const q of qRes.rows) {
        const pts = Number(q.points ?? 1);
        totalPoints += pts;
        const selected = answers?.[String(q.question_id)];
        if (selected && selected === q.correct_option_id) {
          earnedPoints += pts;
          correctCount += 1;
        }
      }

      const maxScore = Number(assessment.max_score ?? 20);
      const score =
        totalPoints > 0
          ? Math.round((earnedPoints / totalPoints) * maxScore * 100) / 100
          : 0;
      const minPass =
        assessment.min_passing_score != null
          ? Number(assessment.min_passing_score)
          : maxScore * 0.6;
      const passed = score >= minPass;

      await client.query(
        `UPDATE public.assessment_submissions
         SET is_official_grade = false
         WHERE enrollment_id = $1 AND assessment_id = $2 AND is_official_grade = true`,
        [enrollmentId, assessmentId],
      );

      const feedback = `Autocalificado: ${correctCount} de ${qRes.rows.length} respuesta(s) correcta(s).`;

      await client.query(
        `INSERT INTO public.assessment_submissions (
           enrollment_id, assessment_id, attempt_number, is_official_grade,
           score, passed, submission_payload, feedback, graded_at
         ) VALUES ($1, $2, $3, true, $4, $5, $6::jsonb, $7, now())`,
        [
          enrollmentId,
          assessmentId,
          nextAttempt,
          score,
          passed,
          JSON.stringify({ answers: answers ?? {} }),
          feedback,
        ],
      );

      return {
        assessment_id: assessmentId,
        attempt_number: nextAttempt,
        score,
        max_score: maxScore,
        passed,
        correct_count: correctCount,
        total_questions: qRes.rows.length,
        feedback,
      };
    });

    await this.recalculateEnrollmentProgress(enrollmentId, {}).catch(
      () => undefined,
    );

    return result;
  }

  enrollStudent(dto: CreateCourseEnrollmentDto) {
    return this.executeService.execute(
      'enrollments',
      'i',
      dto as unknown as Record<string, unknown>,
    );
  }

  getSessionAttendance(cohortSessionId: number) {
    return this.executeService.execute('attendance', 's_by_session', {
      cohort_session_id: cohortSessionId,
    });
  }

  recordSessionAttendance(
    cohortSessionId: number,
    dto: RecordSessionAttendanceDto,
  ) {
    return this.executeService.execute('attendance', 'record_session', {
      cohort_session_id: cohortSessionId,
      records: dto.records,
    });
  }

  recordSessionMakeup(cohortSessionId: number, dto: RecordSessionMakeupDto) {
    return this.executeService.execute('attendance', 'record_makeup', {
      cohort_session_id: cohortSessionId,
      enrollment_id: dto.enrollment_id,
      makeup_notes: dto.makeup_notes,
    });
  }

  getEnrollmentAssessments(enrollmentId: number) {
    return this.executeService.execute('assessments', 's_by_enrollment', {
      enrollment_id: enrollmentId,
    });
  }

  gradeEnrollmentAssessment(
    enrollmentId: number,
    dto: GradeEnrollmentAssessmentDto,
  ) {
    return this.executeService.execute('assessments', 'grade_submission', {
      enrollment_id: enrollmentId,
      ...dto,
    } as unknown as Record<string, unknown>);
  }

  recalculateEnrollmentProgress(
    enrollmentId: number,
    dto: RecalculateEnrollmentDto,
  ) {
    return this.executeService.execute(
      'academic_progress',
      'recalculate_enrollment',
      {
        enrollment_id: enrollmentId,
        ...dto,
      } as unknown as Record<string, unknown>,
    );
  }

  private validateRelations(
    teacherIds: number[],
    resources: CreateCourseDto['resources'],
    configs: CreateCourseDto['certificate_configs'],
  ) {
    if (
      !Array.isArray(teacherIds) ||
      teacherIds.some((id) => !Number.isSafeInteger(id) || id <= 0) ||
      new Set(teacherIds).size !== teacherIds.length
    ) {
      throw new BadRequestException('La lista de docentes no es válida');
    }
    const resourceTypes = new Set(['video', 'pdf', 'link', 'quiz', 'other']);
    if (
      !Array.isArray(resources) ||
      resources.some(
        (resource) =>
          !resourceTypes.has(resource.resource_type) ||
          !resource.title?.trim() ||
          resource.title.length > 200 ||
          (resource.sort_order !== undefined &&
            (!Number.isInteger(resource.sort_order) ||
              resource.sort_order < 0)),
      )
    ) {
      throw new BadRequestException('Uno o más recursos del curso no son válidos');
    }
    const certificateTypes = new Set(['participation', 'approval']);
    if (
      !Array.isArray(configs) ||
      configs.some(
        (config) =>
          !certificateTypes.has(config.certificate_type) ||
          !Number.isSafeInteger(config.template_id) ||
          config.template_id <= 0 ||
          (config.price != null &&
            (!Number.isFinite(config.price) || config.price < 0)),
      ) ||
      new Set(configs.map((config) => config.certificate_type)).size !==
        configs.length
    ) {
      throw new BadRequestException(
        'La configuración de certificados no es válida',
      );
    }
  }

  private normalizeTeacherIds(value: unknown): number[] {
    if (!Array.isArray(value)) {
      throw new BadRequestException('La lista de docentes no es válida');
    }
    return value.map((id: unknown) =>
      typeof id === 'string' && /^\d+$/.test(id.trim()) ? Number(id) : id,
    ) as number[];
  }
}
