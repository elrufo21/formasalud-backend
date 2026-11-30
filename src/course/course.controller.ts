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

  @Get(':courseId/edit')
  getForEdit(@Param('courseId', ParseIntPipe) courseId: number) {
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
  saveModule(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseModuleDto,
  ) {
    return this.courseService.saveModule({ ...dto, course_id: courseId });
  }

  @Delete(':courseId/modules/:moduleId')
  deleteModule(@Param('moduleId', ParseIntPipe) moduleId: number) {
    return this.courseService.deleteModule(moduleId);
  }

  @Post(':courseId/lessons')
  saveLesson(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseLessonDto,
  ) {
    return this.courseService.saveLesson({ ...dto, course_id: courseId });
  }

  @Delete(':courseId/lessons/:lessonId')
  deleteLesson(@Param('lessonId', ParseIntPipe) lessonId: number) {
    return this.courseService.deleteLesson(lessonId);
  }

  @Post(':courseId/assessments')
  saveAssessment(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseAssessmentDto,
  ) {
    return this.courseService.saveAssessment({ ...dto, course_id: courseId });
  }

  @Delete(':courseId/assessments/:assessmentId')
  deleteAssessment(@Param('assessmentId', ParseIntPipe) assessmentId: number) {
    return this.courseService.deleteAssessment(assessmentId);
  }

  @Get(':courseId/cohorts')
  getCohorts(@Param('courseId', ParseIntPipe) courseId: number) {
    return this.courseService.getCohorts(courseId);
  }

  @Get(':courseId/cohorts/:cohortId')
  getCohortDetail(@Param('cohortId', ParseIntPipe) cohortId: number) {
    return this.courseService.getCohortDetail(cohortId);
  }

  @Post(':courseId/cohorts')
  saveCohort(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Body() dto: SaveCourseCohortDto,
  ) {
    return this.courseService.saveCohort({ ...dto, course_id: courseId });
  }

  @Patch(':courseId/cohorts/sessions/:cohortSessionId')
  updateCohortSession(
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: UpdateCohortSessionDto,
  ) {
    return this.courseService.updateCohortSession(cohortSessionId, dto);
  }

  @Get(':courseId/enrollments')
  getCourseEnrollments(
    @Param('courseId', ParseIntPipe) courseId: number,
    @Query('cohortId') cohortId?: string,
  ) {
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
  getSessionAttendance(
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
  ) {
    return this.courseService.getSessionAttendance(cohortSessionId);
  }

  @Post(':courseId/cohorts/sessions/:cohortSessionId/attendance')
  recordSessionAttendance(
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: RecordSessionAttendanceDto,
  ) {
    return this.courseService.recordSessionAttendance(cohortSessionId, dto);
  }

  @Post(':courseId/cohorts/sessions/:cohortSessionId/makeup')
  recordSessionMakeup(
    @Param('cohortSessionId', ParseIntPipe) cohortSessionId: number,
    @Body() dto: RecordSessionMakeupDto,
  ) {
    return this.courseService.recordSessionMakeup(cohortSessionId, dto);
  }

  @Get(':courseId/enrollments/:enrollmentId/assessments')
  getEnrollmentAssessments(
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
  ) {
    return this.courseService.getEnrollmentAssessments(enrollmentId);
  }

  @Post(':courseId/enrollments/:enrollmentId/assessments')
  gradeEnrollmentAssessment(
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
    @Body() dto: GradeEnrollmentAssessmentDto,
  ) {
    return this.courseService.gradeEnrollmentAssessment(enrollmentId, dto);
  }

  @Post(':courseId/enrollments/:enrollmentId/recalculate')
  recalculateEnrollmentProgress(
    @Param('enrollmentId', ParseIntPipe) enrollmentId: number,
    @Body() dto: RecalculateEnrollmentDto,
  ) {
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
  findAll() {
    return this.courseService.findAll();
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
