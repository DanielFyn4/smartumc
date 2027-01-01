// Data models for the Lecturer Web Attendance Dashboard (Stages 4B & 4C).

class LecturerSessionSummary {
  const LecturerSessionSummary({
    required this.sessionId,
    required this.courseOfferingId,
    required this.semesterId,
    required this.attendanceMode,
    required this.qrMode,
    required this.status,
    required this.classDate,
    required this.scheduleDay,
    required this.startTime,
    required this.endTime,
    required this.venue,
    required this.groupId,
    this.createdAt,
  });

  final String sessionId;
  final String courseOfferingId;
  final String semesterId;
  final String attendanceMode;
  final String qrMode;
  final String status;
  final String classDate;
  final String scheduleDay;
  final String startTime;
  final String endTime;
  final String venue;
  final String groupId;
  final String? createdAt;

  factory LecturerSessionSummary.fromMap(Map<String, dynamic> map) {
    final occ = map['occurrence'] is Map
        ? Map<String, dynamic>.from(map['occurrence'] as Map)
        : <String, dynamic>{};
    return LecturerSessionSummary(
      sessionId: (map['sessionId'] as String?) ?? '',
      courseOfferingId: (map['courseOfferingId'] as String?) ?? '',
      semesterId: (map['semesterId'] as String?) ?? '',
      attendanceMode: (map['attendanceMode'] as String?) ?? 'physical',
      qrMode: (map['qrMode'] as String?) ?? 'static',
      status: (map['status'] as String?) ?? 'created',
      classDate: (occ['classDate'] as String?) ?? '',
      scheduleDay: (occ['scheduleDay'] as String?) ?? '',
      startTime: (occ['startTime'] as String?) ?? '',
      endTime: (occ['endTime'] as String?) ?? '',
      venue: (occ['venue'] as String?) ?? '',
      groupId: (occ['groupId'] as String?) ?? '',
      createdAt: map['createdAt'] as String?,
    );
  }
}

class LecturerRosterStudent {
  const LecturerRosterStudent({
    required this.studentUid,
    required this.displayName,
    required this.matricNumber,
    required this.attendanceSubmissionStatus,
    this.scanAt,
    this.displayIndicator,
    this.locationEvidence,
    this.lecturerJudgementStatus,
  });

  final String studentUid;
  final String displayName;
  final String matricNumber;
  final String attendanceSubmissionStatus;
  final String? scanAt;
  final String? displayIndicator;
  final Map<String, dynamic>? locationEvidence;
  final String? lecturerJudgementStatus;

  bool get isAttended =>
      attendanceSubmissionStatus == 'submitted' && displayIndicator != 'red';

  factory LecturerRosterStudent.fromMap(Map<String, dynamic> map) {
    final loc = map['locationEvidence'];
    final judgement = map['lecturerJudgement'];
    final judgementStatus = judgement is Map
        ? judgement['status'] as String?
        : null;
    return LecturerRosterStudent(
      studentUid: (map['studentUid'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Student',
      matricNumber: (map['matricNumber'] as String?) ?? '-',
      attendanceSubmissionStatus:
          (map['attendanceSubmissionStatus'] as String?) ?? 'pending',
      scanAt: map['scanAt'] as String?,
      displayIndicator: map['displayIndicator'] as String?,
      locationEvidence: loc is Map ? Map<String, dynamic>.from(loc) : null,
      lecturerJudgementStatus: judgementStatus,
    );
  }
}

class LecturerOfferingStudent {
  const LecturerOfferingStudent({
    required this.studentUid,
    required this.displayName,
    required this.matricNumber,
    this.contactEmail,
    this.programme,
    this.status = 'active',
  });

  final String studentUid;
  final String displayName;
  final String matricNumber;
  final String? contactEmail;
  final String? programme;
  final String status;

  factory LecturerOfferingStudent.fromMap(Map<String, dynamic> map) {
    return LecturerOfferingStudent(
      studentUid: (map['studentUid'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Student',
      matricNumber: (map['matricNumber'] as String?) ?? '-',
      contactEmail: map['contactEmail'] as String?,
      programme: map['programme'] as String?,
      status: (map['status'] as String?) ?? 'active',
    );
  }
}

class LecturerSessionAttendanceDetail {
  const LecturerSessionAttendanceDetail({
    required this.sessionId,
    required this.status,
    required this.attendanceMode,
    required this.students,
  });

  final String sessionId;
  final String status;
  final String attendanceMode;
  final List<LecturerRosterStudent> students;

  int get verifiedCount =>
      students.where((s) => s.displayIndicator == 'green').length;
  int get unverifiedCount =>
      students.where((s) => s.displayIndicator == 'yellow').length;
  int get noScanCount => students
      .where(
        (s) =>
            s.displayIndicator == 'red' ||
            s.attendanceSubmissionStatus != 'submitted',
      )
      .length;
}

class LecturerQrTokenResult {
  const LecturerQrTokenResult({
    required this.sessionId,
    required this.mode,
    required this.token,
    this.validUntilMs,
  });

  final String sessionId;
  final String mode;
  final String token;
  final int? validUntilMs;
}

class LecturerCourseGrade {
  const LecturerCourseGrade({
    required this.studentUid,
    required this.grade,
    required this.gradePoint,
    required this.status,
    this.carryMark,
    this.examMark,
    this.isComplete = true,
    this.totalMark,
    this.gradedByName,
  });

  final String studentUid;
  final double? carryMark;
  final double? examMark;
  final bool isComplete;
  final double? totalMark;
  final String grade;
  final double gradePoint;
  final String status;
  final String? gradedByName;

  factory LecturerCourseGrade.fromMap(Map<String, dynamic> map) {
    final rawCarry = map['carryMark'];
    final rawExam = map['examMark'];
    final rawMark = map['totalMark'];
    final carry = rawCarry is num ? rawCarry.toDouble() : null;
    final exam = rawExam is num ? rawExam.toDouble() : null;
    final total = rawMark is num ? rawMark.toDouble() : null;
    final complete = map['isComplete'] is bool
        ? map['isComplete'] as bool
        : (carry != null && exam != null) ||
            (carry == null && exam == null && total != null);
    return LecturerCourseGrade(
      studentUid: (map['studentUid'] as String?) ?? '',
      carryMark: carry,
      examMark: exam,
      isComplete: complete,
      totalMark: total,
      grade: (map['grade'] as String?) ?? '',
      gradePoint: (map['gradePoint'] as num?)?.toDouble() ?? 0.0,
      status: (map['status'] as String?) ?? 'draft',
      gradedByName: map['gradedByName'] as String?,
    );
  }
}

class LecturerGradeLockStatus {
  const LecturerGradeLockStatus({
    this.carryLocked = false,
    this.examLocked = false,
    this.semesterCarryLocked = false,
    this.semesterExamLocked = false,
    this.offeringCarryOverride,
    this.offeringExamOverride,
  });

  final bool carryLocked;
  final bool examLocked;
  final bool semesterCarryLocked;
  final bool semesterExamLocked;
  final bool? offeringCarryOverride;
  final bool? offeringExamOverride;

  factory LecturerGradeLockStatus.fromMap(Map<String, dynamic> map) {
    return LecturerGradeLockStatus(
      carryLocked: map['carryLocked'] == true,
      examLocked: map['examLocked'] == true,
      semesterCarryLocked: map['semesterCarryLocked'] == true,
      semesterExamLocked: map['semesterExamLocked'] == true,
      offeringCarryOverride: map['offeringCarryOverride'] is bool
          ? map['offeringCarryOverride'] as bool
          : null,
      offeringExamOverride: map['offeringExamOverride'] is bool
          ? map['offeringExamOverride'] as bool
          : null,
    );
  }
}

class LecturerGradeUnlockRequest {
  const LecturerGradeUnlockRequest({
    required this.id,
    required this.courseOfferingId,
    required this.markType,
    required this.reason,
    required this.status,
    this.reviewNote,
    this.createdAt,
  });

  final String id;
  final String courseOfferingId;
  final String markType; // 'carry' | 'exam'
  final String reason;
  final String status; // 'pending' | 'approved' | 'rejected'
  final String? reviewNote;
  final String? createdAt;

  factory LecturerGradeUnlockRequest.fromMap(Map<String, dynamic> map) {
    return LecturerGradeUnlockRequest(
      id: (map['id'] as String?) ?? '',
      courseOfferingId: (map['courseOfferingId'] as String?) ?? '',
      markType: (map['markType'] as String?) ?? 'carry',
      reason: (map['reason'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'pending',
      reviewNote: map['reviewNote'] as String?,
      createdAt: map['createdAt'] as String?,
    );
  }
}

class LecturerCourseGradingBundle {
  const LecturerCourseGradingBundle({
    this.results = const [],
    this.lockStatus = const LecturerGradeLockStatus(),
    this.unlockRequests = const [],
  });

  final List<LecturerCourseGrade> results;
  final LecturerGradeLockStatus lockStatus;
  final List<LecturerGradeUnlockRequest> unlockRequests;
}
