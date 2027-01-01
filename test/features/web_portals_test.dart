import 'dart:async';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:smartumc/core/academics/academic_models.dart';
import 'package:smartumc/core/academics/academic_repository.dart';
import 'package:smartumc/core/authentication/auth_repository.dart';
import 'package:smartumc/core/authentication/auth_service.dart';
import 'package:smartumc/core/authentication/auth_state.dart';
import 'package:smartumc/core/authentication/auth_user.dart';
import 'package:smartumc/core/constants/user_role.dart';
import 'package:smartumc/core/design_system/app_theme.dart';
import 'package:smartumc/features/admin/admin_models.dart';
import 'package:smartumc/features/admin/admin_repository.dart';
import 'package:smartumc/features/admin/super_admin_web_application.dart';
import 'package:smartumc/features/authentication/web_portal_login_screen.dart';
import 'package:smartumc/features/lecturer/lecturer_attendance_models.dart';
import 'package:smartumc/features/lecturer/lecturer_attendance_repository.dart';
import 'package:smartumc/features/lecturer/lecturer_grading_view.dart';
import 'package:smartumc/features/lecturer/lecturer_web_application.dart';

class _StubAuthRepo implements AuthRepository {
  _StubAuthRepo({this.expectedCaptchaCode});

  final String? expectedCaptchaCode;
  String? lastStaffEmail;
  String? lastChallengeToken;
  String? lastCaptchaAnswer;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  Future<AuthUser?> getCurrentUser() async => null;

  @override
  Future<AuthUser> signInWithMatricNumber({
    required String matricNumber,
    required String password,
  }) async => throw UnimplementedError();

  @override
  Future<AuthUser> signInWithStaffCredentials({
    required String email,
    required String password,
    String? challengeToken,
    String? captchaAnswer,
  }) async {
    if (expectedCaptchaCode != null) {
      if (challengeToken == null ||
          challengeToken.isEmpty ||
          captchaAnswer?.trim().toUpperCase() !=
              expectedCaptchaCode!.toUpperCase()) {
        throw Exception('Incorrect security verification code.');
      }
    }
    lastStaffEmail = email;
    lastChallengeToken = challengeToken;
    lastCaptchaAnswer = captchaAnswer;
    return const AuthUser(uid: 'lec-1', role: UserRole.lecturer);
  }

  @override
  Future<void> signOut() async {}
}

class _StubAdminRepo implements AdminRepository {
  @override
  Future<AdminDashboardOverview> getDashboardOverview() async =>
      const AdminDashboardOverview(
        totalStudents: 2,
        activeStudents: 2,
        totalLecturers: 1,
        activeLecturers: 1,
        activeCourses: 5,
        totalOfferings: 12,
        openSupportTickets: 1,
        currentSemester: AdminSemesterSummary(
          semesterId: 'DIT-2026-2027-S1',
          displayName: 'DIT Representative Semester 1 (2026/2027)',
          academicSession: '2026/2027',
        ),
        recentStudents: [
          AdminUserRecord(
            uid: 'stu-1',
            role: 'student',
            status: 'active',
            displayName: 'Aina Sofea',
            email: 'dit2026001@students.smartumc.invalid',
            matricNumber: 'dit2026001',
          ),
        ],
      );

  @override
  Future<AdminUserListResult> listUsers({
    required String role,
    String? search,
    String? status,
  }) async => AdminUserListResult(
    users: role == 'student'
        ? const [
            AdminUserRecord(
              uid: 'stu-1',
              role: 'student',
              status: 'active',
              displayName: 'Aina Sofea',
              email: 'dit2026001@students.smartumc.invalid',
              matricNumber: 'dit2026001',
            ),
          ]
        : const [],
    total: role == 'student' ? 1 : 0,
    active: role == 'student' ? 1 : 0,
    inactive: 0,
  );

  @override
  Future<AdminPortalCatalog> loadPortalCatalog() async =>
      const AdminPortalCatalog(
        semesters: [
          {'id': 'DIT-2026-2027-S1', 'displayName': 'Semester 1 (2026/2027)'},
        ],
        courses: [
          {
            'id': 'ITC1013',
            'courseCode': 'ITC1013',
            'courseName': 'Programming Fundamentals',
            'creditHours': 3,
          },
        ],
        offerings: [
          {
            'id': 'off-itc1013-g01',
            'courseId': 'ITC1013',
            'semesterId': 'DIT-2026-2027-S1',
            'groupId': 'G01',
            'lecturerUid': 'lec-1',
            'lecturerName': 'Dr. Amir Hassan',
          },
        ],
        enrollments: [
          {
            'id': 'off-itc1013-g01_stu-1',
            'studentUid': 'stu-1',
            'courseOfferingId': 'off-itc1013-g01',
            'semesterId': 'DIT-2026-2027-S1',
            'groupId': 'G01',
            'status': 'enrolled',
          },
        ],
        bulletins: [],
        calendarEvents: [],
        academicResults: [],
        supportTickets: [
          {
            'id': 'tck-1',
            'ticketCode': 'TCK-A1B2',
            'subject': 'QR scanner fails in Block B',
            'category': 'QR Attendance',
            'description': 'Camera screen stays blank during morning lecture.',
            'priority': 'high',
            'status': 'open',
            'requesterUid': 'lec-1',
            'requesterName': 'Dr. Amir Hassan',
            'requesterRole': 'lecturer',
            'createdAt': '2026-12-26T15:00:00.000Z',
          },
        ],
        dailyQuotes: [
          {
            'id': 'quote_01',
            'quoteText':
                'We suffer more often in imagination than in reality.',
            'author': 'Seneca',
            'category': 'Stoicism',
            'status': 'active',
          },
        ],
      );

  @override
  Future<AdminStudentProfileDetail> getStudentProfile(String studentUid) async =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>> createSyntheticStudent(Map<String, dynamic> payload) async =>
      {'uid': 'stu-new', ...payload};

  @override
  Future<AdminUserRecord> updateStudentProfile(Map<String, dynamic> payload) async =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>> createSyntheticLecturer(Map<String, dynamic> payload) async =>
      {'uid': 'lec-new'};

  @override
  Future<AdminUserRecord> updateLecturerProfile(Map<String, dynamic> payload) async =>
      AdminUserRecord(
        uid: (payload['lecturerUid'] as String?) ?? 'lec-1',
        role: 'lecturer',
        status: (payload['employmentStatus'] as String?) == 'inactive'
            ? 'inactive'
            : 'active',
        email: (payload['contactEmail'] as String?) ?? 'l001@staff.usas',
        displayName: (payload['displayName'] as String?) ?? 'Dr. Amir Hassan',
        staffId: 'L001',
        department: payload['department'] as String?,
      );

  @override
  Future<Map<String, dynamic>> createSyntheticAdmin(Map<String, dynamic> payload) async =>
      {'uid': 'adm-new'};

  @override
  Future<void> resetAdminPassword({required String targetUid, required String newPassword}) async {}

  @override
  Future<void> resetUserPassword({required String targetUid, required String newPassword}) async {}

  @override
  Future<void> deleteAdminAccount(String targetUid) async {}

  @override
  Future<void> deletePortalRecord({required String entityType, required String recordId}) async {}

  @override
  Future<List<Map<String, dynamic>>> listAuditLogs() async => const [
    {
      'id': 'log-1',
      'actorUid': 'sa-1',
      'actorName': 'Nadzz67',
      'actorRole': 'super_admin',
      'action': 'auth_sign_in',
      'category': 'authentication',
      'outcome': 'success',
      'targetType': 'session',
      'targetId': 'sa-1',
      'summary': 'Super Admin signed in to the Administration Portal',
      'createdAt': '2026-12-26T15:30:00.000Z',
    },
    {
      'id': 'log-2',
      'actorUid': 'unauthenticated',
      'actorName': 'bad_admin',
      'actorRole': 'admin',
      'action': 'auth_login_failed',
      'category': 'authentication',
      'outcome': 'failure',
      'targetType': 'session',
      'targetId': 'bad_admin',
      'summary':
          'Failed admin sign-in attempt for "bad_admin" (Invalid credentials)',
      'createdAt': '2026-12-26T15:25:00.000Z',
    },
  ];

  @override
  Future<void> recordAdminAuthEvent({
    required String eventType,
    String? identifier,
    String? reasonCode,
  }) async {}

  @override
  Future<void> updateUserStatus({required String targetUid, required String status}) async {}

  @override
  Future<Map<String, dynamic>> upsertCourse(Map<String, dynamic> payload) async => {};

  @override
  Future<Map<String, dynamic>> upsertCourseOffering(Map<String, dynamic> payload) async => {};

  @override
  Future<Map<String, dynamic>> assignStudentEnrollment(Map<String, dynamic> payload) async => {};

  @override
  Future<void> updateEnrollmentStatus({required String enrollmentId, required String status}) async {}

  @override
  Future<Map<String, dynamic>> upsertBulletin(Map<String, dynamic> payload) async => {};

  @override
  Future<Map<String, dynamic>> upsertCalendarEvent(Map<String, dynamic> payload) async => {};

  @override
  Future<Map<String, dynamic>> upsertAcademicResult(Map<String, dynamic> payload) async => {};

  final List<String> deletedTicketIds = [];

  @override
  Future<void> updateSupportTicket(Map<String, dynamic> payload) async {}

  @override
  Future<void> deleteSupportTickets(List<String> ticketIds) async {
    deletedTicketIds.addAll(ticketIds);
  }

  @override
  Future<Map<String, dynamic>> upsertDailyQuote(Map<String, dynamic> payload) async =>
      {'quoteId': 'quote-new', ...payload};

  final List<Map<String, dynamic>> gradeLockActions = [];
  final List<Map<String, dynamic>> publishActions = [];
  final List<Map<String, dynamic>> unlockRequests = [
    {
      'id': 'gur-1',
      'courseOfferingId': 'off-1',
      'courseCode': 'ITC1013',
      'groupId': 'G1',
      'lecturerName': 'Dr. Amir Hassan',
      'markType': 'carry',
      'reason': 'Medical appeal remarking approved by dean.',
      'status': 'pending',
    },
  ];

  @override
  Future<void> setGradeLockConfig({
    required String scope,
    required String targetId,
    required String markType,
    required bool? locked,
  }) async {
    gradeLockActions.add({
      'scope': scope,
      'targetId': targetId,
      'markType': markType,
      'locked': locked,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listGradeUnlockRequests() async =>
      List<Map<String, dynamic>>.from(unlockRequests);

  @override
  Future<void> resolveGradeUnlockRequest({
    required String requestId,
    required String decision,
    String? reviewNote,
  }) async {
    for (final req in unlockRequests) {
      if (req['id'] == requestId) {
        req['status'] = decision;
      }
    }
  }

  @override
  Future<Map<String, dynamic>> publishAcademicResults({
    required String scope,
    required String targetId,
    required String action,
  }) async {
    publishActions.add({'scope': scope, 'targetId': targetId, 'action': action});
    return {'updatedCount': 1, 'skippedIncompleteCount': 0};
  }
}

class _StubLecturerAcademicRepo implements AcademicRepository {
  @override
  Future<AcademicLoadState<List<CourseOffering>>> getLecturerOfferings({
    String? semesterId,
  }) async => const AcademicLoadState.data([
    CourseOffering(
      id: 'off-1',
      courseId: 'KOM4263',
      semesterId: 'DIT-2026-2027-S1',
      lecturerUid: 'lec-1',
      groupId: 'G01',
      status: 'representative_synthetic',
      schedule: [
        TimetableEntry(
          scheduleType: 'recurring_weekly',
          scheduleDay: 'Tuesday',
          startTime: '09:00',
          endTime: '11:00',
          courseName: 'Pengaturcaraan Web',
          courseCode: 'KOM4263',
          groupId: 'G01',
          venue: 'Makmal Komputer 2',
          lecturerUid: 'lec-1',
        ),
      ],
    ),
  ]);

  @override
  Future<AcademicLoadState<List<CourseOffering>>> getStudentOfferings({String? semesterId}) async =>
      const AcademicLoadState.empty([]);

  @override
  Future<AcademicLoadState<List<AcademicSemester>>> getStudentSemesters() async =>
      const AcademicLoadState.empty([]);

  @override
  Future<AcademicLoadState<List<TimetableEntry>>> getStudentTimetable({String? semesterId}) async =>
      const AcademicLoadState.empty([]);
}

class _StubLecturerAttendanceRepo implements LecturerAttendanceRepository {
  String sessionStatus = 'open';
  bool studentAttended = true;
  bool closeCalled = false;
  (String, String, bool)? lastOverride;

  @override
  Future<List<LecturerSessionSummary>> listSessions({String? courseOfferingId}) async =>
      [
        LecturerSessionSummary(
          sessionId: 'sess-1',
          courseOfferingId: 'off-1',
          semesterId: 'DIT-2026-2027-S1',
          attendanceMode: 'physical',
          qrMode: 'dynamic',
          status: sessionStatus,
          classDate: '2026-10-13',
          scheduleDay: 'Tuesday',
          startTime: '09:00',
          endTime: '11:00',
          venue: 'Makmal Komputer 2',
          groupId: 'G01',
        ),
      ];

  @override
  Future<LecturerSessionAttendanceDetail> getSessionAttendance(String sessionId) async =>
      LecturerSessionAttendanceDetail(
        sessionId: 'sess-1',
        status: sessionStatus,
        attendanceMode: 'physical',
        students: [
          LecturerRosterStudent(
            studentUid: 'stu-1',
            displayName: 'Aina Sofea',
            matricNumber: 'dit2026001',
            attendanceSubmissionStatus: studentAttended ? 'submitted' : 'not_submitted',
            displayIndicator: studentAttended ? 'green' : 'red',
            scanAt: studentAttended ? '2026-10-13T09:02:00Z' : null,
            locationEvidence: studentAttended
                ? const {
                    'status': 'captured',
                    'latitude': 4.7731,
                    'longitude': 100.9412,
                  }
                : null,
            lecturerJudgementStatus: studentAttended ? 'pending' : 'marked_absent',
          ),
        ],
      );

  @override
  Future<List<LecturerOfferingStudent>> getOfferingStudents(
    String courseOfferingId,
  ) async => const [
    LecturerOfferingStudent(
      studentUid: 'stu-1',
      displayName: 'Aina Sofea',
      matricNumber: 'dit2026001',
      contactEmail: 'aina@example.com',
      programme: 'Diploma in Information Technology',
    ),
  ];

  @override
  Future<void> setStudentAttendance({
    required String sessionId,
    required String studentUid,
    required bool attended,
    String? note,
  }) async {
    lastOverride = (sessionId, studentUid, attended);
    studentAttended = attended;
  }

  @override
  Future<String> createSession({
    required String courseOfferingId,
    required String attendanceMode,
    required String qrMode,
    required String classDate,
    required int scheduleIndex,
  }) async => 'sess-2';

  @override
  Future<void> openSession(String sessionId) async {
    sessionStatus = 'open';
  }

  @override
  Future<void> closeSession(String sessionId) async {
    closeCalled = true;
    sessionStatus = 'closed';
  }

  final List<LecturerCourseGrade> grades = [];
  LecturerGradeLockStatus lockStatus = const LecturerGradeLockStatus();
  final List<LecturerGradeUnlockRequest> unlockRequests = [];

  @override
  Future<LecturerCourseGradingBundle> getCourseGradingBundle(
    String courseOfferingId,
  ) async => LecturerCourseGradingBundle(
    results: List<LecturerCourseGrade>.from(grades),
    lockStatus: lockStatus,
    unlockRequests: List<LecturerGradeUnlockRequest>.from(unlockRequests),
  );

  @override
  Future<List<LecturerCourseGrade>> listCourseResults(
    String courseOfferingId,
  ) async => List<LecturerCourseGrade>.from(grades);

  @override
  Future<LecturerCourseGrade> upsertCourseResult({
    required String courseOfferingId,
    required String studentUid,
    required double totalMark,
    required String status,
  }) async {
    final computed = calculateUsasGrade(totalMark);
    final saved = LecturerCourseGrade(
      studentUid: studentUid,
      totalMark: computed.totalMark,
      grade: computed.grade,
      gradePoint: computed.gradePoint,
      status: 'draft',
      gradedByName: 'Dr. Amir Hassan',
    );
    grades.removeWhere((g) => g.studentUid == studentUid);
    grades.add(saved);
    return saved;
  }

  @override
  Future<LecturerCourseGrade> upsertMarkEntry({
    required String courseOfferingId,
    required String studentUid,
    required String markType,
    required double mark,
  }) async {
    final existing = grades.where((g) => g.studentUid == studentUid).firstOrNull;
    final nextCarry = markType == 'carry' ? mark : existing?.carryMark;
    final nextExam = markType == 'exam' ? mark : existing?.examMark;
    final complete = nextCarry != null && nextExam != null;
    final computed = complete ? calculateUsasGrade(nextCarry + nextExam) : null;
    final saved = LecturerCourseGrade(
      studentUid: studentUid,
      carryMark: nextCarry,
      examMark: nextExam,
      isComplete: complete,
      totalMark: computed?.totalMark,
      grade: computed?.grade ?? '',
      gradePoint: computed?.gradePoint ?? 0.0,
      status: 'draft',
      gradedByName: 'Dr. Amir Hassan',
    );
    grades.removeWhere((g) => g.studentUid == studentUid);
    grades.add(saved);
    return saved;
  }

  @override
  Future<LecturerGradeUnlockRequest> requestGradeUnlock({
    required String courseOfferingId,
    required String markType,
    required String reason,
  }) async {
    final req = LecturerGradeUnlockRequest(
      id: 'gur-${unlockRequests.length + 1}',
      courseOfferingId: courseOfferingId,
      markType: markType,
      reason: reason,
      status: 'pending',
    );
    unlockRequests.add(req);
    return req;
  }

  int qrFetchCount = 0;

  @override
  Future<LecturerQrTokenResult> getAttendanceQr(String sessionId) async {
    qrFetchCount++;
    return LecturerQrTokenResult(
      sessionId: sessionId,
      mode: 'dynamic',
      token: 'eyJ2IjoxLCJzaWQiOiJzZXNzLTEiLCJtb2RlIjoiZHluYW1pYyJ9.sig$qrFetchCount',
      validUntilMs: DateTime.now().millisecondsSinceEpoch + 45000,
    );
  }
}

void main() {
  testWidgets('WebPortalLoginScreen uses unified Staff ID login without role selector', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authRepo = _StubAuthRepo();
    final authService = AuthService(repository: authRepo);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: WebPortalLoginScreen(
          authService: authService,
          enableAmbientAnimation: false,
        ),
      ),
    );

    expect(find.text('Welcome to Academic Portal'), findsOneWidget);
    expect(find.text('ADMINISTRATION PORTAL'), findsNothing);
    expect(find.byKey(const ValueKey('portal-role-super-admin')), findsNothing);
    expect(find.byKey(const ValueKey('portal-role-lecturer')), findsNothing);
    expect(find.text('Staff ID'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('portal-identifier-field')), 'L001');
    await tester.enterText(find.byKey(const ValueKey('portal-password-field')), 'DemoPassword123!');
    await tester.tap(find.byKey(const ValueKey('portal-sign-in-button')));
    await tester.pumpAndSettle();

    expect(authRepo.lastStaffEmail, 'l001@staff.smartumc.invalid');
  });

  testWidgets('WebPortalLoginScreen enforces CAPTCHA and 5-attempt cooldown before calling staff auth', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authRepo = _StubAuthRepo(expectedCaptchaCode: 'K7M4P');
    final authService = AuthService(repository: authRepo);
    final stubCaptcha = _StubStaffCaptchaClient();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: WebPortalLoginScreen(
          authService: authService,
          captchaClient: stubCaptcha,
          enableAmbientAnimation: false,
          cooldownDuration: const Duration(seconds: 2),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('portal-captcha-image')), findsOneWidget);
    expect(stubCaptcha.createdCount, 1);

    await tester.enterText(find.byKey(const ValueKey('portal-identifier-field')), 'ADM001');
    await tester.enterText(find.byKey(const ValueKey('portal-password-field')), 'DemoPassword123!');

    // 5 consecutive failed attempts trigger the cooldown lock.
    for (var i = 0; i < 5; i++) {
      await tester.enterText(find.byKey(const ValueKey('portal-captcha-field')), 'WRONG');
      await tester.tap(find.byKey(const ValueKey('portal-sign-in-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(authRepo.lastStaffEmail, isNull);
    expect(find.textContaining('Too many failed attempts (5/5)'), findsOneWidget);
    expect(find.textContaining('Try again in'), findsOneWidget);

    // Wait out the 2-second test cooldown, then sign in with valid CAPTCHA.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('portal-captcha-field')), 'k7m4p');
    await tester.tap(find.byKey(const ValueKey('portal-sign-in-button')));
    await tester.pumpAndSettle();

    expect(authRepo.lastStaffEmail, 'adm001@staff.smartumc.invalid');
  });

  testWidgets('SuperAdminWebApplication renders live counts and Student Management', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authService = AuthService(repository: _StubAuthRepo());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: SuperAdminWebApplication(
          user: const AuthUser(uid: 'admin-1', role: UserRole.superAdmin, displayName: 'Administrator'),
          authService: authService,
          repository: _StubAdminRepo(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back, Administrator'), findsOneWidget);
    expect(find.text('Aina Sofea'), findsOneWidget);
    expect(find.text('Support & System Management'), findsNothing);
    expect(find.text('OVERVIEW'), findsOneWidget);
    expect(find.text('PEOPLE & ACADEMICS'), findsOneWidget);
    expect(find.text('CAMPUS & GOVERNANCE'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin-sign-out')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('portal-confirm-sign-out')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('admin-nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Student Management'), findsWidgets);
    expect(find.byKey(const ValueKey('admin-add-student-cta')), findsOneWidget);

    // Course Registration resolves studentUid and courseOfferingId to readable names
    await tester.tap(find.byKey(const ValueKey('admin-nav-4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-enrollments-course-filter')), findsOneWidget);
    expect(find.text('Aina Sofea'), findsOneWidget);
    expect(find.text('DIT2026001'), findsOneWidget);
    expect(
      find.text('ITC1013 · Programming Fundamentals (G01)'),
      findsOneWidget,
    );

    // Academic Results is read-only for Admin with a Course dropdown filter
    await tester.tap(find.byKey(const ValueKey('admin-nav-5')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-results-course-filter')), findsOneWidget);
    expect(find.text('+ Add Result'), findsNothing);

    // Support Tickets section (restored for Admin & Super Admin)
    await tester.tap(find.byKey(const ValueKey('admin-nav-9')));
    await tester.pumpAndSettle();
    expect(find.text('TCK-A1B2'), findsOneWidget);
    expect(find.text('QR scanner fails in Block B'), findsOneWidget);
    expect(find.text('Review & Reply'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ticket-select-tck-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-clear-selected-tickets')), findsOneWidget);

    // Daily Quotes section (index 10) + Unified Edit button & Danger Zone modal
    await tester.tap(find.byKey(const ValueKey('admin-nav-10')));
    await tester.pumpAndSettle();
    expect(find.text('Daily Quotes'), findsWidgets);
    expect(find.text('Seneca'), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-add-quote-cta')), findsOneWidget);
    await tester.tap(find.text('Edit').first);
    await tester.pumpAndSettle();
    expect(find.text('Edit Daily Quote'), findsOneWidget);
    expect(find.text('Danger Zone'), findsOneWidget);
    expect(find.text('Delete Quote'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Verify decluttered sidebar (no bottom workspace footer) & smooth icon-rail collapse/expand
    expect(find.text('Super Admin workspace'), findsNothing);
    expect(find.text('Full governance & audit access'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('admin-sidebar-toggle')));
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Nav icons remain clickable when minimized; expand back smoothly
    await tester.tap(find.byKey(const ValueKey('admin-sidebar-toggle')));
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Remastered Audit Logs section (Super Admin only, index 12)
    await tester.tap(find.byKey(const ValueKey('admin-nav-12')));
    await tester.pumpAndSettle();
    expect(find.text('Failed Logins'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Login Failed'), findsOneWidget);
  });

  testWidgets('LecturerWebApplication renders Figma sidebar, Overview, Attendance, QR Details, and Profile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final authService = AuthService(repository: _StubAuthRepo());
    final attendanceRepo = _StubLecturerAttendanceRepo();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: LecturerWebApplication(
          user: const AuthUser(
            uid: 'lec-1',
            role: UserRole.lecturer,
            displayName: 'Dr. Amir Hassan',
            email: 'lecturer.demo@staff.smartumc.invalid',
          ),
          authService: authService,
          academicRepository: _StubLecturerAcademicRepo(),
          attendanceRepository: attendanceRepo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Overview screen + smooth collapsible icon-rail sidebar toggle
    expect(find.text('Dashboard Overview'), findsWidgets);
    expect(find.text('My Courses & Classes'), findsOneWidget);
    expect(find.text('Recent Attendance Sessions'), findsOneWidget);
    expect(find.text('Dr. Amir Hassan'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('lecturer-sidebar-toggle')));
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('lecturer-sidebar-toggle')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Attendance screen
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-1')));
    await tester.pumpAndSettle();
    expect(find.text('Student Attendance List (1 students)'), findsOneWidget);
    expect(find.text('Aina Sofea'), findsOneWidget);
    expect(find.text('Location Verified'), findsWidgets);
    expect(find.text('Location Status'), findsNothing);
    expect(find.byKey(const ValueKey('roster-coords-link-stu-1')), findsOneWidget);
    expect(find.text('Create Session'), findsNothing);

    // Student Roster screen (full subject list + manual attendance toggle)
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-2')));
    await tester.pumpAndSettle();
    expect(find.text('Subject Student Roster (1)'), findsOneWidget);
    expect(find.text('New Session'), findsNothing);
    expect(find.text('Create Session'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('roster-absent-stu-1')));
    await tester.pumpAndSettle();
    expect(attendanceRepo.lastOverride, ('sess-1', 'stu-1', false));

    // My Courses screen keeps session creation button
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-3')));
    await tester.pumpAndSettle();
    expect(find.text('Start QR'), findsWidgets);

    // QR Session Details screen (live scannable QR + 60s countdown + single bottom Close Session button)
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-4')));
    await tester.pumpAndSettle();
    expect(find.text('QR Attendance Code'), findsOneWidget);
    expect(find.byType(QrImageView), findsWidgets);
    expect(find.byKey(const ValueKey('lecturer-live-qr-countdown')), findsOneWidget);
    expect(find.text('Sync QR Now'), findsNothing);
    expect(find.text('Close Session'), findsNothing);
    expect(find.text('Close Session Early'), findsNothing);
    expect(attendanceRepo.qrFetchCount, greaterThanOrEqualTo(1));
    final qrBox = tester.getSize(
      find.byKey(const ValueKey('qr-details-large-frame')),
    );
    expect(qrBox.width, greaterThanOrEqualTo(400));

    final closeBtn = find.byKey(const ValueKey('qr-bottom-close-session-btn'));
    await tester.ensureVisible(closeBtn);
    await tester.pumpAndSettle();
    await tester.tap(closeBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Close Session'));
    await tester.pumpAndSettle();
    expect(attendanceRepo.closeCalled, isTrue);
    expect(find.byKey(const ValueKey('qr-session-empty-state')), findsOneWidget);
    expect(find.byKey(const ValueKey('qr-details-large-frame')), findsNothing);
    expect(find.text('Start New QR Session'), findsNothing);

    // Class Schedule screen
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-5')));
    await tester.pumpAndSettle();
    expect(find.text('Tuesday'), findsOneWidget);

    // My Profile screen (cleaned up defaults, Staff ID instead of raw Account UID)
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-6')));
    await tester.pumpAndSettle();
    expect(find.text('Attendance Session Defaults'), findsOneWidget);
    expect(
      find.text('Pre-selected options when creating a new QR session'),
      findsNothing,
    );
    expect(find.text('Staff ID'), findsOneWidget);
    expect(find.text('Account UID'), findsNothing);
    expect(
      find.text('Email notifications for unverified scans'),
      findsNothing,
    );
    expect(find.text('Teaching Load & Subjects'), findsOneWidget);
    expect(find.textContaining('Assigned courses'), findsNothing);

    // Help & Technical Support screen
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-7')));
    await tester.pumpAndSettle();
    expect(find.text('Help & Technical Support'), findsOneWidget);
    expect(find.text('File a Support Ticket'), findsOneWidget);
    expect(find.text('My Submitted Tickets'), findsOneWidget);

    // Carry Marks (60%) screen -> enter 48/60 (Draft, Pending exam)
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-9')));
    await tester.pumpAndSettle();
    expect(find.text('Carry Marks (60%)'), findsOneWidget);
    final carryEditBtn = find.byKey(const ValueKey('lecturer-carry-edit-stu-1'));
    await tester.ensureVisible(carryEditBtn);
    await tester.pumpAndSettle();
    await tester.tap(carryEditBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('lecturer-carry-mark-input')),
      '48',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save Carry Mark'));
    await tester.pumpAndSettle();
    expect(attendanceRepo.grades.length, 1);
    expect(attendanceRepo.grades.first.carryMark, 48);
    expect(attendanceRepo.grades.first.isComplete, isFalse);

    // Exam Marks (40%) screen -> enter 30/40 -> auto-combines to 78% (A-, 3.87, Draft)
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-10')));
    await tester.pumpAndSettle();
    expect(find.text('Exam Marks (40%)'), findsOneWidget);
    final examEditBtn = find.byKey(const ValueKey('lecturer-exam-edit-stu-1'));
    await tester.ensureVisible(examEditBtn);
    await tester.pumpAndSettle();
    await tester.tap(examEditBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('lecturer-exam-mark-input')),
      '30',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save Exam Mark'));
    await tester.pumpAndSettle();
    expect(attendanceRepo.grades.length, 1);
    expect(attendanceRepo.grades.first.carryMark, 48);
    expect(attendanceRepo.grades.first.examMark, 30);
    expect(attendanceRepo.grades.first.totalMark, 78);
    expect(attendanceRepo.grades.first.grade, 'A-');
    expect(attendanceRepo.grades.first.gradePoint, 3.87);
    expect(attendanceRepo.grades.first.status, 'draft');

    // Combined Read-Only Academic Grading Summary screen
    await tester.tap(find.byKey(const ValueKey('lecturer-nav-8')));
    await tester.pumpAndSettle();
    expect(find.text('Academic Grading'), findsOneWidget);
    expect(find.text('78%'), findsOneWidget);
    expect(find.text('A-'), findsOneWidget);
    expect(find.text('3.87'), findsOneWidget);
    expect(find.text('Draft'), findsOneWidget);
  });
}

class _StubStaffCaptchaClient implements StaffLoginCaptchaClient {
  int createdCount = 0;

  static final Uint8List _oneByOnePng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  Future<StaffCaptchaChallenge> createChallenge() async {
    createdCount++;
    return StaffCaptchaChallenge(
      challengeToken: 'stub-token-$createdCount',
      imageBytes: _oneByOnePng,
    );
  }
}
