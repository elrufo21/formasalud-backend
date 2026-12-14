import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  ParseIntPipe,
  Patch,
  Post,
  Query,
} from '@nestjs/common';
import { CourseService } from './course.service';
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
import { CurrentUser, Public, Roles } from 'src/auth/auth.decorators';

@Controller('course')
@Roles('admin')
export class CourseController {
  constructor(private readonly courseService: CourseService) {}

  @Post()
  create(@Body() createCourseDto: CreateCourseDto) {
    return this.courseService.create(createCourseDto);
  }

  @Get('form-options')
  getFormOptions() {
    return this.courseService.getFormOptions();
  }

  @Get('my-enrollments')
  @Roles('student', 'admin')
  getMyEnrollments(@CurrentUser() user: { user_id: number }) {
    return this.courseService.getMyEnrollments(user.user_id);
  }

  @Post(':courseId/enroll-free')
  @Roles('student', 'admin')
  enrollFree(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.courseService.enrollFreeStudent(courseId, user.user_id);
  }

  @Get(':courseId/student-material')
  @Roles('student', 'admin')
  getStudentMaterial(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    return this.courseService.getStudentCourseMaterial(
      courseId,
      user.user_id,
      user.roles.includes('admin'),
    );
  }

  @Post(':courseId/lessons/:lessonId/complete')
  @Roles('student', 'admin')
  completeLesson(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('lessonId', ParseIntPipe) lessonId: number,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.courseService.setLessonCompletion(
      courseId,
      lessonId,
      user.user_id,
      true,
    );
  }

  @Delete(':courseId/lessons/:lessonId/complete')
  @Roles('student', 'admin')
  uncompleteLesson(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('lessonId', ParseIntPipe) lessonId: number,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.courseService.setLessonCompletion(
      courseId,
      lessonId,
      user.user_id,
      false,
    );
  }

  @Get(':courseId/edit')
  @Roles('admin', 'teacher')
  async getForEdit(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.findForEdit(courseId);
  }

  @Public()
  @Get(':courseId/syllabus')
  getSyllabus(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Query('versionId') versionId?: string,
  ) {
    return this.courseService.getSyllabus(
      courseId,
      versionId ? Number(versionId) : undefined,
    );
  }

  @Post(':courseId/modules')
  @Roles('admin', 'teacher')
  async saveModule(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseModuleDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.saveModule({ ...dto, course_id: courseId });
  }

  @Delete(':courseId/modules/:moduleId')
  @Roles('admin', 'teacher')
  async deleteModule(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('moduleId', ParseIntPipe) moduleId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.deleteModule(moduleId);
  }

  @Post(':courseId/lessons')
  @Roles('admin', 'teacher')
  async saveLesson(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseLessonDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.saveLesson({ ...dto, course_id: courseId });
  }

  @Delete(':courseId/lessons/:lessonId')
  @Roles('admin', 'teacher')
  async deleteLesson(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('lessonId', ParseIntPipe) lessonId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.deleteLesson(lessonId);
  }

  @Post(':courseId/assessments')
  @Roles('admin', 'teacher')
  async saveAssessment(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseAssessmentDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.saveAssessment({ ...dto, course_id: courseId });
  }

  @Get(':courseId/assessments/:assessmentId/questions')
  @Roles('admin', 'teacher')
  async getAssessmentQuestions(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('assessmentId', ParseIntPipe) assessmentId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getAssessmentQuestions(courseId, assessmentId);
  }

  @Post(':courseId/assessments/:assessmentId/questions')
  @Roles('admin', 'teacher')
  async saveAssessmentQuestions(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('assessmentId', ParseIntPipe) assessmentId: number,
    @Body() body: {
      questions: Array<{
        prompt: string;
        options: Array<{ id: string; text: string }>;
        correct_option_id: string;
        points?: number;
        sort_order?: number;
      }>;
    },
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.saveAssessmentQuestions(
      courseId,
      assessmentId,
      body?.questions ?? [],
    );
  }

  @Get(':courseId/student-assessments')
  @Roles('student', 'admin')
  getStudentAssessments(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number },
  ) {
    return this.courseService.getStudentAssessments(courseId, user.user_id);
  }

  @Post(':courseId/assessments/:assessmentId/submit')
  @Roles('student', 'admin')
  submitStudentAssessment(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('assessmentId', ParseIntPipe) assessmentId: number,
    @Body() body: { answers?: Record<string, string> },
    @CurrentUser() user: { user_id: number },
  ) {
    return this.courseService.submitStudentAssessment(
      courseId,
      assessmentId,
      user.user_id,
      body?.answers ?? {},
    );
  }

  @Delete(':courseId/assessments/:assessmentId')
  @Roles('admin', 'teacher')
  async deleteAssessment(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('assessmentId', ParseIntPipe) assessmentId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.deleteAssessment(assessmentId);
  }

  @Get(':courseId/cohorts')
  @Roles('admin', 'teacher')
  async getCohorts(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getCohorts(courseId);
  }

  @Get(':courseId/cohorts/:cohortId')
  @Roles('admin', 'teacher')
  async getCohortDetail(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('cohortId', ParseIntPipe) cohortId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getCohortDetail(cohortId);
  }

  @Post(':courseId/cohorts')
  @Roles('admin', 'teacher')
  async saveCohort(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseCohortDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.saveCohort({ ...dto, course_id: courseId });
  }

  @Patch(':courseId/cohorts/sessions/:cohortSessionId')
  @Roles('admin', 'teacher')
  async updateCohortSession(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: UpdateCohortSessionDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.updateCohortSession(cohortSessionId, dto);
  }

  @Get(':courseId/enrollments')
  @Roles('admin', 'teacher')
  async getCourseEnrollments(
    @Param('courseId', ParseIntPipe) courseId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
    @Query('cohortId') cohortId?: string,
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getCourseEnrollments(
      courseId,
      cohortId ? Number(cohortId) : undefined,
    );
  }

  @Post(':courseId/enrollments')
  enrollStudent(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: CreateCourseEnrollmentDto,
  ) {
    return this.courseService.enrollStudent({ ...dto, course_id: courseId });
  }

  @Get(':courseId/cohorts/sessions/:cohortSessionId/attendance')
  @Roles('admin', 'teacher')
  async getSessionAttendance(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getSessionAttendance(cohortSessionId);
  }

  @Post(':courseId/cohorts/sessions/:cohortSessionId/attendance')
  @Roles('admin', 'teacher')
  async recordSessionAttendance(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: RecordSessionAttendanceDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.recordSessionAttendance(cohortSessionId, dto);
  }

  @Post(':courseId/cohorts/sessions/:cohortSessionId/makeup')
  @Roles('admin', 'teacher')
  async recordSessionMakeup(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: RecordSessionMakeupDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.recordSessionMakeup(cohortSessionId, dto);
  }

  @Get(':courseId/enrollments/:enrollmentId/assessments')
  @Roles('admin', 'teacher')
  async getEnrollmentAssessments(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.getEnrollmentAssessments(enrollmentId);
  }

  @Post(':courseId/enrollments/:enrollmentId/assessments')
  @Roles('admin', 'teacher')
  async gradeEnrollmentAssessment(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
    @Body() dto: GradeEnrollmentAssessmentDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.gradeEnrollmentAssessment(enrollmentId, dto);
  }

  @Post(':courseId/enrollments/:enrollmentId/recalculate')
  @Roles('admin', 'teacher')
  async recalculateEnrollmentProgress(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
    @Body() dto: RecalculateEnrollmentDto,
    @CurrentUser() user: { user_id: number; roles: string[] },
  ) {
    await this.courseService.assertCourseTeacherOrAdmin(courseId, user);
    return this.courseService.recalculateEnrollmentProgress(enrollmentId, dto);
  }

  @Patch(':courseId')
  update(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() updateCourseDto: CreateCourseDto,
  ) {
    return this.courseService.update(courseId, updateCourseDto);
  }

  @Get()
  @Roles('admin', 'teacher')
  findAll(@CurrentUser() user: { user_id: number; roles: string[] }) {
    if (user.roles?.includes('admin')) {
      return this.courseService.findAll();
    }
    return this.courseService.findAssignedToTeacher(user.user_id);
  }

  @Get('combo')
  getCombo() {
    return this.courseService.getCombo();
  }

  @Get(':idOrSlug')
  findOne(@Param('idOrSlug') idOrSlug: string) {
    return this.courseService.findOne(idOrSlug);
  }
}
