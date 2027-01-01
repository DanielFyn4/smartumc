import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../../core/firebase/smartumc_callable.dart';
import 'admin_models.dart';

abstract interface class AdminRepository {
  Future<AdminDashboardOverview> getDashboardOverview();
  Future<AdminUserListResult> listUsers({
    required String role,
    String? search,
    String? status,
  });
  Future<AdminStudentProfileDetail> getStudentProfile(String studentUid);
  Future<Map<String, dynamic>> createSyntheticStudent(Map<String, dynamic> payload);
  Future<AdminUserRecord> updateStudentProfile(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> createSyntheticLecturer(Map<String, dynamic> payload);
  Future<AdminUserRecord> updateLecturerProfile(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> createSyntheticAdmin(Map<String, dynamic> payload);
  Future<void> resetAdminPassword({required String targetUid, required String newPassword});
  Future<void> resetUserPassword({required String targetUid, required String newPassword});
  Future<void> deleteAdminAccount(String targetUid);
  Future<void> deletePortalRecord({required String entityType, required String recordId});
  Future<List<Map<String, dynamic>>> listAuditLogs();
  Future<void> recordAdminAuthEvent({
    required String eventType,
    String? identifier,
    String? reasonCode,
  });
  Future<void> updateUserStatus({required String targetUid, required String status});
  Future<AdminPortalCatalog> loadPortalCatalog();
  Future<Map<String, dynamic>> upsertCourse(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> upsertCourseOffering(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> assignStudentEnrollment(Map<String, dynamic> payload);
  Future<void> updateEnrollmentStatus({required String enrollmentId, required String status});
  Future<Map<String, dynamic>> upsertBulletin(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> upsertCalendarEvent(Map<String, dynamic> payload);
  Future<Map<String, dynamic>> upsertAcademicResult(Map<String, dynamic> payload);
  Future<void> updateSupportTicket(Map<String, dynamic> payload);
  Future<void> deleteSupportTickets(List<String> ticketIds);
  Future<Map<String, dynamic>> upsertDailyQuote(Map<String, dynamic> payload);
  Future<void> setGradeLockConfig({
    required String scope,
    required String targetId,
    required String markType,
    required bool? locked,
  });
  Future<List<Map<String, dynamic>>> listGradeUnlockRequests();
  Future<void> resolveGradeUnlockRequest({
    required String requestId,
    required String decision,
    String? reviewNote,
  });
  Future<Map<String, dynamic>> publishAcademicResults({
    required String scope,
    required String targetId,
    required String action,
  });
}

class FirebaseAdminRepository implements AdminRepository {
  FirebaseAdminRepository({
    FirebaseFunctions? functions,
    FirebaseFirestore? firestore,
  })  : _functionsOverride = functions,
        _firestoreOverride = firestore;

  final FirebaseFunctions? _functionsOverride;
  final FirebaseFirestore? _firestoreOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    final callable = smartUmcCallable(_functions, name);
    final result = await callable.call<dynamic>(data);
    if (result.data is Map) {
      return Map<String, dynamic>.from(result.data as Map);
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _docs(QuerySnapshot<Map<String, dynamic>> snap) {
    return snap.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
  }

  @override
  Future<AdminDashboardOverview> getDashboardOverview() async {
    final map = await _call('getAdminDashboardOverview', {});
    return AdminDashboardOverview.fromMap(map);
  }

  @override
  Future<AdminUserListResult> listUsers({
    required String role,
    String? search,
    String? status,
  }) async {
    final map = await _call('listUsers', {
      'role': role,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
    });
    final counts = map['counts'] is Map
        ? Map<String, dynamic>.from(map['counts'] as Map)
        : <String, dynamic>{};
    final users = map['users'] is List
        ? (map['users'] as List)
              .whereType<Map>()
              .map((m) => AdminUserRecord.fromMap(Map<String, dynamic>.from(m)))
              .toList()
        : <AdminUserRecord>[];
    return AdminUserListResult(
      users: users,
      total: (counts['total'] as num?)?.toInt() ?? users.length,
      active: (counts['active'] as num?)?.toInt() ?? 0,
      inactive: (counts['inactive'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  Future<AdminStudentProfileDetail> getStudentProfile(String studentUid) async {
    final map = await _call('getStudentProfile', {'studentUid': studentUid});
    final studentMap = map['student'] is Map
        ? Map<String, dynamic>.from(map['student'] as Map)
        : <String, dynamic>{};
    final enrollments = map['enrollments'] is List
        ? (map['enrollments'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
        : <Map<String, dynamic>>[];
    return AdminStudentProfileDetail(
      student: AdminUserRecord.fromMap(studentMap),
      enrollments: enrollments,
    );
  }

  @override
  Future<Map<String, dynamic>> createSyntheticStudent(Map<String, dynamic> payload) =>
      _call('createSyntheticStudent', payload);

  @override
  Future<AdminUserRecord> updateStudentProfile(Map<String, dynamic> payload) async {
    final map = await _call('updateStudentProfile', payload);
    final studentMap = map['student'] is Map
        ? Map<String, dynamic>.from(map['student'] as Map)
        : <String, dynamic>{};
    return AdminUserRecord.fromMap(studentMap);
  }

  @override
  Future<Map<String, dynamic>> createSyntheticLecturer(Map<String, dynamic> payload) =>
      _call('createSyntheticLecturer', payload);

  @override
  Future<AdminUserRecord> updateLecturerProfile(Map<String, dynamic> payload) async {
    final map = await _call('updateLecturerProfile', payload);
    final lecturerMap = map['lecturer'] is Map
        ? Map<String, dynamic>.from(map['lecturer'] as Map)
        : <String, dynamic>{};
    return AdminUserRecord.fromMap(lecturerMap);
  }

  @override
  Future<Map<String, dynamic>> createSyntheticAdmin(Map<String, dynamic> payload) =>
      _call('createSyntheticAdmin', payload);

  @override
  Future<void> resetAdminPassword({
    required String targetUid,
    required String newPassword,
  }) async {
    await _call('resetAdminPassword', {
      'targetUid': targetUid,
      'newPassword': newPassword,
    });
  }

  @override
  Future<void> resetUserPassword({
    required String targetUid,
    required String newPassword,
  }) async {
    await _call('resetUserPassword', {
      'targetUid': targetUid,
      'newPassword': newPassword,
    });
  }

  @override
  Future<void> deleteAdminAccount(String targetUid) async {
    await _call('deleteAdminAccount', {'targetUid': targetUid});
  }

  @override
  Future<void> deletePortalRecord({
    required String entityType,
    required String recordId,
  }) async {
    await _call('deletePortalRecord', {
      'entityType': entityType,
      'recordId': recordId,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listAuditLogs() async {
    final map = await _call('listAuditLogs', {});
    final list = map['logs'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  @override
  Future<void> updateUserStatus({required String targetUid, required String status}) async {
    await _call('updateUserStatus', {'targetUid': targetUid, 'status': status});
  }

  @override
  Future<AdminPortalCatalog> loadPortalCatalog() async {
    final resultsFuture = Future.wait([
      _firestore.collection('semesters').get(),
      _firestore.collection('courses').get(),
      _firestore.collection('courseOfferings').get(),
      _firestore.collection('enrollments').get(),
      _firestore.collection('bulletins').get(),
      _firestore.collection('calendarEvents').get(),
      _firestore.collection('academicResults').get(),
      _firestore.collection('supportTickets').get(),
    ]);
    final quotesFuture = _call('listDailyQuotes', {})
        .then((map) {
          final list = map['quotes'];
          if (list is! List) return <Map<String, dynamic>>[];
          return list
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        })
        .catchError((_) => <Map<String, dynamic>>[]);

    final results = await resultsFuture;
    final quotes = await quotesFuture;
    return AdminPortalCatalog(
      semesters: _docs(results[0]),
      courses: _docs(results[1]),
      offerings: _docs(results[2]),
      enrollments: _docs(results[3]),
      bulletins: _docs(results[4]),
      calendarEvents: _docs(results[5]),
      academicResults: _docs(results[6]),
      supportTickets: _docs(results[7]),
      dailyQuotes: quotes,
    );
  }

  @override
  Future<Map<String, dynamic>> upsertCourse(Map<String, dynamic> payload) =>
      _call('upsertCourse', payload);

  @override
  Future<Map<String, dynamic>> upsertCourseOffering(Map<String, dynamic> payload) =>
      _call('upsertCourseOffering', payload);

  @override
  Future<Map<String, dynamic>> assignStudentEnrollment(Map<String, dynamic> payload) =>
      _call('assignStudentEnrollment', payload);

  @override
  Future<void> updateEnrollmentStatus({
    required String enrollmentId,
    required String status,
  }) async {
    await _call('updateEnrollmentStatus', {
      'enrollmentId': enrollmentId,
      'status': status,
    });
  }

  @override
  Future<Map<String, dynamic>> upsertBulletin(Map<String, dynamic> payload) =>
      _call('upsertBulletin', payload);

  @override
  Future<Map<String, dynamic>> upsertCalendarEvent(Map<String, dynamic> payload) =>
      _call('upsertCalendarEvent', payload);

  @override
  Future<Map<String, dynamic>> upsertAcademicResult(Map<String, dynamic> payload) =>
      _call('upsertAcademicResult', payload);

  @override
  Future<void> updateSupportTicket(Map<String, dynamic> payload) async {
    await _call('updateSupportTicket', payload);
  }

  @override
  Future<void> deleteSupportTickets(List<String> ticketIds) async {
    await _call('deleteSupportTickets', {'ticketIds': ticketIds});
  }

  @override
  Future<Map<String, dynamic>> upsertDailyQuote(Map<String, dynamic> payload) =>
      _call('upsertDailyQuote', payload);

  @override
  Future<void> setGradeLockConfig({
    required String scope,
    required String targetId,
    required String markType,
    required bool? locked,
  }) async {
    await _call('setGradeLockConfig', {
      'scope': scope,
      'targetId': targetId,
      'markType': markType,
      'locked': locked,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listGradeUnlockRequests() async {
    final map = await _call('listGradeUnlockRequests', {});
    final list = map['requests'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  @override
  Future<void> resolveGradeUnlockRequest({
    required String requestId,
    required String decision,
    String? reviewNote,
  }) async {
    await _call('resolveGradeUnlockRequest', {
      'requestId': requestId,
      'decision': decision,
      if (reviewNote != null && reviewNote.trim().isNotEmpty)
        'reviewNote': reviewNote.trim(),
    });
  }

  @override
  Future<Map<String, dynamic>> publishAcademicResults({
    required String scope,
    required String targetId,
    required String action,
  }) =>
      _call('publishAcademicResults', {
        'scope': scope,
        'targetId': targetId,
        'action': action,
      });

  @override
  Future<void> recordAdminAuthEvent({
    required String eventType,
    String? identifier,
    String? reasonCode,
  }) async {
    try {
      await _call('recordAdminAuthEvent', {
        'eventType': eventType,
        if (identifier != null && identifier.trim().isNotEmpty)
          'identifier': identifier.trim(),
        if (reasonCode != null && reasonCode.trim().isNotEmpty)
          'reasonCode': reasonCode.trim(),
      });
    } catch (_) {
      // Best-effort security telemetry; never block sign-in or sign-out.
    }
  }

  /// Best-effort helper used by [WebPortalLoginScreen] when no injected
  /// [AdminRepository] instance is present.
  static Future<void> logAdminAuthEventBestEffort({
    required String eventType,
    String? identifier,
    String? reasonCode,
  }) async {
    try {
      final callable = smartUmcCallable(
        FirebaseFunctions.instance,
        'recordAdminAuthEvent',
      );
      await callable.call<dynamic>({
        'eventType': eventType,
        if (identifier != null && identifier.trim().isNotEmpty)
          'identifier': identifier.trim(),
        if (reasonCode != null && reasonCode.trim().isNotEmpty)
          'reasonCode': reasonCode.trim(),
      });
    } catch (_) {
      // Never block authentication UI if Firebase isn't initialized in tests.
    }
  }
}
