import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/media/web_file_picker.dart';
import 'admin_form_modal.dart';
import 'admin_models.dart';
import 'admin_repository.dart';
import 'admin_student_views.dart';

/// Connected management tables + creation/edit/delete modals for the Admin
/// sidebar modules (Lecturers, Academic Management, Course Registration,
/// Class Scheduling, Bulletins, Academic Calendar, Academic Results).
class AdminPortalSectionView extends StatefulWidget {
  const AdminPortalSectionView({
    required this.sectionIndex,
    required this.repository,
    required this.catalog,
    required this.students,
    required this.lecturers,
    required this.onRefresh,
    this.isSuperAdmin = false,
    super.key,
  });

  final int sectionIndex;
  final AdminRepository repository;
  final AdminPortalCatalog catalog;
  final List<AdminUserRecord> students;
  final List<AdminUserRecord> lecturers;
  final Future<void> Function() onRefresh;
  final bool isSuperAdmin;

  @override
  State<AdminPortalSectionView> createState() => _AdminPortalSectionViewState();
}

class _AdminPortalSectionViewState extends State<AdminPortalSectionView> {
  final _searchCtrl = TextEditingController();
  String _resultsCourseFilter = 'all';
  String _enrollmentsCourseFilter = 'all';
  String _bulletinTypeFilter = 'all';
  String? _selectedGovSemesterId;
  String? _selectedGovOfferingId;
  List<Map<String, dynamic>> _unlockRequests = const [];
  bool _loadingUnlockRequests = false;
  bool _unlockRequestsLoaded = false;
  bool _gradingGovBusy = false;

  AdminRepository get repository => widget.repository;
  AdminPortalCatalog get catalog => widget.catalog;
  List<AdminUserRecord> get students => widget.students;
  List<AdminUserRecord> get lecturers => widget.lecturers;
  Future<void> Function() get onRefresh => widget.onRefresh;

  late Map<String, AdminUserRecord> _studentByUid;
  late Map<String, AdminUserRecord> _lecturerByUid;
  late Map<String, Map<String, dynamic>> _courseById;
  late Map<String, Map<String, dynamic>> _offeringById;

  @override
  void initState() {
    super.initState();
    _rebuildLookupMaps();
    if (widget.isSuperAdmin && widget.sectionIndex == 8) {
      _loadUnlockRequests();
    }
  }

  Future<void> _loadUnlockRequests() async {
    if (_loadingUnlockRequests) return;
    setState(() => _loadingUnlockRequests = true);
    try {
      final list = await repository.listGradeUnlockRequests();
      if (!mounted) return;
      setState(() {
        _unlockRequests = list;
        _unlockRequestsLoaded = true;
        _loadingUnlockRequests = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _unlockRequestsLoaded = true;
        _loadingUnlockRequests = false;
      });
    }
  }

  Future<void> _runGradingGovAction(
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_gradingGovBusy) return;
    setState(() => _gradingGovBusy = true);
    try {
      await action();
      await onRefresh();
      await _loadUnlockRequests();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Action failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _gradingGovBusy = false);
    }
  }

  Future<bool> _confirmGradingAction({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _rebuildLookupMaps() {
    _studentByUid = {for (final s in students) s.uid: s};
    _lecturerByUid = {for (final l in lecturers) l.uid: l};
    _courseById = {
      for (final c in catalog.courses) (c['id'] as String): c,
    };
    _offeringById = {
      for (final o in catalog.offerings) (o['id'] as String): o,
    };
  }

  @override
  void didUpdateWidget(covariant AdminPortalSectionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectionIndex != widget.sectionIndex) {
      _searchCtrl.clear();
      _resultsCourseFilter = 'all';
      _enrollmentsCourseFilter = 'all';
      _bulletinTypeFilter = 'all';
    }
    if (!identical(oldWidget.students, widget.students) ||
        !identical(oldWidget.lecturers, widget.lecturers) ||
        !identical(oldWidget.catalog, widget.catalog)) {
      _rebuildLookupMaps();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _query => _searchCtrl.text.trim().toLowerCase();

  String _studentPrimaryLabel(String? uid) {
    if (uid == null || uid.isEmpty) return '-';
    final stu = _studentByUid[uid];
    if (stu == null) return uid;
    return stu.displayName;
  }

  String? _studentMatricLabel(String? uid) {
    if (uid == null || uid.isEmpty) return null;
    final stu = _studentByUid[uid];
    final matric = stu?.matricNumber;
    if (matric == null || matric.isEmpty) return null;
    return matric.toUpperCase();
  }

  String _courseReadableLabel(String? courseId) {
    if (courseId == null || courseId.isEmpty) return '-';
    final c = _courseById[courseId];
    if (c == null) return courseId;
    final code = c['courseCode'] as String?;
    final name = (c['courseName'] as String?) ?? courseId;
    return code != null && code.isNotEmpty ? '$code · $name' : name;
  }

  String _offeringReadableLabel(String? offeringId) {
    if (offeringId == null || offeringId.isEmpty) return '-';
    final o = _offeringById[offeringId];
    if (o == null) return offeringId;
    final courseLabel = _courseReadableLabel(o['courseId'] as String?);
    final group = (o['groupId'] as String?) ?? '';
    return group.isNotEmpty ? '$courseLabel ($group)' : courseLabel;
  }

  String _lecturerReadableLabel(Map<String, dynamic> offering) {
    final savedName = offering['lecturerName'] as String?;
    if (savedName != null && savedName.trim().isNotEmpty) return savedName;
    final uid = offering['lecturerUid'] as String?;
    if (uid == null || uid.isEmpty) return '-';
    return _lecturerByUid[uid]?.displayName ?? uid;
  }

  Widget _studentCell(String? studentUid) {
    final name = _studentPrimaryLabel(studentUid);
    final matric = _studentMatricLabel(studentUid);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: const TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        if (matric != null)
          Text(
            matric,
            style: const TextStyle(color: AppColors.slate, fontSize: 11.5),
          ),
      ],
    );
  }

  Widget _searchBar(String hint) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: adminSurfaceCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: TextField(
          controller: _searchCtrl,
          decoration: adminInputDecoration(
            hintText: hint,
            prefixIcon: const Icon(LucideIcons.search, size: 20),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () => setState(_searchCtrl.clear),
                    icon: const Icon(LucideIcons.x, size: 18),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteRecord({
    required BuildContext context,
    required String entityType,
    required String recordId,
    required String displayLabel,
  }) async {
    final confirmed = await showPortalDeleteDialog(
      context: context,
      title: 'Delete Record',
      itemLabel: displayLabel,
      message:
          'This permanently deletes "$displayLabel" and saves an activity log entry. Records linked to active enrollments are protected automatically.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await repository.deletePortalRecord(
        entityType: entityType,
        recordId: recordId,
      );
      await onRefresh();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted "$displayLabel".')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to delete: $e')),
      );
    }
  }

  Future<void> _openResetLecturerPasswordDialog(
    BuildContext context,
    AdminUserRecord lecturer,
  ) async {
    final pwCtrl = TextEditingController();
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Reset Lecturer Password',
        subtitle:
            'Set a new password for ${lecturer.displayName} (${lecturer.staffId ?? lecturer.email}).',
        icon: LucideIcons.keySquare,
        primaryLabel: 'Reset Password',
        maxWidth: 500,
        onSubmit: () => Navigator.pop(ctx, true),
        child: AdminLabeledField(
          label: 'New Password',
          requiredField: true,
          child: TextField(
            controller: pwCtrl,
            decoration: adminInputDecoration(
              hintText: 'Minimum 8 characters',
            ),
          ),
        ),
      ),
    );
    try {
      if (ok == true && pwCtrl.text.trim().length >= 8) {
        await repository.resetUserPassword(
          targetUid: lecturer.uid,
          newPassword: pwCtrl.text,
        );
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Password reset for ${lecturer.displayName}.'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset password: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([pwCtrl]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (widget.sectionIndex) {
      2 => _buildLecturers(context),
      3 => _buildCourses(context),
      4 => _buildEnrollments(context),
      5 => _buildResults(context),
      6 => _buildScheduling(context),
      7 => _buildBulletins(context),
      8 => _buildCalendar(context),
      _ => const SizedBox.shrink(),
    };
  }

  Widget _sectionHeader({
    required String title,
    required String subtitle,
    String? ctaLabel,
    VoidCallback? onCta,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(color: AppColors.slate, fontSize: 14),
              ),
            ],
          ),
        ),
        if (ctaLabel != null && onCta != null) ...[
          const SizedBox(width: 16),
          FilledButton(
            onPressed: onCta,
            style: adminPrimaryButtonStyle(),
            child: Text(ctaLabel),
          ),
        ],
      ],
    );
  }

  Widget _buildLecturers(BuildContext context) {
    final filtered = _query.isEmpty
        ? lecturers
        : lecturers.where((l) {
            final hay = [
              l.displayName,
              l.staffId,
              l.department,
              l.email,
            ].whereType<String>().join(' ').toLowerCase();
            return hay.contains(_query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Lecturer Management',
          subtitle:
              'Manage faculty profiles, department assignments, and teaching accounts.',
          ctaLabel: '+ Add New Lecturer',
          onCta: () => _openAddLecturerDialog(context),
        ),
        const SizedBox(height: 20),
        _searchBar('Search lecturers by name, staff ID, or department...'),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No lecturers found matching your search.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Lecturer Name')),
                    DataColumn(label: Text('Staff ID')),
                    DataColumn(label: Text('Department')),
                    DataColumn(label: Text('Login Email')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((l) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            l.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text(l.staffId ?? '-')),
                        DataCell(Text(l.department ?? '-')),
                        DataCell(Text(l.email)),
                        DataCell(adminStatusBadge(l.status)),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openEditLecturerDialog(context, l),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildCourses(BuildContext context) {
    final filtered = _query.isEmpty
        ? catalog.courses
        : catalog.courses.where((c) {
            final hay = [
              c['courseCode'],
              c['courseName'],
              c['programme'],
            ].whereType<String>().join(' ').toLowerCase();
            return hay.contains(_query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Academic Management',
          subtitle: 'Configure DIT programmes and the course catalogue.',
          ctaLabel: '+ Add Course',
          onCta: () => _openAddCourseDialog(context),
        ),
        const SizedBox(height: 20),
        _searchBar('Search courses by code or course name...'),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No courses found in catalogue.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Code')),
                    DataColumn(label: Text('Course Name')),
                    DataColumn(label: Text('Credits')),
                    DataColumn(label: Text('Programme')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((c) {
                    final id = c['id'] as String;
                    final code = (c['courseCode'] as String?) ?? id;
                    final name = (c['courseName'] as String?) ?? id;
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            code,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        DataCell(Text(name)),
                        DataCell(Text('${c['creditHours'] ?? '-'}')),
                        DataCell(Text((c['programme'] as String?) ?? 'DIT')),
                        DataCell(
                          adminStatusBadge((c['status'] as String?) ?? 'active'),
                        ),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openAddCourseDialog(context, existing: c),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildEnrollments(BuildContext context) {
    final courseOptions = <PortalDropdownOption<String>>[
      const PortalDropdownOption(value: 'all', label: 'All Courses'),
      for (final c in catalog.courses)
        PortalDropdownOption(
          value: (c['id'] as String?) ?? '',
          label: _courseReadableLabel(c['id'] as String?),
        ),
    ];
    final validCourseIds = courseOptions.map((o) => o.value).toSet();
    final activeCourseFilter = validCourseIds.contains(_enrollmentsCourseFilter)
        ? _enrollmentsCourseFilter
        : 'all';

    final filtered = catalog.enrollments.where((e) {
      final offId = e['courseOfferingId'] as String?;
      final courseId =
          (e['courseId'] as String?) ??
          (_offeringById[offId]?['courseId'] as String?);
      if (activeCourseFilter != 'all' && courseId != activeCourseFilter) {
        return false;
      }
      if (_query.isEmpty) return true;
      final uid = e['studentUid'] as String?;
      final hay = [
        _studentPrimaryLabel(uid),
        _studentMatricLabel(uid),
        _offeringReadableLabel(offId),
        e['semesterId'],
        e['status'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(_query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Course Registration',
          subtitle:
              'Assign student course enrollments and review registration statuses.',
          ctaLabel: '+ New Enrollment',
          onCta: () => _openAssignEnrollmentDialog(context),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: adminSurfaceCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText:
                          'Search enrollments by student name, matric no, or course...',
                      prefixIcon: const Icon(LucideIcons.search, size: 19),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 17),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: PortalDropdownField<String>(
                    key: const ValueKey('admin-enrollments-course-filter'),
                    value: activeCourseFilter,
                    options: courseOptions,
                    onChanged: (v) =>
                        setState(() => _enrollmentsCourseFilter = v ?? 'all'),
                  ),
                ),
              ],
            ),
          ),
        ),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No course enrollments match your search.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Student')),
                    DataColumn(label: Text('Course & Group')),
                    DataColumn(label: Text('Semester')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Action')),
                  ],
                  rows: filtered.map((e) {
                    final status = (e['status'] as String?) ?? 'enrolled';
                    return DataRow(
                      cells: [
                        DataCell(_studentCell(e['studentUid'] as String?)),
                        DataCell(
                          Text(
                            _offeringReadableLabel(
                              e['courseOfferingId'] as String?,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w500),
                          ),
                        ),
                        DataCell(Text((e['semesterId'] as String?) ?? '-')),
                        DataCell(adminStatusBadge(status)),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openEditEnrollmentDialog(context, e),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildScheduling(BuildContext context) {
    final filtered = _query.isEmpty
        ? catalog.offerings
        : catalog.offerings.where((o) {
            final hay = [
              _courseReadableLabel(o['courseId'] as String?),
              _lecturerReadableLabel(o),
              o['groupId'],
              o['venue'],
            ].whereType<String>().join(' ').toLowerCase();
            return hay.contains(_query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Class Scheduling',
          subtitle:
              'Manage weekly timetables, assigned lecturers, and lecture venues.',
          ctaLabel: '+ Add Class Slot',
          onCta: () => _openAddOfferingDialog(context),
        ),
        const SizedBox(height: 20),
        _searchBar('Search class slots by course, lecturer, group, or venue...'),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No class offerings scheduled yet.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Course')),
                    DataColumn(label: Text('Group')),
                    DataColumn(label: Text('Lecturer')),
                    DataColumn(label: Text('Weekly Schedule')),
                    DataColumn(label: Text('Venue')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((o) {
                    final sched =
                        o['schedule'] is List &&
                            (o['schedule'] as List).isNotEmpty
                        ? Map<String, dynamic>.from(
                            (o['schedule'] as List).first as Map,
                          )
                        : <String, dynamic>{};
                    final courseLabel = _courseReadableLabel(
                      o['courseId'] as String?,
                    );
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            courseLabel,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text((o['groupId'] as String?) ?? '-')),
                        DataCell(Text(_lecturerReadableLabel(o))),
                        DataCell(
                          Text(
                            '${sched['scheduleDay'] ?? '-'} · ${sched['startTime'] ?? ''}-${sched['endTime'] ?? ''}',
                          ),
                        ),
                        DataCell(
                          Text(
                            (sched['venue'] as String?) ??
                                (o['venue'] as String?) ??
                                '-',
                          ),
                        ),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openAddOfferingDialog(context, existing: o),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildBulletins(BuildContext context) {
    final filtered = catalog.bulletins.where((b) {
      final cat = ((b['category'] as String?) ?? 'university').toLowerCase();
      if (_bulletinTypeFilter == 'club' && cat != 'club') {
        return false;
      }
      if (_bulletinTypeFilter == 'university' && cat == 'club') {
        return false;
      }
      if (_query.isEmpty) return true;
      final hay = [
        b['title'],
        b['authorLabel'],
        b['category'],
        b['status'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(_query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Bulletin Management',
          subtitle:
              'Create and publish university or club announcements with optional PDF/JPEG documents (max 3 MB).',
          ctaLabel: '+ New Announcement',
          onCta: () => _openBulletinDialog(context),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: adminSurfaceCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText:
                          'Search announcements by title, organizer, or category...',
                      prefixIcon: const Icon(LucideIcons.search, size: 19),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 17),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: PortalDropdownField<String>(
                    key: const ValueKey('admin-bulletins-type-filter'),
                    value: _bulletinTypeFilter,
                    options: const [
                      PortalDropdownOption(
                        value: 'all',
                        label: 'All Bulletins',
                      ),
                      PortalDropdownOption(
                        value: 'university',
                        label: 'University Bulletins',
                      ),
                      PortalDropdownOption(
                        value: 'club',
                        label: 'Club Bulletins',
                      ),
                    ],
                    onChanged: (v) =>
                        setState(() => _bulletinTypeFilter = v ?? 'all'),
                  ),
                ),
              ],
            ),
          ),
        ),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No announcements found.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Title')),
                    DataColumn(label: Text('Organizer')),
                    DataColumn(label: Text('Category')),
                    DataColumn(label: Text('Attachment')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Publish Date')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((b) {
                    final title = (b['title'] as String?) ?? '-';
                    final attachName = b['attachmentName'] as String?;
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text((b['authorLabel'] as String?) ?? '-')),
                        DataCell(Text((b['category'] as String?) ?? '-')),
                        DataCell(
                          Text(
                            attachName != null && attachName.isNotEmpty
                                ? attachName
                                : '-',
                            style: TextStyle(
                              color: attachName != null
                                  ? kAdminPrimaryBlue
                                  : AppColors.slate,
                              fontWeight: attachName != null
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                        DataCell(
                          adminStatusBadge((b['status'] as String?) ?? 'draft'),
                        ),
                        DataCell(Text((b['publishDate'] as String?) ?? '-')),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openBulletinDialog(context, existing: b),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildCalendar(BuildContext context) {
    final filtered = _query.isEmpty
        ? catalog.calendarEvents
        : catalog.calendarEvents.where((e) {
            final hay = [
              e['title'],
              e['eventType'],
              e['startDate'],
              e['endDate'],
            ].whereType<String>().join(' ').toLowerCase();
            return hay.contains(_query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Academic Calendar',
          subtitle:
              'Maintain semester dates, examination periods, and university holidays.',
          ctaLabel: '+ Add Event',
          onCta: () => _openAddCalendarDialog(context),
        ),
        const SizedBox(height: 20),
        _searchBar('Search calendar events by title, type, or date...'),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No academic calendar events found.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Event')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Start Date')),
                    DataColumn(label: Text('End Date')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filtered.map((e) {
                    final title = (e['title'] as String?) ?? '-';
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text((e['eventType'] as String?) ?? '-')),
                        DataCell(Text((e['startDate'] as String?) ?? '-')),
                        DataCell(Text((e['endDate'] as String?) ?? '-')),
                        DataCell(
                          adminStatusBadge((e['status'] as String?) ?? 'draft'),
                        ),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () =>
                                _openAddCalendarDialog(context, existing: e),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context) {
    final courseOptions = <PortalDropdownOption<String>>[
      const PortalDropdownOption(value: 'all', label: 'All Courses'),
      for (final c in catalog.courses)
        PortalDropdownOption(
          value: (c['id'] as String?) ?? '',
          label: _courseReadableLabel(c['id'] as String?),
        ),
    ];
    final validCourseIds = courseOptions.map((o) => o.value).toSet();
    final activeCourseFilter = validCourseIds.contains(_resultsCourseFilter)
        ? _resultsCourseFilter
        : 'all';

    final filtered = catalog.academicResults.where((r) {
      if (activeCourseFilter != 'all' &&
          (r['courseId'] as String?) != activeCourseFilter) {
        return false;
      }
      if (_query.isEmpty) return true;
      final uid = r['studentUid'] as String?;
      final hay = [
        _studentPrimaryLabel(uid),
        _studentMatricLabel(uid),
        r['courseCode'],
        r['courseName'],
        r['semesterId'],
        r['grade'],
        r['gradedByName'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(_query);
    }).toList();

    if (widget.isSuperAdmin && !_unlockRequestsLoaded && !_loadingUnlockRequests) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadUnlockRequests();
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: 'Academic Results',
          subtitle: widget.isSuperAdmin
              ? 'Control Carry (60%) & Exam (40%) mark locks, review lecturer unlock requests, and push completed grades to the Student App.'
              : 'Read-only overview of course grades submitted by assigned lecturers.',
        ),
        const SizedBox(height: 20),
        if (widget.isSuperAdmin) ...[
          _buildSuperAdminGradingGovernance(),
          const SizedBox(height: 18),
        ],
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: adminSurfaceCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText:
                          'Search results by student name, matric no, or course...',
                      prefixIcon: const Icon(LucideIcons.search, size: 19),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 17),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 300,
                  child: PortalDropdownField<String>(
                    key: const ValueKey('admin-results-course-filter'),
                    value: activeCourseFilter,
                    options: courseOptions,
                    onChanged: (v) =>
                        setState(() => _resultsCourseFilter = v ?? 'all'),
                  ),
                ),
              ],
            ),
          ),
        ),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No grades have been submitted yet. Lecturers will record grades once coursework and assessments are marked.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Student')),
                    DataColumn(label: Text('Course')),
                    DataColumn(label: Text('Semester')),
                    DataColumn(label: Text('Carry (/60)')),
                    DataColumn(label: Text('Exam (/40)')),
                    DataColumn(label: Text('Total')),
                    DataColumn(label: Text('Grade')),
                    DataColumn(label: Text('GPA')),
                    DataColumn(label: Text('Graded By')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: filtered.map((r) {
                    final courseLabel =
                        (r['courseCode'] as String?) != null &&
                            (r['courseName'] as String?) != null
                        ? '${r['courseCode']} · ${r['courseName']}'
                        : (r['courseName'] as String?) ??
                              _courseReadableLabel(r['courseId'] as String?);
                    final rawCarry = (r['carryMark'] as num?)?.toDouble();
                    final rawExam = (r['examMark'] as num?)?.toDouble();
                    final rawMark = (r['totalMark'] as num?)?.toDouble();
                    final isComplete = r['isComplete'] is bool
                        ? r['isComplete'] as bool
                        : (rawCarry != null && rawExam != null) ||
                            (rawCarry == null &&
                                rawExam == null &&
                                rawMark != null);
                    String fmtPart(double? v) => v == null
                        ? '—'
                        : (v % 1 == 0
                              ? v.toInt().toString()
                              : v.toStringAsFixed(1));
                    final markLabel = !isComplete || rawMark == null
                        ? 'Pending'
                        : rawMark % 1 == 0
                        ? '${rawMark.toInt()}%'
                        : '${rawMark.toStringAsFixed(1)}%';
                    final gp = (r['gradePoint'] as num?)?.toDouble();
                    final gradedBy =
                        (r['gradedByName'] as String?)?.trim().isNotEmpty ==
                            true
                        ? r['gradedByName'] as String
                        : 'Assigned Lecturer';
                    final statusLabel = !isComplete
                        ? 'pending'
                        : ((r['status'] as String?) ?? 'draft');
                    return DataRow(
                      cells: [
                        DataCell(_studentCell(r['studentUid'] as String?)),
                        DataCell(Text(courseLabel)),
                        DataCell(Text((r['semesterId'] as String?) ?? '-')),
                        DataCell(Text(fmtPart(rawCarry))),
                        DataCell(Text(fmtPart(rawExam))),
                        DataCell(
                          Text(
                            markLabel,
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            isComplete ? ((r['grade'] as String?) ?? '-') : '—',
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            isComplete && gp != null
                                ? gp.toStringAsFixed(2)
                                : '—',
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w500,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            gradedBy,
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        DataCell(adminStatusBadge(statusLabel)),
                      ],
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }

  Widget _buildSuperAdminGradingGovernance() {
    final semesters = catalog.semesters;
    final activeSem = semesters.isEmpty
        ? null
        : semesters.firstWhere(
            (s) => s['id'] == _selectedGovSemesterId,
            orElse: () => semesters.firstWhere(
              (s) => s['status'] == 'active',
              orElse: () => semesters.first,
            ),
          );
    final semId = activeSem?['id'] as String?;
    final semCarryLocked = activeSem?['carryMarkLocked'] == true;
    final semExamLocked = activeSem?['examMarkLocked'] == true;

    final offerings = catalog.offerings;
    final activeOff = offerings.isEmpty
        ? null
        : offerings.firstWhere(
            (o) => o['id'] == _selectedGovOfferingId,
            orElse: () => offerings.first,
          );
    final offId = activeOff?['id'] as String?;
    final offCarryOverride = activeOff?['carryMarkLockedOverride'] is bool
        ? activeOff!['carryMarkLockedOverride'] as bool
        : null;
    final offExamOverride = activeOff?['examMarkLockedOverride'] is bool
        ? activeOff!['examMarkLockedOverride'] as bool
        : null;
    final offSem = activeOff == null
        ? null
        : semesters.where((s) => s['id'] == activeOff['semesterId']).firstOrNull;
    final effCarryLocked =
        offCarryOverride ?? (offSem?['carryMarkLocked'] == true);
    final effExamLocked =
        offExamOverride ?? (offSem?['examMarkLocked'] == true);

    final pendingRequests = _unlockRequests
        .where((r) => r['status'] == 'pending')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Global Semester Master Locks & Bulk Push
        adminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.shieldCheck,
                    size: 18,
                    color: Color(0xFF1A6EBF),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Semester Grading Locks & Student App Release',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  if (semId != null)
                    SizedBox(
                      width: 260,
                      child: PortalDropdownField<String>(
                        key: const ValueKey('superadmin-gov-semester-select'),
                        value: semId,
                        options: [
                          for (final s in semesters)
                            PortalDropdownOption(
                              value: (s['id'] as String?) ?? '',
                              label:
                                  (s['displayName'] as String?) ??
                                  (s['id'] as String?) ??
                                  '',
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedGovSemesterId = v),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (semId != null)
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _lockToggleChip(
                      key: const ValueKey('superadmin-sem-carry-lock-toggle'),
                      label: 'Carry Marks (60%)',
                      locked: semCarryLocked,
                      busy: _gradingGovBusy,
                      onToggle: () => _runGradingGovAction(
                        () => repository.setGradeLockConfig(
                          scope: 'semester',
                          targetId: semId,
                          markType: 'carry',
                          locked: !semCarryLocked,
                        ),
                        successMessage:
                            '${!semCarryLocked ? 'Locked' : 'Unlocked'} Carry Marks (60%) for $semId.',
                      ),
                    ),
                    _lockToggleChip(
                      key: const ValueKey('superadmin-sem-exam-lock-toggle'),
                      label: 'Exam Marks (40%)',
                      locked: semExamLocked,
                      busy: _gradingGovBusy,
                      onToggle: () => _runGradingGovAction(
                        () => repository.setGradeLockConfig(
                          scope: 'semester',
                          targetId: semId,
                          markType: 'exam',
                          locked: !semExamLocked,
                        ),
                        successMessage:
                            '${!semExamLocked ? 'Locked' : 'Unlocked'} Exam Marks (40%) for $semId.',
                      ),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('superadmin-publish-semester-btn'),
                      onPressed: _gradingGovBusy
                          ? null
                          : () async {
                              final confirmed = await _confirmGradingAction(
                                title: 'Push Semester Grades to Student App?',
                                message:
                                    'All completed (Carry + Exam) Draft grades in $semId will become visible in the Student App. Incomplete Pending records will be skipped.',
                                confirmLabel: 'Push Grades',
                              );
                              if (!confirmed) return;
                              await _runGradingGovAction(
                                () async {
                                  await repository.publishAcademicResults(
                                    scope: 'semester',
                                    targetId: semId,
                                    action: 'publish',
                                  );
                                },
                                successMessage:
                                    'Pushed completed semester grades for $semId to the Student App.',
                              );
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF1A6EBF),
                        minimumSize: const Size(0, 40),
                      ),
                      icon: const Icon(LucideIcons.send, size: 15),
                      label: const Text('Push Semester to Student App'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('superadmin-unpublish-semester-btn'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _gradingGovBusy
                          ? null
                          : () async {
                              final confirmed = await _confirmGradingAction(
                                title: 'Unpublish Semester Grades?',
                                message:
                                    'Published grades in $semId will revert to Draft and be hidden from the Student App until pushed again.',
                                confirmLabel: 'Unpublish',
                              );
                              if (!confirmed) return;
                              await _runGradingGovAction(
                                () async {
                                  await repository.publishAcademicResults(
                                    scope: 'semester',
                                    targetId: semId,
                                    action: 'unpublish',
                                  );
                                },
                                successMessage:
                                    'Reverted published grades for $semId back to Draft.',
                              );
                            },
                      icon: const Icon(LucideIcons.eyeOff, size: 15),
                      label: const Text('Unpublish Semester'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // 2. Per-Course Offering Overrides & Offering Publish
        if (offId != null)
          adminSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Course Offering Override & Release',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(
                      width: 340,
                      child: PortalDropdownField<String>(
                        key: const ValueKey('superadmin-gov-offering-select'),
                        value: offId,
                        options: [
                          for (final o in offerings)
                            PortalDropdownOption(
                              value: (o['id'] as String?) ?? '',
                              label:
                                  '${_courseReadableLabel(o['courseId'] as String?)} (${o['groupId'] ?? ''})',
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedGovOfferingId = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _lockToggleChip(
                      key: const ValueKey('superadmin-off-carry-lock-toggle'),
                      label:
                          'Carry (${offCarryOverride == null ? 'Inherited' : 'Override'})',
                      locked: effCarryLocked,
                      busy: _gradingGovBusy,
                      onToggle: () => _runGradingGovAction(
                        () => repository.setGradeLockConfig(
                          scope: 'offering',
                          targetId: offId,
                          markType: 'carry',
                          locked: !effCarryLocked,
                        ),
                        successMessage:
                            '${!effCarryLocked ? 'Locked' : 'Unlocked'} Carry Marks for $offId.',
                      ),
                    ),
                    _lockToggleChip(
                      key: const ValueKey('superadmin-off-exam-lock-toggle'),
                      label:
                          'Exam (${offExamOverride == null ? 'Inherited' : 'Override'})',
                      locked: effExamLocked,
                      busy: _gradingGovBusy,
                      onToggle: () => _runGradingGovAction(
                        () => repository.setGradeLockConfig(
                          scope: 'offering',
                          targetId: offId,
                          markType: 'exam',
                          locked: !effExamLocked,
                        ),
                        successMessage:
                            '${!effExamLocked ? 'Locked' : 'Unlocked'} Exam Marks for $offId.',
                      ),
                    ),
                    FilledButton.tonalIcon(
                      key: const ValueKey('superadmin-publish-offering-btn'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _gradingGovBusy
                          ? null
                          : () async {
                              final confirmed = await _confirmGradingAction(
                                title: 'Push Course Grades to Student App?',
                                message:
                                    'Completed Draft grades for this course offering will be published to the Student App.',
                                confirmLabel: 'Push Course Grades',
                              );
                              if (!confirmed) return;
                              await _runGradingGovAction(
                                () async {
                                  await repository.publishAcademicResults(
                                    scope: 'offering',
                                    targetId: offId,
                                    action: 'publish',
                                  );
                                },
                                successMessage:
                                    'Pushed completed course grades to the Student App.',
                              );
                            },
                      icon: const Icon(LucideIcons.send, size: 14),
                      label: const Text('Push Course Grades'),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('superadmin-unpublish-offering-btn'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                      ),
                      onPressed: _gradingGovBusy
                          ? null
                          : () async {
                              final confirmed = await _confirmGradingAction(
                                title: 'Unpublish Course Grades?',
                                message:
                                    'Published grades for this course offering will revert to Draft.',
                                confirmLabel: 'Unpublish',
                              );
                              if (!confirmed) return;
                              await _runGradingGovAction(
                                () async {
                                  await repository.publishAcademicResults(
                                    scope: 'offering',
                                    targetId: offId,
                                    action: 'unpublish',
                                  );
                                },
                                successMessage:
                                    'Unpublished course grades back to Draft.',
                              );
                            },
                      icon: const Icon(LucideIcons.eyeOff, size: 14),
                      label: const Text('Unpublish Course'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        // 3. Lecturer Unlock Request Queue
        adminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.lockOpen,
                    size: 17,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Lecturer Unlock Requests (${pendingRequests.length} pending)',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh unlock requests',
                    onPressed: _loadingUnlockRequests
                        ? null
                        : _loadUnlockRequests,
                    icon: const Icon(LucideIcons.refreshCw, size: 16),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_unlockRequests.isEmpty)
                const Text(
                  'No lecturer unlock requests yet.',
                  style: TextStyle(color: AppColors.slate, fontSize: 13),
                )
              else
                Column(
                  children: _unlockRequests.take(10).map((req) {
                    final reqId = (req['id'] as String?) ?? '';
                    final status = (req['status'] as String?) ?? 'pending';
                    final isPending = status == 'pending';
                    final markLabel = req['markType'] == 'exam'
                        ? 'Exam (40%)'
                        : 'Carry (60%)';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${req['lecturerName'] ?? 'Lecturer'} · ${req['courseCode'] ?? req['courseId'] ?? ''} (${req['groupId'] ?? ''}) · $markLabel',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                (req['reason'] as String?) ?? '',
                                style: const TextStyle(
                                  color: AppColors.slate,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              adminStatusBadge(status),
                              if (isPending) ...[
                                const SizedBox(width: 8),
                                FilledButton(
                                  key: ValueKey('approve-unlock-$reqId'),
                                  onPressed: _gradingGovBusy
                                      ? null
                                      : () => _runGradingGovAction(
                                          () => repository
                                              .resolveGradeUnlockRequest(
                                                requestId: reqId,
                                                decision: 'approved',
                                              ),
                                          successMessage:
                                              'Approved unlock request and unlocked $markLabel.',
                                        ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF059669),
                                    minimumSize: const Size(0, 36),
                                  ),
                                  child: const Text('Approve'),
                                ),
                                const SizedBox(width: 6),
                                OutlinedButton(
                                  key: ValueKey('reject-unlock-$reqId'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 36),
                                  ),
                                  onPressed: _gradingGovBusy
                                      ? null
                                      : () => _runGradingGovAction(
                                          () => repository
                                              .resolveGradeUnlockRequest(
                                                requestId: reqId,
                                                decision: 'rejected',
                                              ),
                                          successMessage:
                                              'Rejected unlock request.',
                                        ),
                                  child: const Text('Reject'),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _lockToggleChip({
    required Key key,
    required String label,
    required bool locked,
    required bool busy,
    required VoidCallback onToggle,
  }) {
    return OutlinedButton.icon(
      key: key,
      onPressed: busy ? null : onToggle,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        backgroundColor: locked
            ? const Color(0xFFFEF2F2)
            : const Color(0xFFF0FDF4),
        foregroundColor: locked
            ? const Color(0xFF991B1B)
            : const Color(0xFF166534),
        side: BorderSide(
          color: locked ? const Color(0xFFFECACA) : const Color(0xFFBBF7D0),
        ),
      ),
      icon: Icon(locked ? LucideIcons.lock : LucideIcons.lockOpen, size: 14),
      label: Text('$label: ${locked ? 'Locked' : 'Unlocked'}'),
    );
  }

  Future<void> _openEditLecturerDialog(
    BuildContext context,
    AdminUserRecord lecturer,
  ) async {
    final nameCtrl = TextEditingController(text: lecturer.displayName);
    final deptCtrl = TextEditingController(
      text: lecturer.department ?? 'Information Technology',
    );
    final emailCtrl = TextEditingController(
      text: lecturer.contactEmail ?? lecturer.email,
    );
    const validStatuses = ['active', 'on_leave', 'inactive'];
    final initialStatus = validStatuses.contains(lecturer.status)
        ? lecturer.status
        : 'active';
    var employmentStatus = initialStatus;

    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: 'Edit Lecturer',
          subtitle:
              'Staff ID: ${lecturer.staffId ?? lecturer.uid} · Updates sync automatically with class timetables.',
          icon: LucideIcons.graduationCap,
          primaryLabel: 'Save Changes',
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Full Name',
                requiredField: true,
                child: TextField(
                  controller: nameCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Dr. Ummu Salmah binti Mohamad Hussin',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Department',
                  child: TextField(
                    controller: deptCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'e.g. Information Technology',
                    ),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Employment Status',
                  child: PortalDropdownField<String>(
                    value: employmentStatus,
                    options: const [
                      PortalDropdownOption(value: 'active', label: 'Active'),
                      PortalDropdownOption(
                        value: 'on_leave',
                        label: 'On Leave',
                      ),
                      PortalDropdownOption(
                        value: 'inactive',
                        label: 'Inactive',
                      ),
                    ],
                    onChanged: (v) => setLocal(
                      () => employmentStatus = v ?? employmentStatus,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Campus / Contact Email',
                child: TextField(
                  controller: emailCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. l001@staff.usas',
                  ),
                ),
              ),
              const SizedBox(height: 20),
              AdminDangerZoneSection(
                title: 'Account Actions',
                subtitle:
                    'Manage lecturer sign-in credentials or portal account status.',
                actions: [
                  portalActionButton(
                    label: 'Reset Password',
                    icon: LucideIcons.keyRound,
                    onPressed: () {
                      Navigator.pop(ctx, false);
                      _openResetLecturerPasswordDialog(context, lecturer);
                    },
                  ),
                  portalActionButton(
                    label: lecturer.status == 'active'
                        ? 'Deactivate Account'
                        : 'Activate Account',
                    icon: lecturer.status == 'active'
                        ? LucideIcons.userX
                        : LucideIcons.userCheck,
                    tone: lecturer.status == 'active'
                        ? PortalActionTone.danger
                        : PortalActionTone.success,
                    onPressed: () async {
                      Navigator.pop(ctx, false);
                      await _toggleLecturerStatus(context, lecturer);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    try {
      if (ok == true) {
        await repository.updateLecturerProfile({
          'lecturerUid': lecturer.uid,
          'displayName': nameCtrl.text.trim(),
          'department': deptCtrl.text.trim(),
          'contactEmail': emailCtrl.text.trim(),
          'employmentStatus': employmentStatus,
        });
        await onRefresh();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Updated lecturer "${nameCtrl.text.trim()}".'),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to update lecturer: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([nameCtrl, deptCtrl, emailCtrl]);
    }
  }

  Future<void> _toggleLecturerStatus(
    BuildContext context,
    AdminUserRecord lecturer,
  ) async {
    final isDeactivating = lecturer.status == 'active';
    if (isDeactivating) {
      final confirmed = await showPortalDeleteDialog(
        context: context,
        title: 'Deactivate Lecturer Account',
        itemLabel:
            '${lecturer.displayName}${lecturer.staffId != null ? ' (${lecturer.staffId})' : ''}',
        message:
            'This will immediately revoke portal sign-in access for this lecturer until reactivated.',
        confirmLabel: 'Deactivate',
      );
      if (!confirmed || !context.mounted) return;
    }
    try {
      await repository.updateUserStatus(
        targetUid: lecturer.uid,
        status: isDeactivating ? 'inactive' : 'active',
      );
      await onRefresh();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDeactivating
                ? 'Deactivated "${lecturer.displayName}".'
                : 'Activated "${lecturer.displayName}".',
          ),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update lecturer status: $e')),
      );
    }
  }

  Future<void> _openEditEnrollmentDialog(
    BuildContext context,
    Map<String, dynamic> enrollment,
  ) async {
    final status = (enrollment['status'] as String?) ?? 'enrolled';
    final isEnrolled = status == 'enrolled';
    final studentUid = enrollment['studentUid'] as String?;
    final studentName = _studentPrimaryLabel(studentUid);
    final matric = _studentMatricLabel(studentUid) ?? '-';
    final offeringLabel = _offeringReadableLabel(
      enrollment['courseOfferingId'] as String?,
    );
    final semester = (enrollment['semesterId'] as String?) ?? '-';

    await showAdminFormModal<void>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Manage Course Enrollment',
        subtitle: 'Review registration details or update enrollment status.',
        icon: LucideIcons.clipboardList,
        primaryLabel: 'Done',
        cancelLabel: 'Close',
        maxWidth: 540,
        onSubmit: () => Navigator.pop(ctx),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFormSection(
              title: 'Enrollment Details',
              icon: LucideIcons.bookOpen,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _detailLine('Student', '$studentName ($matric)'),
                  const SizedBox(height: 8),
                  _detailLine('Course & Group', offeringLabel),
                  const SizedBox(height: 8),
                  _detailLine('Semester', semester),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Status',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.slate,
                        ),
                      ),
                      adminStatusBadge(status),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            AdminDangerZoneSection(
              title: 'Registration Actions',
              subtitle: isEnrolled
                  ? 'Dropping removes this course from the student\'s active timetable until re-enrolled.'
                  : 'Re-enrolling restores this course to the student\'s active timetable.',
              actions: [
                portalActionButton(
                  label: isEnrolled ? 'Drop Enrollment' : 'Re-enroll Student',
                  icon: isEnrolled
                      ? LucideIcons.userMinus
                      : LucideIcons.userPlus,
                  tone: isEnrolled
                      ? PortalActionTone.danger
                      : PortalActionTone.success,
                  onPressed: () async {
                    Navigator.pop(ctx);
                    if (isEnrolled) {
                      final confirmed = await showPortalDeleteDialog(
                        context: context,
                        title: 'Drop Student Enrollment',
                        itemLabel: '$studentName · $offeringLabel',
                        message:
                            'Are you sure you want to drop $studentName from $offeringLabel? You can re-enroll the student later if needed.',
                        confirmLabel: 'Drop',
                      );
                      if (!confirmed || !context.mounted) return;
                    }
                    try {
                      await repository.updateEnrollmentStatus(
                        enrollmentId: enrollment['id'] as String,
                        status: isEnrolled ? 'dropped' : 'enrolled',
                      );
                      await onRefresh();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isEnrolled
                                ? 'Dropped $studentName from $offeringLabel.'
                                : 'Re-enrolled $studentName in $offeringLabel.',
                          ),
                        ),
                      );
                    } catch (err) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Unable to update enrollment: $err'),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailLine(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.slate),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openAddLecturerDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final staffIdCtrl = TextEditingController();
    final pwCtrl = TextEditingController(text: 'DemoPassword123!');
    final deptCtrl = TextEditingController(text: 'Information Technology');
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Add New Lecturer',
        subtitle:
            'Provision a faculty profile and login credentials for the Lecturer Portal.',
        icon: LucideIcons.graduationCap,
        primaryLabel: 'Save Lecturer',
        onSubmit: () => Navigator.pop(ctx, true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminLabeledField(
              label: 'Full Name',
              requiredField: true,
              child: TextField(
                controller: nameCtrl,
                decoration: adminInputDecoration(
                  hintText: 'e.g. Dr. Amir Hassan',
                ),
              ),
            ),
            const SizedBox(height: 16),
            AdminModalRow(
              left: AdminLabeledField(
                label: 'Staff ID',
                requiredField: true,
                child: TextField(
                  controller: staffIdCtrl,
                  decoration: adminInputDecoration(hintText: 'e.g. UMC-L1021'),
                ),
              ),
              right: AdminLabeledField(
                label: 'Department',
                child: TextField(
                  controller: deptCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Information Technology',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AdminLabeledField(
              label: 'Initial Password',
              requiredField: true,
              child: TextField(
                controller: pwCtrl,
                decoration: adminInputDecoration(
                  hintText: 'Minimum 8 characters',
                  helperText:
                      'Saved securely for sign-in and never displayed again.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
    try {
      if (ok == true) {
        await repository.createSyntheticLecturer({
          'displayName': nameCtrl.text.trim(),
          'staffId': staffIdCtrl.text.trim(),
          'department': deptCtrl.text.trim(),
          'password': pwCtrl.text,
        });
        await onRefresh();
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to create lecturer: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([
        nameCtrl,
        staffIdCtrl,
        pwCtrl,
        deptCtrl,
      ]);
    }
  }

  Future<void> _openAddCourseDialog(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    final codeCtrl = TextEditingController(
      text: (existing?['courseCode'] as String?) ?? '',
    );
    final nameCtrl = TextEditingController(
      text: (existing?['courseName'] as String?) ?? '',
    );
    final creditsCtrl = TextEditingController(
      text: '${existing?['creditHours'] ?? 3}',
    );
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: isEdit ? 'Edit Course' : 'Add Course',
        subtitle:
            'Register or update a Diploma in Information Technology course.',
        icon: LucideIcons.bookOpen,
        primaryLabel: isEdit ? 'Save Changes' : 'Save Course',
        onSubmit: () => Navigator.pop(ctx, true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminModalRow(
              left: AdminLabeledField(
                label: 'Course Code',
                requiredField: true,
                child: TextField(
                  controller: codeCtrl,
                  decoration: adminInputDecoration(hintText: 'e.g. ITC2013'),
                ),
              ),
              right: AdminLabeledField(
                label: 'Credit Hours',
                requiredField: true,
                child: TextField(
                  controller: creditsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: adminInputDecoration(hintText: 'e.g. 3'),
                ),
              ),
            ),
            const SizedBox(height: 16),
            AdminLabeledField(
              label: 'Course Name',
              requiredField: true,
              child: TextField(
                controller: nameCtrl,
                decoration: adminInputDecoration(
                  hintText: 'e.g. Mobile Application Development',
                ),
              ),
            ),
            if (isEdit) ...[
              const SizedBox(height: 20),
              AdminDangerZoneSection(
                title: 'Danger Zone',
                subtitle:
                    'Deleting a course permanently removes it from the DIT catalogue if not linked to active enrollments.',
                actions: [
                  portalActionButton(
                    label: 'Delete Course',
                    icon: LucideIcons.trash2,
                    tone: PortalActionTone.danger,
                    onPressed: () {
                      final id = existing['id'] as String;
                      final code = (existing['courseCode'] as String?) ?? id;
                      final name = (existing['courseName'] as String?) ?? id;
                      Navigator.pop(ctx, false);
                      _confirmDeleteRecord(
                        context: context,
                        entityType: 'course',
                        recordId: id,
                        displayLabel: '$code · $name',
                      );
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    try {
      if (ok == true) {
        await repository.upsertCourse({
          if (existing?['id'] != null) 'courseId': existing!['id'],
          'courseCode': codeCtrl.text.trim(),
          'courseName': nameCtrl.text.trim(),
          'creditHours': int.tryParse(creditsCtrl.text.trim()) ?? 3,
        });
        await onRefresh();
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to save course: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([codeCtrl, nameCtrl, creditsCtrl]);
    }
  }

  Future<void> _openAssignEnrollmentDialog(BuildContext context) async {
    if (students.isEmpty || catalog.offerings.isEmpty) return;
    var selectedStudent = students.first.uid;
    var selectedOffering = catalog.offerings.first['id'] as String;
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: 'Assign Student Enrollment',
          subtitle:
              'Enroll a student into an active course offering and timetable group.',
          icon: LucideIcons.clipboardList,
          primaryLabel: 'Assign Enrollment',
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Student',
                requiredField: true,
                child: DropdownButtonFormField<String>(
                  initialValue: selectedStudent,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: students
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.uid,
                          child: Text(
                            '${s.displayName} (${s.matricNumber ?? s.uid})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setLocal(() => selectedStudent = v ?? selectedStudent),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Course Offering',
                requiredField: true,
                child: DropdownButtonFormField<String>(
                  initialValue: selectedOffering,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: catalog.offerings
                      .map(
                        (o) => DropdownMenuItem(
                          value: o['id'] as String,
                          child: Text(
                            _offeringReadableLabel(o['id'] as String),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setLocal(() => selectedOffering = v ?? selectedOffering),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok == true) {
      try {
        await repository.assignStudentEnrollment({
          'studentUid': selectedStudent,
          'courseOfferingId': selectedOffering,
          'status': 'enrolled',
        });
        await onRefresh();
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Unable to assign enrollment: $e')),
          );
        }
      }
    }
  }

  Future<void> _openAddOfferingDialog(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    if (catalog.courses.isEmpty ||
        catalog.semesters.isEmpty ||
        lecturers.isEmpty) {
      return;
    }
    final isEdit = existing != null;
    final firstSlot =
        existing?['schedule'] is List && (existing!['schedule'] as List).isNotEmpty
        ? Map<String, dynamic>.from((existing['schedule'] as List).first as Map)
        : <String, dynamic>{};

    final validCourseIds = catalog.courses.map((c) => c['id'] as String).toSet();
    final validSemIds = catalog.semesters.map((s) => s['id'] as String).toSet();
    final validLecUids = lecturers.map((l) => l.uid).toSet();
    const validDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday'];

    var courseId = validCourseIds.contains(existing?['courseId'])
        ? existing!['courseId'] as String
        : catalog.courses.first['id'] as String;
    var semesterId = validSemIds.contains(existing?['semesterId'])
        ? existing!['semesterId'] as String
        : catalog.semesters.first['id'] as String;
    var lecturerUid = validLecUids.contains(existing?['lecturerUid'])
        ? existing!['lecturerUid'] as String
        : lecturers.first.uid;
    var day = validDays.contains(firstSlot['scheduleDay'])
        ? firstSlot['scheduleDay'] as String
        : 'Tuesday';
    final groupCtrl = TextEditingController(
      text: (existing?['groupId'] as String?) ?? 'G01',
    );
    final startCtrl = TextEditingController(
      text: (firstSlot['startTime'] as String?) ?? '09:00',
    );
    final endCtrl = TextEditingController(
      text: (firstSlot['endTime'] as String?) ?? '11:00',
    );
    final venueCtrl = TextEditingController(
      text:
          (firstSlot['venue'] as String?) ??
          (existing?['venue'] as String?) ??
          'Makmal Komputer 2',
    );
    final rawNote = (firstSlot['notes'] as String?)?.trim() ?? '';
    final remarkCtrl = TextEditingController(
      text: rawNote.startsWith('Synthetic timetable entry') ? '' : rawNote,
    );
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: isEdit ? 'Edit Class Slot' : 'Add Class Slot',
          subtitle:
              'Schedule a recurring weekly lecture or lab slot for a course offering.',
          icon: LucideIcons.calendarDays,
          primaryLabel: isEdit ? 'Save Changes' : 'Save Class Slot',
          maxWidth: 640,
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Course',
                requiredField: true,
                child: DropdownButtonFormField<String>(
                  initialValue: courseId,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: catalog.courses
                      .map(
                        (c) => DropdownMenuItem(
                          value: c['id'] as String,
                          child: Text(
                            (c['courseName'] as String?) ?? c['id'] as String,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setLocal(() => courseId = v ?? courseId),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Semester',
                  requiredField: true,
                  child: DropdownButtonFormField<String>(
                    initialValue: semesterId,
                    isExpanded: true,
                    decoration: adminInputDecoration(),
                    items: catalog.semesters
                        .map(
                          (s) => DropdownMenuItem(
                            value: s['id'] as String,
                            child: Text(
                              (s['displayName'] as String?) ??
                                  s['id'] as String,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => semesterId = v ?? semesterId),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Assigned Lecturer',
                  requiredField: true,
                  child: DropdownButtonFormField<String>(
                    initialValue: lecturerUid,
                    isExpanded: true,
                    decoration: adminInputDecoration(),
                    items: lecturers
                        .map(
                          (l) => DropdownMenuItem(
                            value: l.uid,
                            child: Text(
                              l.displayName,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setLocal(() => lecturerUid = v ?? lecturerUid),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Day of Week',
                  requiredField: true,
                  child: DropdownButtonFormField<String>(
                    initialValue: day,
                    isExpanded: true,
                    decoration: adminInputDecoration(),
                    items: const [
                      'Monday',
                      'Tuesday',
                      'Wednesday',
                      'Thursday',
                      'Friday',
                    ]
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) => setLocal(() => day = v ?? day),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Class Group',
                  requiredField: true,
                  child: TextField(
                    controller: groupCtrl,
                    decoration: adminInputDecoration(hintText: 'e.g. G01'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Start Time (HH:MM)',
                  requiredField: true,
                  child: TextField(
                    controller: startCtrl,
                    decoration: adminInputDecoration(hintText: '09:00'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'End Time (HH:MM)',
                  requiredField: true,
                  child: TextField(
                    controller: endCtrl,
                    decoration: adminInputDecoration(hintText: '11:00'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Venue / Lecture Hall',
                requiredField: true,
                child: TextField(
                  controller: venueCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Makmal Komputer 2',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Remark (Optional)',
                child: TextField(
                  controller: remarkCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Lecture, Lab Session, Bring laptop',
                  ),
                ),
              ),
              if (isEdit) ...[
                const SizedBox(height: 20),
                AdminDangerZoneSection(
                  title: 'Danger Zone',
                  subtitle:
                      'Deleting this class slot removes it from the weekly timetable if not linked to active enrollments.',
                  actions: [
                    portalActionButton(
                      label: 'Delete Class Slot',
                      icon: LucideIcons.trash2,
                      tone: PortalActionTone.danger,
                      onPressed: () {
                        final id = existing['id'] as String;
                        final courseLabel = _courseReadableLabel(
                          existing['courseId'] as String?,
                        );
                        Navigator.pop(ctx, false);
                        _confirmDeleteRecord(
                          context: context,
                          entityType: 'courseOffering',
                          recordId: id,
                          displayLabel:
                              '$courseLabel (${existing['groupId'] ?? id})',
                        );
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    try {
      if (ok == true) {
        final response = await repository.upsertCourseOffering({
          if (existing?['id'] != null) 'offeringId': existing!['id'],
          'courseId': courseId,
          'semesterId': semesterId,
          'lecturerUid': lecturerUid,
          'groupId': groupCtrl.text.trim(),
          'schedule': [
            {
              'scheduleDay': day,
              'startTime': startCtrl.text.trim(),
              'endTime': endCtrl.text.trim(),
              'venue': venueCtrl.text.trim(),
              if (remarkCtrl.text.trim().isNotEmpty)
                'notes': remarkCtrl.text.trim(),
            },
          ],
        });
        await onRefresh();
        final conflicts = response['conflicts'];
        if (conflicts is List && conflicts.isNotEmpty && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Saved slot with ${conflicts.length} detected venue or lecturer time overlap(s). Please review schedule.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to save class slot: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([
        groupCtrl,
        startCtrl,
        endCtrl,
        venueCtrl,
        remarkCtrl,
      ]);
    }
  }

  Future<void> _openBulletinDialog(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(
      text: (existing?['title'] as String?) ?? '',
    );
    final authorCtrl = TextEditingController(
      text: (existing?['authorLabel'] as String?) ?? 'University Administration',
    );
    final bodyCtrl = TextEditingController(
      text: (existing?['body'] as String?) ?? '',
    );
    final eventDateCtrl = TextEditingController(
      text: (existing?['eventDate'] as String?) ?? '',
    );
    final eventTimeCtrl = TextEditingController(
      text: (existing?['eventTime'] as String?) ?? '',
    );
    final eventVenueCtrl = TextEditingController(
      text: (existing?['eventVenue'] as String?) ?? '',
    );
    final eventDeadlineCtrl = TextEditingController(
      text: (existing?['eventDeadline'] as String?) ?? '',
    );

    const validCategories = [
      'university',
      'club',
      'academic',
      'examination',
      'general',
    ];
    final existingCat = (existing?['category'] as String?) ?? 'university';
    var category = validCategories.contains(existingCat)
        ? existingCat
        : 'university';
    var status = (existing?['status'] as String?) == 'draft'
        ? 'draft'
        : 'published';
    PickedWebFile? pickedFile;
    var removeExistingAttachment = false;
    String? pickError;
    String? logoDataUrl = existing?['logoDataUrl'] as String?;
    var logoChanged = false;
    var removeExistingLogo = false;

    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final existingAttachName = removeExistingAttachment
              ? null
              : (existing?['attachmentName'] as String?);
          return AdminFormModal(
            title: isEdit ? 'Edit Announcement' : 'New Announcement',
            subtitle:
                'Published announcements appear right away in the Student app Events tab.',
            icon: LucideIcons.megaphone,
            primaryLabel: isEdit ? 'Save Changes' : 'Publish Announcement',
            maxWidth: 660,
            onSubmit: () => Navigator.pop(ctx, true),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminLabeledField(
                  label: 'Announcement Title',
                  requiredField: true,
                  child: TextField(
                    controller: titleCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'e.g. IT Club Flutter & Firebase Workshop',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AdminLabeledField(
                  label: 'Organizer / Department Label',
                  child: TextField(
                    controller: authorCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'e.g. KELAB TEKNOLOGI MAKLUMAT USAS',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AdminLabeledField(
                  label: 'Announcement Content',
                  requiredField: true,
                  child: TextField(
                    controller: bodyCtrl,
                    minLines: 3,
                    maxLines: 5,
                    decoration: adminInputDecoration(
                      hintText: 'Write the announcement details for students...',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AdminModalRow(
                  left: AdminLabeledField(
                    label: 'Category',
                    child: DropdownButtonFormField<String>(
                      initialValue: category,
                      isExpanded: true,
                      decoration: adminInputDecoration(),
                      items: const [
                        DropdownMenuItem(
                          value: 'university',
                          child: Text('University Bulletin'),
                        ),
                        DropdownMenuItem(
                          value: 'club',
                          child: Text('Club Bulletin'),
                        ),
                        DropdownMenuItem(
                          value: 'academic',
                          child: Text('Academic'),
                        ),
                        DropdownMenuItem(
                          value: 'examination',
                          child: Text('Examination'),
                        ),
                        DropdownMenuItem(
                          value: 'general',
                          child: Text('General'),
                        ),
                      ],
                      onChanged: (v) =>
                          setLocal(() => category = v ?? category),
                    ),
                  ),
                  right: AdminLabeledField(
                    label: 'Publication Status',
                    child: DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: adminInputDecoration(),
                      items: const [
                        DropdownMenuItem(
                          value: 'published',
                          child: Text('Published'),
                        ),
                        DropdownMenuItem(value: 'draft', child: Text('Draft')),
                      ],
                      onChanged: (v) => setLocal(() => status = v ?? status),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AdminFormSection(
                  title: 'Club / Organization Logo (Optional)',
                  subtitle:
                      'Upload a custom logo to replace the default icon. Leave empty to keep the default icon.',
                  icon: LucideIcons.image,
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: kPortalInputBorder),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: (() {
                          final bytes = decodeBase64OrDataUrl(logoDataUrl);
                          if (bytes != null) {
                            return Image.memory(
                              bytes,
                              fit: BoxFit.cover,
                              width: 44,
                              height: 44,
                            );
                          }
                          return Icon(
                            category == 'club'
                                ? LucideIcons.users
                                : LucideIcons.graduationCap,
                            size: 20,
                            color: kPortalPrimaryBlue,
                          );
                        })(),
                      ),
                      const SizedBox(width: 14),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await pickWebAvatarDataUrl();
                          if (picked != null && ctx.mounted) {
                            setLocal(() {
                              logoDataUrl = picked;
                              logoChanged = true;
                              removeExistingLogo = false;
                            });
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: kPortalPrimaryBlue,
                          side: const BorderSide(color: Color(0xFFBFDBFE)),
                          backgroundColor: const Color(0xFFEFF6FF),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: const Icon(LucideIcons.upload, size: 15),
                        label: Text(
                          logoDataUrl != null ? 'Change Logo' : 'Upload Logo',
                        ),
                      ),
                      if (logoDataUrl != null) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: () => setLocal(() {
                            logoDataUrl = null;
                            logoChanged = true;
                            removeExistingLogo = true;
                          }),
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                          ),
                          child: const Text('Use Default Icon'),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                AdminFormSection(
                  title: 'Optional Event Details',
                  subtitle:
                      'Shown in the structured highlight card inside the Student app.',
                  icon: LucideIcons.calendar,
                  child: Column(
                    children: [
                      AdminModalRow(
                        left: AdminLabeledField(
                          label: 'Date',
                          child: TextField(
                            controller: eventDateCtrl,
                            decoration: adminInputDecoration(
                              hintText: 'e.g. 19 October 2026',
                              fillColor: AppColors.white,
                            ),
                          ),
                        ),
                        right: AdminLabeledField(
                          label: 'Time',
                          child: TextField(
                            controller: eventTimeCtrl,
                            decoration: adminInputDecoration(
                              hintText: 'e.g. 9:00 AM - 1:00 PM',
                              fillColor: AppColors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      AdminModalRow(
                        left: AdminLabeledField(
                          label: 'Venue',
                          child: TextField(
                            controller: eventVenueCtrl,
                            decoration: adminInputDecoration(
                              hintText: 'e.g. Makmal Komputer 1, USAS',
                              fillColor: AppColors.white,
                            ),
                          ),
                        ),
                        right: AdminLabeledField(
                          label: 'Closing Date / Deadline',
                          child: TextField(
                            controller: eventDeadlineCtrl,
                            decoration: adminInputDecoration(
                              hintText: 'e.g. 16 October 2026',
                              fillColor: AppColors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AdminFormSection(
                  title: 'Document Attachment (Optional)',
                  subtitle:
                      'Upload a PDF or JPEG file only (max 3 MB). Other file formats are rejected.',
                  icon: LucideIcons.paperclip,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: kPortalInputBorder),
                        ),
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                try {
                                  final picked =
                                      await pickWebBulletinAttachment();
                                  if (picked != null && ctx.mounted) {
                                    setLocal(() {
                                      pickedFile = picked;
                                      removeExistingAttachment = false;
                                      pickError = null;
                                    });
                                  }
                                } on FormatException catch (e) {
                                  if (ctx.mounted) {
                                    setLocal(() => pickError = e.message);
                                  }
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: kPortalPrimaryBlue,
                                side: const BorderSide(
                                  color: Color(0xFFBFDBFE),
                                ),
                                backgroundColor: const Color(0xFFEFF6FF),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              icon: const Icon(LucideIcons.fileUp, size: 16),
                              label: const Text('Choose PDF / JPEG'),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                pickedFile != null
                                    ? '${pickedFile!.fileName} (${(pickedFile!.byteLength / 1024).round()} KB)'
                                    : (existingAttachName ??
                                        'No PDF or JPEG attached'),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: pickedFile != null ||
                                          existingAttachName != null
                                      ? AppColors.ink
                                      : AppColors.slate,
                                  fontWeight: pickedFile != null ||
                                          existingAttachName != null
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            if (pickedFile != null ||
                                existingAttachName != null)
                              IconButton(
                                tooltip: 'Remove attachment',
                                onPressed: () => setLocal(() {
                                  pickedFile = null;
                                  removeExistingAttachment = true;
                                }),
                                icon: const Icon(
                                  LucideIcons.x,
                                  size: 18,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (pickError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          pickError!,
                          style: const TextStyle(
                            color: Color(0xFFB91C1C),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isEdit) ...[
                  const SizedBox(height: 20),
                  AdminDangerZoneSection(
                    title: 'Danger Zone',
                    subtitle:
                        'Permanently delete this announcement and any attached PDF or JPEG document.',
                    actions: [
                      portalActionButton(
                        label: 'Delete Announcement',
                        icon: LucideIcons.trash2,
                        tone: PortalActionTone.danger,
                        onPressed: () {
                          final id = existing['id'] as String;
                          final title = (existing['title'] as String?) ?? id;
                          Navigator.pop(ctx, false);
                          _confirmDeleteRecord(
                            context: context,
                            entityType: 'bulletin',
                            recordId: id,
                            displayLabel: title,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );

    try {
      if (ok == true) {
        Map<String, dynamic>? attachmentPayload;
        if (pickedFile != null) {
          attachmentPayload = {
            'fileName': pickedFile!.fileName,
            'mimeType': pickedFile!.mimeType,
            'dataBase64': pickedFile!.dataBase64,
          };
        }

        await repository.upsertBulletin({
          if (existing?['id'] != null) 'bulletinId': existing!['id'],
          'title': titleCtrl.text.trim(),
          'authorLabel': authorCtrl.text.trim(),
          'body': bodyCtrl.text.trim(),
          'category': category,
          'audience': 'all_students',
          'status': status,
          'publishDate':
              (existing?['publishDate'] as String?) ??
              DateTime.now().toIso8601String().substring(0, 10),
          if (eventDateCtrl.text.trim().isNotEmpty)
            'eventDate': eventDateCtrl.text.trim(),
          if (eventTimeCtrl.text.trim().isNotEmpty)
            'eventTime': eventTimeCtrl.text.trim(),
          if (eventVenueCtrl.text.trim().isNotEmpty)
            'eventVenue': eventVenueCtrl.text.trim(),
          if (eventDeadlineCtrl.text.trim().isNotEmpty)
            'eventDeadline': eventDeadlineCtrl.text.trim(),
          if (logoChanged && logoDataUrl != null) 'logoDataUrl': logoDataUrl,
          if (removeExistingLogo) 'removeLogo': true,
          'attachment': ?attachmentPayload,
          if (removeExistingAttachment && attachmentPayload == null)
            'removeAttachment': true,
        });
        await onRefresh();
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to save announcement: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([
        titleCtrl,
        authorCtrl,
        bodyCtrl,
        eventDateCtrl,
        eventTimeCtrl,
        eventVenueCtrl,
        eventDeadlineCtrl,
      ]);
    }
  }

  Future<void> _openAddCalendarDialog(
    BuildContext context, {
    Map<String, dynamic>? existing,
  }) async {
    final isEdit = existing != null;
    final titleCtrl = TextEditingController(
      text: (existing?['title'] as String?) ?? '',
    );
    final startCtrl = TextEditingController(
      text: (existing?['startDate'] as String?) ?? '2027-01-04',
    );
    final endCtrl = TextEditingController(
      text: (existing?['endDate'] as String?) ?? '2027-01-15',
    );
    const validTypes = ['examination', 'break', 'public_holiday', 'registration'];
    var eventType = validTypes.contains(existing?['eventType'])
        ? existing!['eventType'] as String
        : 'examination';
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: isEdit ? 'Edit Academic Event' : 'Add Academic Event',
          subtitle:
              'Add or update an examination window, semester break, or holiday.',
          icon: LucideIcons.calendarRange,
          primaryLabel: isEdit ? 'Save Changes' : 'Save Event',
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminLabeledField(
                label: 'Event Title',
                requiredField: true,
                child: TextField(
                  controller: titleCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Final Examination Period',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Event Type',
                child: DropdownButtonFormField<String>(
                  initialValue: eventType,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: const [
                    DropdownMenuItem(
                      value: 'examination',
                      child: Text('Examination'),
                    ),
                    DropdownMenuItem(
                      value: 'break',
                      child: Text('Semester Break'),
                    ),
                    DropdownMenuItem(
                      value: 'public_holiday',
                      child: Text('Public Holiday'),
                    ),
                    DropdownMenuItem(
                      value: 'registration',
                      child: Text('Registration'),
                    ),
                  ],
                  onChanged: (v) => setLocal(() => eventType = v ?? eventType),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Start Date (YYYY-MM-DD)',
                  requiredField: true,
                  child: TextField(
                    controller: startCtrl,
                    decoration: adminInputDecoration(hintText: '2027-01-04'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'End Date (YYYY-MM-DD)',
                  requiredField: true,
                  child: TextField(
                    controller: endCtrl,
                    decoration: adminInputDecoration(hintText: '2027-01-15'),
                  ),
                ),
              ),
              if (isEdit) ...[
                const SizedBox(height: 20),
                AdminDangerZoneSection(
                  title: 'Danger Zone',
                  subtitle:
                      'Permanently delete this event from the academic calendar.',
                  actions: [
                    portalActionButton(
                      label: 'Delete Event',
                      icon: LucideIcons.trash2,
                      tone: PortalActionTone.danger,
                      onPressed: () {
                        final id = existing['id'] as String;
                        final title = (existing['title'] as String?) ?? id;
                        Navigator.pop(ctx, false);
                        _confirmDeleteRecord(
                          context: context,
                          entityType: 'calendarEvent',
                          recordId: id,
                          displayLabel: title,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    try {
      if (ok == true) {
        await repository.upsertCalendarEvent({
          if (existing?['id'] != null) 'eventId': existing!['id'],
          'title': titleCtrl.text.trim(),
          'eventType': eventType,
          'startDate': startCtrl.text.trim(),
          'endDate': endCtrl.text.trim(),
          'academicSession': '2026/2027',
          'status': 'published',
        });
        await onRefresh();
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to save calendar event: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([titleCtrl, startCtrl, endCtrl]);
    }
  }
}
