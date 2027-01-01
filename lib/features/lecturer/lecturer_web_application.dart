import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/academics/academic_models.dart';
import '../../core/academics/academic_repository.dart';
import '../../core/authentication/auth_service.dart';
import '../../core/authentication/auth_user.dart';
import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_theme.dart';
import '../../core/design_system/widgets/smart_umc_app_icon.dart';
import '../../core/firebase/smartumc_health_ping.dart';
import '../admin/admin_form_modal.dart';
import '../student/portal/student_portal_repository.dart';
import 'lecturer_attendance_models.dart';
import 'lecturer_attendance_repository.dart';
import 'lecturer_grading_view.dart';
import 'lecturer_student_roster_view.dart';
import 'lecturer_support_view.dart';
import 'lecturer_views.dart';
import 'lecturer_widgets.dart';

/// Lecturer Web Portal matching the Figma designs:
/// Dashboard Overview, Attendance, My Courses, QR Session Details,
/// Class Schedule, and My Profile.
/// Dynamic 60s QR canvas rendering connects in Stage 4C.
class LecturerWebApplication extends StatefulWidget {
  const LecturerWebApplication({
    required this.user,
    required this.authService,
    required this.academicRepository,
    this.attendanceRepository,
    this.portalRepository,
    this.initialSection = 0,
    super.key,
  });

  final AuthUser user;
  final AuthService authService;
  final AcademicRepository academicRepository;
  final LecturerAttendanceRepository? attendanceRepository;
  final StudentPortalRepository? portalRepository;
  final int initialSection;

  @override
  State<LecturerWebApplication> createState() => _LecturerWebApplicationState();
}

class _LecturerWebApplicationState extends State<LecturerWebApplication>
    with TickerProviderStateMixin {
  static const _navItems = <(String, IconData)>[
    ('Dashboard Overview', LucideIcons.layoutGrid),
    ('Attendance', LucideIcons.qrCode),
    ('Student Roster', LucideIcons.users),
    ('My Courses', LucideIcons.bookOpen),
    ('QR Session Details', LucideIcons.scanQrCode),
    ('Class Schedule', LucideIcons.calendarDays),
    ('My Profile', LucideIcons.userRound),
    ('Help & Support', LucideIcons.lifeBuoy),
    ('Grading', LucideIcons.award),
    ('Carry Marks', LucideIcons.clipboardList),
    ('Exam Marks', LucideIcons.fileCheck2),
  ];

  // Logical sidebar categories while keeping existing nav indices stable.
  static const _sidebarSections = <(String, List<int>)>[
    ('OVERVIEW', [0]),
    ('ATTENDANCE & CLASSES', [1, 2, 3, 4, 5]),
    ('ASSESSMENT & GRADING', [9, 10, 8]),
    ('ACCOUNT', [6, 7]),
  ];

  late final LecturerAttendanceRepository _attendanceRepo =
      widget.attendanceRepository ?? FirebaseLecturerAttendanceRepository();
  FirebaseStudentPortalRepository? _ownedPortalRepo;
  late final StudentPortalRepository _portalRepo =
      widget.portalRepository ??
      (widget.attendanceRepository != null
          ? const EmptyStudentPortalRepository()
          : (_ownedPortalRepo = FirebaseStudentPortalRepository()));

  late int _selectedSection = widget.initialSection.clamp(
    0,
    _navItems.length - 1,
  );
  late final Set<int> _mountedSections = {_selectedSection};
  final Map<int, (int, Widget)> _sectionCache = {};
  int _dataVersion = 0;
  bool _isPureTabSwitch = false;

  @override
  void setState(VoidCallback fn) {
    if (!_isPureTabSwitch) {
      _dataVersion++;
    }
    super.setState(fn);
  }

  late final AnimationController _transitionCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    value: 1.0,
  );
  late final Animation<double> _fadeAnim = Tween<double>(
    begin: 0.68,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _transitionCtrl, curve: Curves.easeOutCubic));
  late final Animation<Offset> _slideAnim = Tween<Offset>(
    begin: const Offset(0, 0.008),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _transitionCtrl, curve: Curves.easeOutCubic));

  List<CourseOffering> _offerings = const [];
  CourseOffering? _selectedOffering;
  List<LecturerSessionSummary> _allSessions = const [];
  List<LecturerSessionSummary> _offeringSessions = const [];
  LecturerSessionSummary? _selectedSession;
  final Map<String, LecturerSessionAttendanceDetail> _rosterCache = {};
  final Map<String, List<LecturerOfferingStudent>> _offeringStudentsCache = {};
  final Map<String, List<LecturerCourseGrade>> _courseGradesCache = {};
  final Map<String, LecturerCourseGradingBundle> _courseGradingCache = {};
  final Set<String> _updatingStudentUids = {};

  bool _loading = true;
  bool _refreshing = false;
  bool _busy = false;
  String? _error;
  Timer? _liveRosterTimer;

  // Session default preferences (local to this browser session).
  bool _defaultDynamicQr = true;
  bool _defaultRequireLocation = true;
  bool _sidebarCollapsed = false;

  late final AnimationController _sidebarCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _sidebarAnim = CurvedAnimation(
    parent: _sidebarCtrl,
    curve: Curves.easeInOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );

  void _toggleSidebar() {
    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
    if (_sidebarCollapsed) {
      _sidebarCtrl.forward();
    } else {
      _sidebarCtrl.reverse();
    }
  }

  final SmartUmcKeepAlive _keepAlive = SmartUmcKeepAlive();

  @override
  void initState() {
    super.initState();
    _keepAlive.start();
    _loadOfferingsAndSessions();
    _liveRosterTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _pollActiveSessionRoster(),
    );
  }

  @override
  void dispose() {
    _keepAlive.dispose();
    _liveRosterTimer?.cancel();
    _ownedPortalRepo?.dispose();
    _transitionCtrl.dispose();
    _sidebarCtrl.dispose();
    super.dispose();
  }

  Future<void> _pollActiveSessionRoster() async {
    if (!mounted || _busy || _loading) return;
    if (_selectedSection != 1 && _selectedSection != 2 && _selectedSection != 4) {
      return;
    }
    final session = _selectedSession;
    if (session == null || session.status != 'open') return;
    try {
      final fresh = await _attendanceRepo.getSessionAttendance(session.sessionId);
      if (!mounted || _selectedSession?.sessionId != session.sessionId) return;
      setState(() => _rosterCache[session.sessionId] = fresh);
    } catch (_) {
      // Silent background poll; keep existing roster on transient network error.
    }
  }

  void _selectSection(int index) {
    if (_selectedSection == index) return;
    final isFirstVisit = !_mountedSections.contains(index);
    _isPureTabSwitch = true;
    try {
      setState(() {
        _mountedSections.add(index);
        _selectedSection = index;
      });
    } finally {
      _isPureTabSwitch = false;
    }
    if (isFirstVisit) {
      _transitionCtrl.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _transitionCtrl.forward(from: 0);
      });
    } else {
      _transitionCtrl.forward(from: 0);
    }
  }

  Future<void> _loadOfferingsAndSessions({int attempt = 0}) async {
    final hasData = _offerings.isNotEmpty;
    setState(() {
      _loading = !hasData;
      _refreshing = hasData;
      _error = null;
    });
    try {
      final result = await widget.academicRepository.getLecturerOfferings();
      if (!mounted) return;
      final offerings = result.value ?? const <CourseOffering>[];
      final activeOffering = _selectedOffering != null &&
              offerings.any((o) => o.id == _selectedOffering!.id)
          ? offerings.firstWhere((o) => o.id == _selectedOffering!.id)
          : (offerings.isNotEmpty ? offerings.first : null);

      setState(() {
        _offerings = offerings;
        _selectedOffering = activeOffering;
        _loading = false;
      });

      if (offerings.isEmpty) {
        setState(() {
          _allSessions = const [];
          _offeringSessions = const [];
          _selectedSession = null;
          _refreshing = false;
        });
        return;
      }

      // Fetch sessions and enrolled student rosters for all assigned offerings
      // in parallel so Attendance and Student Roster open instantaneously.
      final sessionLists = await Future.wait(
        offerings.map(
          (o) => _attendanceRepo
              .listSessions(courseOfferingId: o.id)
              .catchError((_) => const <LecturerSessionSummary>[]),
        ),
      );
      unawaited(
        Future.wait(
          offerings.map(
            (o) => _attendanceRepo
                .getOfferingStudents(o.id)
                .then((students) {
                  if (mounted) {
                    setState(() => _offeringStudentsCache[o.id] = students);
                  }
                })
                .catchError((_) {}),
          ),
        ),
      );
      unawaited(
        Future.wait(
          offerings.map(
            (o) => _attendanceRepo
                .getCourseGradingBundle(o.id)
                .then((bundle) {
                  if (mounted) {
                    setState(() {
                      _courseGradingCache[o.id] = bundle;
                      _courseGradesCache[o.id] = bundle.results;
                    });
                  }
                })
                .catchError((_) {}),
          ),
        ),
      );
      if (!mounted) return;

      final combined = <LecturerSessionSummary>[
        for (final list in sessionLists) ...list,
      ]..sort((a, b) => b.classDate.compareTo(a.classDate));

      final selectedSessions = activeOffering != null
          ? combined
                .where((s) => s.courseOfferingId == activeOffering.id)
                .toList()
          : const <LecturerSessionSummary>[];

      final activeSession = _selectedSession != null &&
              selectedSessions.any(
                (s) => s.sessionId == _selectedSession!.sessionId,
              )
          ? selectedSessions.firstWhere(
              (s) => s.sessionId == _selectedSession!.sessionId,
            )
          : (selectedSessions.isNotEmpty ? selectedSessions.first : null);

      setState(() {
        _allSessions = combined;
        _offeringSessions = selectedSessions;
        _selectedSession = activeSession;
        _refreshing = false;
      });

      if (activeSession != null) {
        await _loadSessionRoster(activeSession.sessionId);
      }

      // Pre-warm rosters for recent sessions in the background so switching
      // courses or clicking View Report renders instantly.
      final toPrewarm = combined
          .where((s) => !_rosterCache.containsKey(s.sessionId))
          .take(6)
          .toList();
      if (toPrewarm.isNotEmpty) {
        unawaited(
          Future.wait(
            toPrewarm.map(
              (s) => _attendanceRepo
                  .getSessionAttendance(s.sessionId)
                  .then((detail) {
                    if (mounted) {
                      setState(() => _rosterCache[s.sessionId] = detail);
                    }
                  })
                  .catchError((_) {}),
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (attempt < 2 && isTransientBackendError(e)) {
        await pingSmartUmcHealth();
        await Future<void>.delayed(Duration(seconds: (attempt + 1) * 2));
        if (mounted) {
          return _loadOfferingsAndSessions(attempt: attempt + 1);
        }
        return;
      }
      setState(() {
        _error = 'Unable to load assigned course offerings: $e';
        _loading = false;
        _refreshing = false;
      });
    }
  }

  Future<void> _loadSessionsForOffering(
    String offeringId, {
    String? selectSessionId,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sessions = await _attendanceRepo.listSessions(
        courseOfferingId: offeringId,
      );
      if (!mounted) return;

      final others = _allSessions
          .where((s) => s.courseOfferingId != offeringId)
          .toList();
      final merged = [...others, ...sessions]
        ..sort((a, b) => b.classDate.compareTo(a.classDate));

      LecturerSessionSummary? active;
      if (selectSessionId != null &&
          sessions.any((s) => s.sessionId == selectSessionId)) {
        active = sessions.firstWhere((s) => s.sessionId == selectSessionId);
      } else if (sessions.isNotEmpty) {
        active = sessions.first;
      }

      setState(() {
        _allSessions = merged;
        _offeringSessions = sessions;
        _selectedSession = active;
        _busy = false;
      });
      if (active != null) {
        await _loadSessionRoster(active.sessionId);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load attendance sessions: $e';
        _busy = false;
      });
    }
  }

  Future<void> _loadSessionRoster(String sessionId) async {
    final hasCached = _rosterCache.containsKey(sessionId);
    if (!hasCached) {
      setState(() => _busy = true);
    }
    try {
      final detail = await _attendanceRepo.getSessionAttendance(sessionId);
      if (!mounted) return;
      setState(() {
        _rosterCache[sessionId] = detail;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (!hasCached) _error = 'Unable to load student roster: $e';
        _busy = false;
      });
    }
  }

  String _nextDateForWeekday(String weekdayName) {
    const days = {
      'Monday': DateTime.monday,
      'Tuesday': DateTime.tuesday,
      'Wednesday': DateTime.wednesday,
      'Thursday': DateTime.thursday,
      'Friday': DateTime.friday,
      'Saturday': DateTime.saturday,
      'Sunday': DateTime.sunday,
    };
    final target = days[weekdayName] ?? DateTime.tuesday;
    var date = DateTime.now();
    while (date.weekday != target) {
      date = date.add(const Duration(days: 1));
    }
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  Future<void> _createSessionDialog({
    CourseOffering? forOffering,
    bool openQrViewAfter = false,
  }) async {
    final offering = forOffering ?? _selectedOffering;
    if (offering == null || offering.schedule.isEmpty) return;

    var attendanceMode = _defaultRequireLocation ? 'physical' : 'online';
    var qrMode = _defaultDynamicQr ? 'dynamic' : 'static';
    var openImmediately = true;
    var scheduleIndex = 0;
    final dateCtrl = TextEditingController(
      text: _nextDateForWeekday(offering.schedule.first.scheduleDay),
    );

    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: 'Create Attendance Session',
          subtitle:
              'Configure the class slot, attendance mode, and QR rotation policy.',
          icon: LucideIcons.qrCode,
          primaryLabel: 'Create Session',
          maxWidth: 580,
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Weekly Class Slot',
                requiredField: true,
                child: DropdownButtonFormField<int>(
                  initialValue: scheduleIndex,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: [
                    for (var i = 0; i < offering.schedule.length; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          '${offering.schedule[i].scheduleDay} · ${offering.schedule[i].startTime}-${offering.schedule[i].endTime} (${offering.schedule[i].venue})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    final idx = v ?? 0;
                    setLocal(() {
                      scheduleIndex = idx;
                      dateCtrl.text = _nextDateForWeekday(
                        offering.schedule[idx].scheduleDay,
                      );
                    });
                  },
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Class Date (YYYY-MM-DD)',
                requiredField: true,
                child: TextField(
                  controller: dateCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'YYYY-MM-DD',
                    helperText: 'Must match the selected slot weekday.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Attendance Mode',
                  child: DropdownButtonFormField<String>(
                    initialValue: attendanceMode,
                    isExpanded: true,
                    decoration: adminInputDecoration(),
                    items: const [
                      DropdownMenuItem(
                        value: 'physical',
                        child: Text('Physical Class (GPS)'),
                      ),
                      DropdownMenuItem(
                        value: 'online',
                        child: Text('Online Class (No GPS)'),
                      ),
                    ],
                    onChanged: (v) =>
                        setLocal(() => attendanceMode = v ?? 'physical'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'QR Mode',
                  child: DropdownButtonFormField<String>(
                    initialValue: qrMode,
                    isExpanded: true,
                    decoration: adminInputDecoration(),
                    items: const [
                      DropdownMenuItem(
                        value: 'dynamic',
                        child: Text('Dynamic (rotates 60s)'),
                      ),
                      DropdownMenuItem(
                        value: 'static',
                        child: Text('Static (while open)'),
                      ),
                    ],
                    onChanged: (v) => setLocal(() => qrMode = v ?? 'dynamic'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: kPortalInputFill,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kPortalBorder),
                ),
                child: SwitchListTile.adaptive(
                  key: const ValueKey('create-session-open-immediately'),
                  value: openImmediately,
                  activeTrackColor: kLecturerPrimaryBlue,
                  title: const Text(
                    'Open session immediately',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: const Text(
                    'Allow students to scan the QR code right away without an extra click.',
                    style: TextStyle(color: AppColors.slate, fontSize: 12),
                  ),
                  onChanged: (v) => setLocal(() => openImmediately = v),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      if (ok == true) {
        final createdId = await _attendanceRepo.createSession(
          courseOfferingId: offering.id,
          attendanceMode: attendanceMode,
          qrMode: qrMode,
          classDate: dateCtrl.text.trim(),
          scheduleIndex: scheduleIndex,
        );
        if (openImmediately && createdId.isNotEmpty) {
          await _attendanceRepo.openSession(createdId);
        }
        if (!mounted) return;
        final targetIdx = openQrViewAfter ? 4 : 1;
        setState(() {
          _selectedOffering = offering;
          _mountedSections.add(targetIdx);
          _selectedSection = targetIdx;
        });
        _transitionCtrl.forward(from: 0);
        await _loadSessionsForOffering(
          offering.id,
          selectSessionId: createdId.isNotEmpty ? createdId : null,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Failed to create session: $e');
      }
    } finally {
      disposeControllersAfterTransition([dateCtrl]);
    }
  }

  Future<void> _openSelectedSession() async {
    final s = _selectedSession;
    if (s == null) return;
    setState(() => _busy = true);
    try {
      await _attendanceRepo.openSession(s.sessionId);
      await _loadSessionsForOffering(
        s.courseOfferingId,
        selectSessionId: s.sessionId,
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to open session: $e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _closeSelectedSession() async {
    final s = _selectedSession;
    if (s == null) return;
    final confirmed = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Close Attendance Session',
        subtitle:
            'Immediately end scanning for ${s.classDate} (${s.startTime}-${s.endTime}).',
        icon: LucideIcons.circleStop,
        primaryLabel: 'Close Session',
        maxWidth: 480,
        onSubmit: () => Navigator.pop(ctx, true),
        child: const Text(
          'Closing this session early stops any student from scanning the QR code after class ends. Students who have not scanned will be marked as No Scan Recorded, though you can still edit attendance in Student Roster.',
          style: TextStyle(
            color: Color(0xFF334155),
            fontSize: 14,
            height: 1.5,
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _attendanceRepo.closeSession(s.sessionId);
      await _loadSessionsForOffering(
        s.courseOfferingId,
        selectSessionId: s.sessionId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Attendance session closed. Late QR scans are now blocked.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to close session: $e';
          _busy = false;
        });
      }
    }
  }

  Future<void> _setStudentAttendance(String studentUid, bool attended) async {
    final session = _selectedSession;
    if (session == null) return;
    final sid = session.sessionId;
    final previousDetail = _rosterCache[sid];

    setState(() {
      _updatingStudentUids.add(studentUid);
      if (previousDetail != null) {
        final updatedStudents = previousDetail.students.map((s) {
          if (s.studentUid != studentUid) return s;
          return LecturerRosterStudent(
            studentUid: s.studentUid,
            displayName: s.displayName,
            matricNumber: s.matricNumber,
            attendanceSubmissionStatus: attended
                ? 'submitted'
                : 'not_submitted',
            scanAt: attended
                ? (s.scanAt ?? DateTime.now().toUtc().toIso8601String())
                : null,
            displayIndicator: attended
                ? (s.displayIndicator == 'yellow'
                      ? 'yellow'
                      : (session.attendanceMode == 'online' ? null : 'green'))
                : 'red',
            locationEvidence: s.locationEvidence,
            lecturerJudgementStatus: attended
                ? 'marked_present'
                : 'marked_absent',
          );
        }).toList();
        _rosterCache[sid] = LecturerSessionAttendanceDetail(
          sessionId: previousDetail.sessionId,
          status: previousDetail.status,
          attendanceMode: previousDetail.attendanceMode,
          students: updatedStudents,
        );
      }
    });

    try {
      await _attendanceRepo.setStudentAttendance(
        sessionId: sid,
        studentUid: studentUid,
        attended: attended,
      );
      final fresh = await _attendanceRepo.getSessionAttendance(sid);
      if (!mounted) return;
      setState(() {
        _rosterCache[sid] = fresh;
        _updatingStudentUids.remove(studentUid);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (previousDetail != null) _rosterCache[sid] = previousDetail;
        _updatingStudentUids.remove(studentUid);
        _error = 'Unable to update student attendance: $e';
      });
    }
  }

  Future<void> _saveStudentGrade({
    required String studentUid,
    required double totalMark,
    required String status,
  }) async {
    final offering = _selectedOffering;
    if (offering == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await _attendanceRepo.upsertCourseResult(
        courseOfferingId: offering.id,
        studentUid: studentUid,
        totalMark: totalMark,
        status: status,
      );
      if (!mounted) return;
      final current = List<LecturerCourseGrade>.from(
        _courseGradesCache[offering.id] ?? const [],
      );
      final idx = current.indexWhere((g) => g.studentUid == studentUid);
      if (idx >= 0) {
        current[idx] = saved;
      } else {
        current.add(saved);
      }
      setState(() {
        _courseGradesCache[offering.id] = current;
        _busy = false;
      });
      if (mounted) {
        final markStr = totalMark % 1 == 0
            ? totalMark.toInt().toString()
            : totalMark.toStringAsFixed(1);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved $markStr% -> ${saved.grade} (${saved.gradePoint.toStringAsFixed(2)}, ${status == 'published' ? 'Published' : 'Draft'}).',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to save grade: $e';
        _busy = false;
      });
    }
  }

  Future<void> _refreshCourseGradingBundle(String offeringId) async {
    try {
      final bundle = await _attendanceRepo.getCourseGradingBundle(offeringId);
      if (!mounted) return;
      setState(() {
        _courseGradingCache[offeringId] = bundle;
        _courseGradesCache[offeringId] = bundle.results;
      });
    } catch (_) {}
  }

  Future<void> _saveStudentMarkEntry({
    required String studentUid,
    required String markType,
    required double mark,
  }) async {
    final offering = _selectedOffering;
    if (offering == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await _attendanceRepo.upsertMarkEntry(
        courseOfferingId: offering.id,
        studentUid: studentUid,
        markType: markType,
        mark: mark,
      );
      if (!mounted) return;
      final current = List<LecturerCourseGrade>.from(
        _courseGradesCache[offering.id] ?? const [],
      );
      final idx = current.indexWhere((g) => g.studentUid == studentUid);
      if (idx >= 0) {
        current[idx] = saved;
      } else {
        current.add(saved);
      }
      final prevBundle =
          _courseGradingCache[offering.id] ?? const LecturerCourseGradingBundle();
      setState(() {
        _courseGradesCache[offering.id] = current;
        _courseGradingCache[offering.id] = LecturerCourseGradingBundle(
          results: current,
          lockStatus: prevBundle.lockStatus,
          unlockRequests: prevBundle.unlockRequests,
        );
        _busy = false;
      });
      final label = markType == 'carry' ? 'Carry Mark' : 'Exam Mark';
      final maxStr = markType == 'carry' ? '60' : '40';
      final markStr = mark % 1 == 0 ? mark.toInt().toString() : mark.toStringAsFixed(1);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved.isComplete && saved.totalMark != null
                ? 'Saved $label ($markStr/$maxStr) -> Combined ${saved.totalMark!.toStringAsFixed(1)}% (${saved.grade}, Draft).'
                : 'Saved $label ($markStr/$maxStr) as Draft.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to save mark: $e';
        _busy = false;
      });
    }
  }

  Future<void> _requestGradeUnlock({
    required String markType,
    required String reason,
  }) async {
    final offering = _selectedOffering;
    if (offering == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _attendanceRepo.requestGradeUnlock(
        courseOfferingId: offering.id,
        markType: markType,
        reason: reason,
      );
      await _refreshCourseGradingBundle(offering.id);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unlock request submitted to Super Admin for approval.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to submit unlock request: $e';
        _busy = false;
      });
    }
  }

  void _selectOfferingForSection(CourseOffering offering, int targetSection) {
    final sessions = _allSessions
        .where((s) => s.courseOfferingId == offering.id)
        .toList();
    setState(() {
      _selectedOffering = offering;
      _offeringSessions = sessions;
      _selectedSession = sessions.isNotEmpty ? sessions.first : null;
      _mountedSections.add(targetSection);
      _selectedSection = targetSection;
    });
    _transitionCtrl.forward(from: 0);
    if (!_offeringStudentsCache.containsKey(offering.id)) {
      unawaited(
        _attendanceRepo
            .getOfferingStudents(offering.id)
            .then((students) {
              if (mounted) {
                setState(() => _offeringStudentsCache[offering.id] = students);
              }
            })
            .catchError((_) {}),
      );
    }
    if (sessions.isNotEmpty) {
      _loadSessionRoster(sessions.first.sessionId);
    } else {
      _loadSessionsForOffering(offering.id);
    }
  }

  void _openAttendanceForOffering(CourseOffering offering) =>
      _selectOfferingForSection(offering, 1);

  void _openSessionReport(LecturerSessionSummary session) {
    final off = _offerings.where((o) => o.id == session.courseOfferingId);
    final offering = off.isNotEmpty ? off.first : _selectedOffering;
    final sessions = _allSessions
        .where((s) => s.courseOfferingId == session.courseOfferingId)
        .toList();
    setState(() {
      _selectedOffering = offering;
      _offeringSessions = sessions;
      _selectedSession = session;
      _mountedSections.add(1);
      _selectedSection = 1;
    });
    _transitionCtrl.forward(from: 0);
    _loadSessionRoster(session.sessionId);
  }

  @override
  Widget build(BuildContext context) {
    final sectionTitle = _navItems[_selectedSection].$1;
    final lecturerName = widget.user.displayName?.trim().isNotEmpty == true
        ? widget.user.displayName!
        : 'Lecturer';

    return Theme(
      data: AppTheme.webPortal,
      child: Scaffold(
        key: const ValueKey('lecturer-web-app'),
        backgroundColor: kLecturerSurfaceBg,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final showSidebar = constraints.maxWidth >= 900;
            return Row(
              children: [
                if (showSidebar)
                  AnimatedBuilder(
                    animation: _sidebarAnim,
                    builder: (context, _) {
                      final t = _sidebarAnim.value;
                      final width = 260.0 - (260.0 - 74.0) * t;
                      final labelOpacity = (1.0 - t * 2.2).clamp(0.0, 1.0);
                      return _buildSidebar(
                        width: width,
                        labelOpacity: labelOpacity,
                        collapseT: t,
                      );
                    },
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _buildTopBar(sectionTitle, lecturerName, !showSidebar),
                      if (_refreshing)
                        const LinearProgressIndicator(
                          minHeight: 2,
                          color: kLecturerPrimaryBlue,
                          backgroundColor: kLecturerBorder,
                        ),
                      Expanded(
                        child: _buildViewport(),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cachedSection(int i) {
    final cached = _sectionCache[i];
    // Section 7 (Help & Support) manages its own live stream & form state.
    final effectiveVersion = i == 7 ? 0 : _dataVersion;
    if (cached != null && cached.$1 == effectiveVersion) {
      return cached.$2;
    }
    final built = RepaintBoundary(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: _buildSectionContent(i),
          ),
        ),
      ),
    );
    _sectionCache[i] = (effectiveVersion, built);
    return built;
  }

  Widget _buildViewport() {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(64),
          child: CircularProgressIndicator(),
        ),
      );
    }

    return Column(
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kLecturerRedBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: kLecturerRedBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Color(0xFFB91C1C)),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => _error = null),
                        icon: const Icon(LucideIcons.x, size: 16),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: RepaintBoundary(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: _slideAnim,
                child: IndexedStack(
                  index: _selectedSection,
                  children: [
                    for (var i = 0; i < _navItems.length; i++)
                      _mountedSections.contains(i)
                          ? _cachedSection(i)
                          : const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSidebar({
    required double width,
    required double labelOpacity,
    required double collapseT,
  }) {
    return Container(
      width: width,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(right: BorderSide(color: kLecturerBorder)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 14, 18),
            child: Row(
              children: [
                const SmartUmcAppIcon(size: 36, borderRadius: 9),
                if (labelOpacity > 0.01) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Opacity(
                      opacity: labelOpacity,
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SmartUMC',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: TextStyle(
                              color: AppColors.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Lecturer Portal',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: TextStyle(color: AppColors.slate, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: kLecturerBorder),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              children: [
                for (var g = 0; g < _sidebarSections.length; g++) ...[
                  if (g > 0)
                    if (collapseT <= 0.7)
                      const SizedBox(height: 10)
                    else
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Divider(height: 1, color: kLecturerBorder),
                      ),
                  if (collapseT <= 0.7)
                    SizedBox(
                      height: (24.0 * (1.0 - collapseT)).clamp(12.0, 24.0),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                        child: Opacity(
                          opacity: labelOpacity,
                          child: Text(
                            _sidebarSections[g].$1,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ),
                  for (final i in _sidebarSections[g].$2)
                    Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Tooltip(
                      message: _sidebarCollapsed ? _navItems[i].$1 : '',
                      waitDuration: const Duration(milliseconds: 200),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        decoration: BoxDecoration(
                          color: _selectedSection == i
                              ? kLecturerPrimaryBlue
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          child: InkWell(
                            key: ValueKey('lecturer-nav-$i'),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _selectSection(i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _navItems[i].$2,
                                    size: 18,
                                    color: _selectedSection == i
                                        ? AppColors.white
                                        : AppColors.slate,
                                  ),
                                  if (labelOpacity > 0.01) ...[
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Opacity(
                                        opacity: labelOpacity,
                                        child: Text(
                                          _navItems[i].$1,
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.clip,
                                          style: TextStyle(
                                            color: _selectedSection == i
                                                ? AppColors.white
                                                : AppColors.ink,
                                            fontSize: 13,
                                            fontWeight: _selectedSection == i
                                                ? FontWeight.w600
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: kLecturerBorder),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.shieldCheck,
                  size: 18,
                  color: kLecturerPrimaryBlue,
                ),
                if (labelOpacity > 0.01) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Opacity(
                      opacity: labelOpacity,
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lecturer workspace',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: TextStyle(
                              color: AppColors.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Faculty & class access',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            style: TextStyle(color: AppColors.slate, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(String title, String lecturerName, bool compact) {
    final breadcrumb = _selectedSection == 0
        ? 'Dashboard'
        : _selectedSection == 4
        ? 'Dashboard > Attendance > QR Session Details'
        : 'Dashboard > $title';

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 28),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(bottom: BorderSide(color: kLecturerBorder)),
      ),
      child: Row(
        children: [
          if (compact) ...[
            PopupMenuButton<int>(
              tooltip: 'Navigation',
              icon: const Icon(LucideIcons.menu),
              onSelected: _selectSection,
              itemBuilder: (_) => [
                for (var i = 0; i < _navItems.length; i++)
                  PopupMenuItem(value: i, child: Text(_navItems[i].$1)),
              ],
            ),
            const SizedBox(width: 6),
          ] else ...[
            Tooltip(
              message: _sidebarCollapsed ? 'Show sidebar' : 'Minimize sidebar',
              child: Material(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: const ValueKey('lecturer-sidebar-toggle'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: _toggleSidebar,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: kLecturerBorder),
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        _sidebarCollapsed
                            ? LucideIcons.panelLeftOpen
                            : LucideIcons.panelLeftClose,
                        key: ValueKey(_sidebarCollapsed),
                        size: 18,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  breadcrumb,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.slate, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Refresh data',
            onPressed: _loadOfferingsAndSessions,
            icon: const Icon(LucideIcons.refreshCw, size: 20),
          ),
          const SizedBox(width: 8),
          if (!compact) ...[
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  lecturerName,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Text(
                  'Lecturer',
                  style: TextStyle(color: AppColors.slate, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(width: 12),
          ],
          portalSignOutButton(
            key: const ValueKey('lecturer-sign-out'),
            onPressed: () async {
              final confirmed = await showPortalSignOutDialog(context);
              if (confirmed) {
                await widget.authService.logout();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSectionContent(int sectionIndex) {
    final activeDetail = _selectedSession != null
        ? _rosterCache[_selectedSession!.sessionId]
        : null;

    return switch (sectionIndex) {
      0 => LecturerOverviewView(
        user: widget.user,
        offerings: _offerings,
        sessions: _allSessions,
        rosterCache: _rosterCache,
        onOpenProfile: () => _selectSection(6),
        onViewAllCourses: () => _selectSection(3),
        onOpenAttendance: _openAttendanceForOffering,
        onStartQrSession: (off) =>
            _createSessionDialog(forOffering: off, openQrViewAfter: true),
        onOpenSessionReport: _openSessionReport,
      ),
      1 => LecturerAttendanceView(
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        sessions: _offeringSessions,
        selectedSession: _selectedSession,
        attendanceDetail: activeDetail,
        busy: _busy,
        onSelectOffering: _openAttendanceForOffering,
        onSelectSession: (s) {
          setState(() => _selectedSession = s);
          _loadSessionRoster(s.sessionId);
        },
        onOpenSession: _openSelectedSession,
        onCloseSession: _closeSelectedSession,
        onOpenQrDetails: () => _selectSection(4),
        attendanceRepository: _attendanceRepo,
        onSetAttendance: _setStudentAttendance,
        updatingStudentUids: _updatingStudentUids,
      ),
      2 => LecturerStudentRosterView(
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        offeringStudents: _selectedOffering != null
            ? (_offeringStudentsCache[_selectedOffering!.id] ?? const [])
            : const [],
        sessions: _offeringSessions,
        selectedSession: _selectedSession,
        attendanceDetail: activeDetail,
        updatingStudentUids: _updatingStudentUids,
        busy: _busy,
        onSelectOffering: (off) => _selectOfferingForSection(off, 2),
        onSelectSession: (s) {
          setState(() => _selectedSession = s);
          _loadSessionRoster(s.sessionId);
        },
        onSetAttendance: _setStudentAttendance,
      ),
      3 => LecturerCoursesView(
        offerings: _offerings,
        sessions: _allSessions,
        rosterCache: _rosterCache,
        onOpenAttendance: _openAttendanceForOffering,
        onStartQrSession: (off) =>
            _createSessionDialog(forOffering: off, openQrViewAfter: true),
      ),
      4 => LecturerQrSessionDetailsView(
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        sessions: _offeringSessions,
        selectedSession: _selectedSession,
        busy: _busy,
        onBackToDashboard: () => _selectSection(0),
        onSelectOffering: (off) => _selectOfferingForSection(off, 4),
        onSelectSession: (s) {
          setState(() => _selectedSession = s);
          _loadSessionRoster(s.sessionId);
        },
        onOpenSession: _openSelectedSession,
        onCloseSession: _closeSelectedSession,
        attendanceRepository: _attendanceRepo,
        onViewAttendance: () => _selectSection(2),
      ),
      5 => LecturerScheduleView(offerings: _offerings),
      6 => LecturerProfileView(
        user: widget.user,
        offerings: _offerings,
        sessions: _allSessions,
        defaultDynamicQr: _defaultDynamicQr,
        defaultRequireLocation: _defaultRequireLocation,
        onToggleDynamicQr: (v) => setState(() => _defaultDynamicQr = v),
        onToggleRequireLocation: (v) =>
            setState(() => _defaultRequireLocation = v),
      ),
      7 => LecturerSupportView(
        user: widget.user,
        portalRepository: _portalRepo,
      ),
      8 => LecturerGradingView(
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        offeringStudents: _selectedOffering != null
            ? (_offeringStudentsCache[_selectedOffering!.id] ?? const [])
            : const [],
        courseGrades: _selectedOffering != null
            ? (_courseGradesCache[_selectedOffering!.id] ?? const [])
            : const [],
        busy: _busy,
        onSelectOffering: (off) {
          _selectOfferingForSection(off, 8);
          unawaited(_refreshCourseGradingBundle(off.id));
        },
        onSaveGrade: _saveStudentGrade,
        onOpenCarryMarks: () => _selectSection(9),
        onOpenExamMarks: () => _selectSection(10),
      ),
      9 => LecturerMarkEntryView(
        markType: 'carry',
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        offeringStudents: _selectedOffering != null
            ? (_offeringStudentsCache[_selectedOffering!.id] ?? const [])
            : const [],
        courseGrades: _selectedOffering != null
            ? (_courseGradesCache[_selectedOffering!.id] ?? const [])
            : const [],
        lockStatus: _selectedOffering != null
            ? (_courseGradingCache[_selectedOffering!.id]?.lockStatus ??
                  const LecturerGradeLockStatus())
            : const LecturerGradeLockStatus(),
        unlockRequests: _selectedOffering != null
            ? (_courseGradingCache[_selectedOffering!.id]?.unlockRequests ??
                  const [])
            : const [],
        busy: _busy,
        onSelectOffering: (off) {
          _selectOfferingForSection(off, 9);
          unawaited(_refreshCourseGradingBundle(off.id));
        },
        onSaveMark: _saveStudentMarkEntry,
        onRequestUnlock: _requestGradeUnlock,
      ),
      10 => LecturerMarkEntryView(
        markType: 'exam',
        offerings: _offerings,
        selectedOffering: _selectedOffering,
        offeringStudents: _selectedOffering != null
            ? (_offeringStudentsCache[_selectedOffering!.id] ?? const [])
            : const [],
        courseGrades: _selectedOffering != null
            ? (_courseGradesCache[_selectedOffering!.id] ?? const [])
            : const [],
        lockStatus: _selectedOffering != null
            ? (_courseGradingCache[_selectedOffering!.id]?.lockStatus ??
                  const LecturerGradeLockStatus())
            : const LecturerGradeLockStatus(),
        unlockRequests: _selectedOffering != null
            ? (_courseGradingCache[_selectedOffering!.id]?.unlockRequests ??
                  const [])
            : const [],
        busy: _busy,
        onSelectOffering: (off) {
          _selectOfferingForSection(off, 10);
          unawaited(_refreshCourseGradingBundle(off.id));
        },
        onSaveMark: _saveStudentMarkEntry,
        onRequestUnlock: _requestGradeUnlock,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}
