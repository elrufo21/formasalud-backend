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

    return {
      course,
      syllabus,
      enrollment,
      certificate_paid: certificatePaid,
    };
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
