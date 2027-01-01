import 'package:cloud_functions/cloud_functions.dart';

import '../../core/firebase/smartumc_callable.dart';
import 'lecturer_attendance_models.dart';

abstract interface class LecturerAttendanceRepository {
  Future<List<LecturerSessionSummary>> listSessions({String? courseOfferingId});
  Future<String> createSession({
    required String courseOfferingId,
    required String attendanceMode,
    required String qrMode,
    required String classDate,
    required int scheduleIndex,
  });
  Future<void> openSession(String sessionId);
  Future<void> closeSession(String sessionId);
  Future<LecturerSessionAttendanceDetail> getSessionAttendance(String sessionId);
  Future<List<LecturerOfferingStudent>> getOfferingStudents(
    String courseOfferingId,
  );
  Future<void> setStudentAttendance({
    required String sessionId,
    required String studentUid,
    required bool attended,
    String? note,
  });
  Future<LecturerQrTokenResult> getAttendanceQr(String sessionId);
  Future<List<LecturerCourseGrade>> listCourseResults(String courseOfferingId);
  Future<LecturerCourseGradingBundle> getCourseGradingBundle(
    String courseOfferingId,
  );
  Future<LecturerCourseGrade> upsertCourseResult({
    required String courseOfferingId,
    required String studentUid,
    required double totalMark,
    required String status,
  });
  Future<LecturerCourseGrade> upsertMarkEntry({
    required String courseOfferingId,
    required String studentUid,
    required String markType,
    required double mark,
  });
  Future<LecturerGradeUnlockRequest> requestGradeUnlock({
    required String courseOfferingId,
    required String markType,
    required String reason,
  });
}

class FirebaseLecturerAttendanceRepository
    implements LecturerAttendanceRepository {
  FirebaseLecturerAttendanceRepository({FirebaseFunctions? functions})
      : _functionsOverride = functions;

  final FirebaseFunctions? _functionsOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    final callable = smartUmcCallable(_functions, name);
    final result = await callable.call<dynamic>(data);
    if (result.data is Map) {
      return Map<String, dynamic>.from(result.data as Map);
    }
    return <String, dynamic>{};
  }

  @override
  Future<List<LecturerSessionSummary>> listSessions({
    String? courseOfferingId,
  }) async {
    final map = await _call('listLecturerAttendanceSessions', {
      if (courseOfferingId != null && courseOfferingId.isNotEmpty)
        'courseOfferingId': courseOfferingId,
    });
    final list = map['sessions'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => LecturerSessionSummary.fromMap(Map<String, dynamic>.from(m)))
        .toList();
  }

  @override
  Future<String> createSession({
    required String courseOfferingId,
    required String attendanceMode,
    required String qrMode,
    required String classDate,
    required int scheduleIndex,
  }) async {
    final map = await _call('createAttendanceSession', {
      'courseOfferingId': courseOfferingId,
      'attendanceMode': attendanceMode,
      'qrMode': qrMode,
      'occurrence': {
        'classDate': classDate,
        'scheduleIndex': scheduleIndex,
      },
    });
    return (map['sessionId'] as String?) ?? '';
  }

  @override
  Future<void> openSession(String sessionId) async {
    await _call('openAttendanceSession', {'sessionId': sessionId});
  }

  @override
  Future<void> closeSession(String sessionId) async {
    await _call('closeAttendanceSession', {'sessionId': sessionId});
  }

  @override
  Future<LecturerSessionAttendanceDetail> getSessionAttendance(
    String sessionId,
  ) async {
    final map = await _call('getLecturerSessionAttendance', {
      'sessionId': sessionId,
    });
    final list = map['students'];
    final students = list is List
        ? list
              .whereType<Map>()
              .map(
                (m) =>
                    LecturerRosterStudent.fromMap(Map<String, dynamic>.from(m)),
              )
              .toList()
        : <LecturerRosterStudent>[];
    return LecturerSessionAttendanceDetail(
      sessionId: (map['sessionId'] as String?) ?? sessionId,
      status: (map['status'] as String?) ?? 'created',
      attendanceMode: (map['attendanceMode'] as String?) ?? 'physical',
      students: students,
    );
  }

  @override
  Future<List<LecturerOfferingStudent>> getOfferingStudents(
    String courseOfferingId,
  ) async {
    final map = await _call('getLecturerOfferingStudents', {
      'courseOfferingId': courseOfferingId,
    });
    final list = map['students'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map(
          (m) => LecturerOfferingStudent.fromMap(Map<String, dynamic>.from(m)),
        )
        .toList();
  }

  @override
  Future<void> setStudentAttendance({
    required String sessionId,
    required String studentUid,
    required bool attended,
    String? note,
  }) async {
    await _call('setLecturerStudentAttendance', {
      'sessionId': sessionId,
      'studentUid': studentUid,
      'attended': attended,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
  }

  @override
  Future<LecturerQrTokenResult> getAttendanceQr(String sessionId) async {
    final map = await _call('getAttendanceQr', {'sessionId': sessionId});
    return LecturerQrTokenResult(
      sessionId: (map['sessionId'] as String?) ?? sessionId,
      mode: (map['mode'] as String?) ?? 'static',
      token: (map['token'] as String?) ?? '',
      validUntilMs: (map['validUntil'] as num?)?.toInt(),
    );
  }

  @override
  Future<LecturerCourseGradingBundle> getCourseGradingBundle(
    String courseOfferingId,
  ) async {
    final map = await _call('listLecturerCourseResults', {
      'courseOfferingId': courseOfferingId,
    });
    final list = map['results'];
    final results = list is List
        ? list
              .whereType<Map>()
              .map(
                (m) =>
                    LecturerCourseGrade.fromMap(Map<String, dynamic>.from(m)),
              )
              .toList()
        : const <LecturerCourseGrade>[];
    final lockRaw = map['lockStatus'];
    final lockStatus = lockRaw is Map
        ? LecturerGradeLockStatus.fromMap(Map<String, dynamic>.from(lockRaw))
        : const LecturerGradeLockStatus();
    final reqRaw = map['unlockRequests'];
    final unlockRequests = reqRaw is List
        ? reqRaw
              .whereType<Map>()
              .map(
                (m) => LecturerGradeUnlockRequest.fromMap(
                  Map<String, dynamic>.from(m),
                ),
              )
              .toList()
        : const <LecturerGradeUnlockRequest>[];
    return LecturerCourseGradingBundle(
      results: results,
      lockStatus: lockStatus,
      unlockRequests: unlockRequests,
    );
  }

  @override
  Future<List<LecturerCourseGrade>> listCourseResults(
    String courseOfferingId,
  ) async {
    final bundle = await getCourseGradingBundle(courseOfferingId);
    return bundle.results;
  }

  @override
  Future<LecturerCourseGrade> upsertCourseResult({
    required String courseOfferingId,
    required String studentUid,
    required double totalMark,
    required String status,
  }) async {
    final map = await _call('upsertLecturerAcademicResult', {
      'courseOfferingId': courseOfferingId,
      'studentUid': studentUid,
      'totalMark': totalMark,
      'status': status,
    });
    return LecturerCourseGrade.fromMap(map);
  }

  @override
  Future<LecturerCourseGrade> upsertMarkEntry({
    required String courseOfferingId,
    required String studentUid,
    required String markType,
    required double mark,
  }) async {
    final map = await _call('upsertLecturerMarkEntry', {
      'courseOfferingId': courseOfferingId,
      'studentUid': studentUid,
      'markType': markType,
      'mark': mark,
    });
    return LecturerCourseGrade.fromMap(map);
  }

  @override
  Future<LecturerGradeUnlockRequest> requestGradeUnlock({
    required String courseOfferingId,
    required String markType,
    required String reason,
  }) async {
    final map = await _call('requestGradeUnlock', {
      'courseOfferingId': courseOfferingId,
      'markType': markType,
      'reason': reason,
    });
    return LecturerGradeUnlockRequest.fromMap(map);
  }
}
