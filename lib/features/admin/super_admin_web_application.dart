import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/authentication/auth_service.dart';
import '../../core/authentication/auth_user.dart';
import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_theme.dart';
import '../../core/design_system/widgets/smart_umc_app_icon.dart';
import '../../core/firebase/smartumc_health_ping.dart';
import 'admin_audit_logs_view.dart';
import 'admin_form_modal.dart';
import 'admin_models.dart';
import 'admin_portal_views.dart';
import 'admin_quotes_view.dart';
import 'admin_repository.dart';
import 'admin_student_views.dart';
import 'admin_support_tickets_view.dart';

/// Super Admin Web Workspace matching the 16-page SmartUMC Administration Portal
/// reference with crisp SmartUMC primary blue (#1A6EBF) active states and CTAs.
class SuperAdminWebApplication extends StatefulWidget {
  const SuperAdminWebApplication({
    required this.user,
    required this.authService,
    this.repository,
    super.key,
  });

  final AuthUser user;
  final AuthService authService;
  final AdminRepository? repository;

  @override
  State<SuperAdminWebApplication> createState() =>
      _SuperAdminWebApplicationState();
}

class _SuperAdminWebApplicationState extends State<SuperAdminWebApplication>
    with TickerProviderStateMixin {
  static const _baseNavItems = <(String, IconData)>[
    ('Dashboard Overview', LucideIcons.layoutGrid),
    ('Student Management', LucideIcons.users),
    ('Lecturer Management', LucideIcons.graduationCap),
    ('Academic Management', LucideIcons.bookOpen),
    ('Course Registration', LucideIcons.clipboardList),
    ('Academic Results', LucideIcons.chartColumn),
    ('Class Scheduling', LucideIcons.calendarDays),
    ('Bulletin Management', LucideIcons.megaphone),
    ('Academic Calendar', LucideIcons.calendarRange),
    ('Support Tickets', LucideIcons.lifeBuoy),
  ];

  static const _superAdminOnlyNavItems = <(String, IconData)>[
    ('Daily Quotes', LucideIcons.quote),
    ('Admin Management', LucideIcons.shieldUser),
    ('Audit Logs', LucideIcons.history),
  ];

  bool get _isSuperAdmin => widget.user.role.isSuperAdmin;

  List<(String, IconData)> get _navItems => _isSuperAdmin
      ? [..._baseNavItems, ..._superAdminOnlyNavItems]
      : _baseNavItems;

  late final AdminRepository _repository =
      widget.repository ?? FirebaseAdminRepository();

  int _selectedSection = 0;
  final Set<int> _mountedSections = {0};
  final Map<int, Widget> _sectionCache = {};
  bool _addingStudent = false;
  String? _selectedStudentUid;
  bool _sidebarCollapsed = false;

  void _invalidateSections([Iterable<int>? indices]) {
    if (indices == null) {
      _sectionCache.clear();
    } else {
      for (final i in indices) {
        _sectionCache.remove(i);
      }
    }
  }

  late final AnimationController _transitionCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    value: 1.0,
  );
  late final AnimationController _sidebarCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _sidebarAnim = CurvedAnimation(
    parent: _sidebarCtrl,
    curve: Curves.easeInOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );
  late final Animation<double> _fadeAnim = Tween<double>(
    begin: 0.68,
    end: 1.0,
  ).animate(CurvedAnimation(parent: _transitionCtrl, curve: Curves.easeOutCubic));
  late final Animation<Offset> _slideAnim = Tween<Offset>(
    begin: const Offset(0, 0.008),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _transitionCtrl, curve: Curves.easeOutCubic));

  final _studentSearchCtrl = TextEditingController();
  String _studentStatusFilter = 'all';

  AdminDashboardOverview? _overview;
  AdminUserListResult _studentsResult = const AdminUserListResult(
    users: [],
    total: 0,
    active: 0,
    inactive: 0,
  );
  List<AdminUserRecord> _lecturers = const [];
  List<AdminUserRecord> _admins = const [];
  List<Map<String, dynamic>> _auditLogs = const [];
  AdminPortalCatalog _catalog = const AdminPortalCatalog(
    semesters: [],
    courses: [],
    offerings: [],
    enrollments: [],
    bulletins: [],
    calendarEvents: [],
    academicResults: [],
    supportTickets: [],
  );

  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  final SmartUmcKeepAlive _keepAlive = SmartUmcKeepAlive();

  @override
  void initState() {
    super.initState();
    _keepAlive.start();
    _loadAll();
  }

  @override
  void dispose() {
    _keepAlive.dispose();
    _transitionCtrl.dispose();
    _sidebarCtrl.dispose();
    _studentSearchCtrl.dispose();
    super.dispose();
  }

  void _toggleSidebar() {
    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
    if (_sidebarCollapsed) {
      _sidebarCtrl.forward();
    } else {
      _sidebarCtrl.reverse();
    }
  }

  Future<void> _loadAll({int attempt = 0}) async {
    final hasOverview = _overview != null;
    setState(() {
      _loading = !hasOverview;
      _refreshing = hasOverview;
      _error = null;
    });
    try {
      final overviewFuture = _repository.getDashboardOverview().then((value) {
        if (!mounted) return;
        setState(() {
          _overview = value;
          _loading = false;
          _invalidateSections([0]);
        });
      });

      final studentsFuture = _repository
          .listUsers(role: 'student')
          .then((value) {
        if (!mounted) return;
        setState(() {
          _studentsResult = value;
          _invalidateSections([0, 1, 4, 5]);
        });
      });

      final lecturersFuture =
          _repository.listUsers(role: 'lecturer').then((value) {
        if (!mounted) return;
        setState(() {
          _lecturers = value.users;
          _invalidateSections([0, 2, 6]);
        });
      });

      final catalogFuture = _repository.loadPortalCatalog().then((value) {
        if (!mounted) return;
        setState(() {
          _catalog = value;
          _invalidateSections([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
        });
      });

      final extraFutures = <Future<void>>[
        overviewFuture,
        studentsFuture,
        lecturersFuture,
        catalogFuture,
        if (_isSuperAdmin)
          _repository.listUsers(role: 'admin').then((value) {
            if (!mounted) return;
            setState(() {
              _admins = value.users;
              _invalidateSections([11]);
            });
          }),
        if (_isSuperAdmin)
          _repository.listAuditLogs().then((value) {
            if (!mounted) return;
            setState(() {
              _auditLogs = value;
              _invalidateSections([12]);
            });
          }),
      ];

      await Future.wait(extraFutures);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (attempt < 2 && isTransientBackendError(e)) {
        await pingSmartUmcHealth();
        await Future<void>.delayed(Duration(seconds: (attempt + 1) * 2));
        if (mounted) {
          return _loadAll(attempt: attempt + 1);
        }
        return;
      }
      setState(() {
        _error = 'Unable to load administration data: $e';
        _loading = false;
        _refreshing = false;
      });
    }
  }

  void _selectSection(int index, {bool addStudent = false}) {
    if (_selectedSection == index &&
        _addingStudent == addStudent &&
        _selectedStudentUid == null) {
      return;
    }
    final isFirstVisit = !_mountedSections.contains(index);
    final studentSubViewChanged =
        _addingStudent != addStudent || _selectedStudentUid != null;
    setState(() {
      _mountedSections.add(index);
      _selectedSection = index;
      _addingStudent = addStudent;
      _selectedStudentUid = null;
      if (studentSubViewChanged) {
        _sectionCache.remove(1);
      }
    });
    if (isFirstVisit) {
      _transitionCtrl.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _transitionCtrl.forward(from: 0);
      });
    } else {
      _transitionCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sectionTitle = _navItems[_selectedSection].$1;
    final adminName = widget.user.displayName?.trim().isNotEmpty == true
        ? widget.user.displayName!
        : 'Administrator';

    return Theme(
      data: AppTheme.webPortal,
      child: Scaffold(
        key: const ValueKey('super-admin-web-app'),
        backgroundColor: const Color(0xFFF5F7FA),
        body: Row(
          children: [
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
                  _buildTopBar(sectionTitle, adminName),
                  if (_refreshing)
                    const LinearProgressIndicator(
                      minHeight: 2,
                      color: kAdminPrimaryBlue,
                      backgroundColor: Color(0xFFE2E8F0),
                    ),
                  Expanded(
                    child: _buildViewport(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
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
    if (_error != null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: adminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadAll,
                style: adminPrimaryButtonStyle(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: FadeTransition(
        opacity: _fadeAnim,
        child: SlideTransition(
          position: _slideAnim,
          child: IndexedStack(
            index: _selectedSection,
            children: [
              for (var i = 0; i < _navItems.length; i++)
                _mountedSections.contains(i)
                    ? (_sectionCache[i] ??= RepaintBoundary(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(28),
                          child: _buildSection(i),
                        ),
                      ))
                    : const SizedBox.shrink(),
            ],
          ),
        ),
      ),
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
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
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
                            'Administration Portal',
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
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              children: [
                _sidebarGroupLabel('OVERVIEW', labelOpacity, collapseT),
                _buildSidebarItem(0, labelOpacity),
                SizedBox(height: 12 - 4 * collapseT),
                _sidebarGroupLabel('PEOPLE & ACADEMICS', labelOpacity, collapseT),
                for (var i = 1; i <= 6; i++) _buildSidebarItem(i, labelOpacity),
                SizedBox(height: 12 - 4 * collapseT),
                _sidebarGroupLabel('CAMPUS & GOVERNANCE', labelOpacity, collapseT),
                for (var i = 7; i < _navItems.length; i++)
                  _buildSidebarItem(i, labelOpacity),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sidebarGroupLabel(
    String label,
    double labelOpacity,
    double collapseT,
  ) {
    if (collapseT > 0.7) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Opacity(
          opacity: ((collapseT - 0.7) / 0.3).clamp(0.0, 1.0),
          child: const Divider(height: 1, color: Color(0xFFE2E8F0)),
        ),
      );
    }
    return SizedBox(
      height: (24.0 * (1.0 - collapseT)).clamp(12.0, 24.0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Opacity(
          opacity: labelOpacity,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarItem(int i, double labelOpacity) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: _sidebarCollapsed ? _navItems[i].$1 : '',
        waitDuration: const Duration(milliseconds: 200),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _selectedSection == i
                ? kAdminPrimaryBlue
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: ValueKey('admin-nav-$i'),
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
    );
  }

  Widget _buildTopBar(String title, String adminName) {
    return Container(
      height: 68,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Tooltip(
                message: _sidebarCollapsed ? 'Show sidebar' : 'Minimize sidebar',
                child: Material(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: const ValueKey('admin-sidebar-toggle'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _toggleSidebar,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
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
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${_isSuperAdmin ? 'Super Admin' : 'Admin'} > $title',
                    style: const TextStyle(color: AppColors.slate, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Refresh data',
                onPressed: _loadAll,
                icon: const Icon(LucideIcons.refreshCw, size: 20),
              ),
              const SizedBox(width: 8),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    adminName,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _isSuperAdmin ? 'Super Admin' : 'Admin',
                    style: const TextStyle(color: AppColors.slate, fontSize: 11),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              portalSignOutButton(
                key: const ValueKey('admin-sign-out'),
                onPressed: _confirmSignOut,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSection(int sectionIndex) {
    if (sectionIndex == 0) return _buildOverview();
    if (sectionIndex == 1) {
      if (_addingStudent) {
        return AdminAddStudentView(
          repository: _repository,
          semesters: _catalog.semesters,
          onCancel: () => setState(() {
            _addingStudent = false;
            _sectionCache.remove(1);
          }),
          onSaved: (created) async {
            setState(() {
              _addingStudent = false;
              _sectionCache.remove(1);
            });
            await _loadAll();
            if (!mounted) return;
            await showAdminFormModal<void>(
              context: context,
              builder: (ctx) => AdminFormModal(
                title: 'Student Account Created',
                subtitle:
                    'Save these initial login credentials before closing this dialog.',
                icon: LucideIcons.shieldCheck,
                primaryLabel: 'Done',
                cancelLabel: 'Close',
                maxWidth: 520,
                onSubmit: () => Navigator.pop(ctx),
                child: AdminFormSection(
                  title:
                      '${created['displayName']} (${created['matricNumber']})',
                  subtitle: 'Initial password shown once only',
                  icon: LucideIcons.keyRound,
                  child: SelectableText(
                    'Initial Password: ${created['initialPassword']}',
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      }
      if (_selectedStudentUid != null) {
        final cachedMatches = _studentsResult.users
            .where((s) => s.uid == _selectedStudentUid)
            .toList();
        final initialEnrollments = _catalog.enrollments
            .where((e) => e['studentUid'] == _selectedStudentUid)
            .toList();
        return AdminStudentProfileView(
          repository: _repository,
          studentUid: _selectedStudentUid!,
          initialStudent:
              cachedMatches.isNotEmpty ? cachedMatches.first : null,
          initialEnrollments: initialEnrollments,
          onBack: () {
            setState(() {
              _selectedStudentUid = null;
              _sectionCache.remove(1);
            });
            _loadAll();
          },
        );
      }
      return _buildStudentManagement();
    }

    if (sectionIndex == 9) {
      return AdminSupportTicketsView(
        tickets: _catalog.supportTickets,
        repository: _repository,
        onRefresh: _loadAll,
      );
    }
    if (_isSuperAdmin && sectionIndex == 10) {
      return AdminQuotesView(
        quotes: _catalog.dailyQuotes,
        repository: _repository,
        onRefresh: _loadAll,
      );
    }
    if (_isSuperAdmin && sectionIndex == 11) {
      return _buildAdminManagement();
    }
    if (_isSuperAdmin && sectionIndex == 12) {
      return AdminAuditLogsView(
        logs: _auditLogs,
        onRefresh: _loadAll,
      );
    }

    return AdminPortalSectionView(
      key: ValueKey('admin-portal-section-$sectionIndex'),
      sectionIndex: sectionIndex,
      repository: _repository,
      catalog: _catalog,
      students: _studentsResult.users,
      lecturers: _lecturers,
      isSuperAdmin: widget.user.role.isSuperAdmin,
      onRefresh: _loadAll,
    );
  }

  Widget _buildAdminManagement() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Admin Management',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Create managed admin accounts, reset admin passwords, or remove admin access (Super Admin only).',
                    style: TextStyle(color: AppColors.slate, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              key: const ValueKey('admin-create-admin-cta'),
              style: adminPrimaryButtonStyle(),
              onPressed: _openCreateAdminDialog,
              icon: const Icon(LucideIcons.userPlus, size: 18),
              label: const Text('Add New Admin'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: _admins.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No managed admin accounts created yet. Click "Add New Admin" to provision one.',
                  ),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Admin Name')),
                    DataColumn(label: Text('Admin ID')),
                    DataColumn(label: Text('Department')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: _admins.map((a) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            a.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text(a.staffId ?? a.email)),
                        DataCell(Text(a.department ?? 'Administration')),
                        DataCell(adminStatusBadge(a.status)),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () => _openManageAdminDialog(a),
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

  Future<void> _openManageAdminDialog(AdminUserRecord admin) async {
    await showAdminFormModal<void>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Manage Admin Account',
        subtitle:
            'Staff ID: ${admin.staffId ?? admin.uid} · Review details or perform account actions.',
        icon: LucideIcons.shieldUser,
        primaryLabel: 'Done',
        cancelLabel: 'Close',
        maxWidth: 540,
        onSubmit: () => Navigator.pop(ctx),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFormSection(
              title: 'Administrator Details',
              icon: LucideIcons.userCheck,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Full Name',
                        style: TextStyle(color: AppColors.slate, fontSize: 13),
                      ),
                      Text(
                        admin.displayName,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Staff ID / Email',
                        style: TextStyle(color: AppColors.slate, fontSize: 13),
                      ),
                      Text(
                        admin.staffId ?? admin.email,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Department',
                        style: TextStyle(color: AppColors.slate, fontSize: 13),
                      ),
                      Text(
                        admin.department ?? 'Administration',
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Account Status',
                        style: TextStyle(color: AppColors.slate, fontSize: 13),
                      ),
                      adminStatusBadge(admin.status),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            AdminDangerZoneSection(
              title: 'Account & Security Actions',
              subtitle:
                  'Reset sign-in password or permanently delete this administrator account.',
              actions: [
                portalActionButton(
                  icon: LucideIcons.keyRound,
                  label: 'Reset Password',
                  tone: PortalActionTone.primary,
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openResetAdminPasswordDialog(admin);
                  },
                ),
                portalActionButton(
                  icon: LucideIcons.trash2,
                  label: 'Delete Admin Account',
                  tone: PortalActionTone.danger,
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final confirmed = await showPortalDeleteDialog(
                      context: context,
                      title: 'Delete Admin Account',
                      itemLabel:
                          '${admin.displayName} (${admin.staffId ?? admin.email})',
                      message:
                          'This permanently revokes access and deletes this administrator account. An audit log entry will be recorded.',
                    );
                    if (!confirmed || !mounted) return;
                    try {
                      await _repository.deleteAdminAccount(admin.uid);
                      await _loadAll();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Deleted admin account "${admin.displayName}".',
                          ),
                        ),
                      );
                    } catch (e) {
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Unable to delete admin account: $e'),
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

  Future<void> _openCreateAdminDialog() async {
    final nameCtrl = TextEditingController();
    final idCtrl = TextEditingController();
    final deptCtrl = TextEditingController(text: 'Administration');
    final pwCtrl = TextEditingController(text: 'AdminPass123!');
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Add New Admin',
        subtitle:
            'Create a managed university administrator account with portal access.',
        icon: LucideIcons.shieldUser,
        primaryLabel: 'Create Admin',
        onSubmit: () => Navigator.pop(ctx, true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminLabeledField(
              label: 'Full Name',
              requiredField: true,
              child: TextField(
                controller: nameCtrl,
                decoration: adminInputDecoration(hintText: 'e.g. Siti Nurhaliza'),
              ),
            ),
            const SizedBox(height: 16),
            AdminModalRow(
              left: AdminLabeledField(
                label: 'Admin ID',
                requiredField: true,
                child: TextField(
                  controller: idCtrl,
                  decoration: adminInputDecoration(hintText: 'e.g. ADM001'),
                ),
              ),
              right: AdminLabeledField(
                label: 'Department',
                child: TextField(
                  controller: deptCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. Administration',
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
    try {
      if (ok == true) {
        await _repository.createSyntheticAdmin({
          'displayName': nameCtrl.text.trim(),
          'staffId': idCtrl.text.trim(),
          'department': deptCtrl.text.trim(),
          'password': pwCtrl.text,
        });
        await _loadAll();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to create admin: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([nameCtrl, idCtrl, deptCtrl, pwCtrl]);
    }
  }

  Future<void> _openResetAdminPasswordDialog(AdminUserRecord admin) async {
    final pwCtrl = TextEditingController();
    final ok = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Reset Admin Password',
        subtitle: 'Set a new password for ${admin.displayName}.',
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
              hintText: 'Enter at least 8 characters',
            ),
          ),
        ),
      ),
    );
    try {
      if (ok == true && pwCtrl.text.trim().length >= 8) {
        await _repository.resetAdminPassword(
          targetUid: admin.uid,
          newPassword: pwCtrl.text,
        );
        await _loadAll();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to reset admin password: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([pwCtrl]);
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showPortalSignOutDialog(context);
    if (confirmed) {
      try {
        await _repository.recordAdminAuthEvent(eventType: 'sign_out');
      } catch (_) {
        // Never trap an admin signed in if audit logging fails during logout.
      }
      await widget.authService.logout();
    }
  }

  Widget _buildOverview() {
    final overview = _overview!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Welcome back, Administrator',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 26,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Your central workspace for university administration.',
          style: TextStyle(color: AppColors.slate, fontSize: 14),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Total Students',
                value: '${overview.totalStudents}',
                subtitle: '${overview.activeStudents} active accounts',
                icon: LucideIcons.users,
              ),
            ),
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Total Lecturers',
                value: '${overview.totalLecturers}',
                subtitle: '${overview.activeLecturers} active teaching staff',
                icon: LucideIcons.graduationCap,
              ),
            ),
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Active Courses',
                value: '${overview.activeCourses}',
                subtitle: '${overview.totalOfferings} scheduled offerings',
                icon: LucideIcons.bookOpen,
              ),
            ),
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Current Semester',
                value: overview.currentSemester?.academicSession ?? 'Not set',
                subtitle: overview.currentSemester?.displayName ?? 'No semesters seeded',
                icon: LucideIcons.calendarDays,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        adminSurfaceCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Quick Actions',
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Common administrative tasks at a glance.',
                style: TextStyle(color: AppColors.slate, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  _AdminQuickActionButton(
                    icon: LucideIcons.userPlus,
                    title: 'Add New Student',
                    subtitle: 'Provision student account',
                    primary: true,
                    accentColor: kAdminPrimaryBlue,
                    accentTint: const Color(0xFFEFF6FF),
                    onTap: () => _selectSection(1, addStudent: true),
                  ),
                  _AdminQuickActionButton(
                    icon: LucideIcons.graduationCap,
                    title: 'Manage Lecturers',
                    subtitle: 'Faculty & staff records',
                    accentColor: const Color(0xFF4F46E5),
                    accentTint: const Color(0xFFEEF2FF),
                    onTap: () => _selectSection(2),
                  ),
                  _AdminQuickActionButton(
                    icon: LucideIcons.bookOpen,
                    title: 'Manage Courses',
                    subtitle: 'DIT course catalogue',
                    accentColor: const Color(0xFF059669),
                    accentTint: const Color(0xFFECFDF5),
                    onTap: () => _selectSection(3),
                  ),
                  _AdminQuickActionButton(
                    icon: LucideIcons.megaphone,
                    title: 'Publish Announcement',
                    subtitle: 'University & club bulletins',
                    accentColor: const Color(0xFFEA580C),
                    accentTint: const Color(0xFFFFF7ED),
                    onTap: () => _selectSection(7),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        adminSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Recently Added Students',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  TextButton(
                    onPressed: () => _selectSection(1),
                    child: const Text('View all students >'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (overview.recentStudents.isEmpty)
                const Text('No students added yet.')
              else
                adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Student Name')),
                    DataColumn(label: Text('Matric Number')),
                    DataColumn(label: Text('Programme')),
                    DataColumn(label: Text('Status')),
                  ],
                  rows: overview.recentStudents.map((s) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            s.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text((s.matricNumber ?? '-').toUpperCase())),
                        DataCell(
                          Text(
                            s.programme ??
                                'Diploma in Information Technology',
                          ),
                        ),
                        DataCell(adminStatusBadge(s.status)),
                      ],
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStudentManagement() {
    final query = _studentSearchCtrl.text.trim().toLowerCase();
    final filteredStudents = _studentsResult.users.where((s) {
      if (_studentStatusFilter != 'all' && s.status != _studentStatusFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final hay = [
        s.displayName,
        s.matricNumber,
        s.contactEmail,
        s.email,
        s.programme,
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Student Management',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Manage student profiles and account information.',
                    style: TextStyle(color: AppColors.slate, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              key: const ValueKey('admin-add-student-cta'),
              style: adminPrimaryButtonStyle(),
              onPressed: () => setState(() {
                _addingStudent = true;
                _sectionCache.remove(1);
              }),
              icon: const Icon(LucideIcons.plus, size: 18),
              label: const Text('Add New Student'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Total Students',
                value: '${_studentsResult.total}',
                subtitle: 'Registered student records',
                icon: LucideIcons.users,
              ),
            ),
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Active Students',
                value: '${_studentsResult.active}',
                subtitle: 'Active student accounts',
                icon: LucideIcons.circleCheck,
              ),
            ),
            SizedBox(
              width: 245,
              child: adminStatCard(
                label: 'Inactive Students',
                value: '${_studentsResult.inactive}',
                subtitle: 'Deactivated accounts',
                icon: LucideIcons.ban,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        adminSurfaceCard(
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _studentSearchCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'Search by student name or matric number...',
                    prefixIcon: const Icon(LucideIcons.search, size: 20),
                  ),
                  onChanged: (_) => setState(() => _sectionCache.remove(1)),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  initialValue: _studentStatusFilter,
                  isExpanded: true,
                  decoration: adminInputDecoration(),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All statuses')),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(
                      value: 'inactive',
                      child: Text('Inactive'),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    _studentStatusFilter = v ?? 'all';
                    _sectionCache.remove(1);
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filteredStudents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No student records match your filter.'),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Student Name')),
                    DataColumn(label: Text('Matric Number')),
                    DataColumn(label: Text('Programme')),
                    DataColumn(label: Text('Email')),
                    DataColumn(label: Text('Account Status')),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: filteredStudents.map((s) {
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            s.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(Text((s.matricNumber ?? '-').toUpperCase())),
                        DataCell(
                          Text(
                            s.programme ??
                                'Diploma in Information Technology',
                          ),
                        ),
                        DataCell(Text(s.contactEmail ?? s.email)),
                        DataCell(adminStatusBadge(s.status)),
                        DataCell(
                          portalRowEditButton(
                            onPressed: () => setState(() {
                              _selectedStudentUid = s.uid;
                              _sectionCache.remove(1);
                            }),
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
}

class _AdminQuickActionButton extends StatelessWidget {
  const _AdminQuickActionButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.accentTint,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Color accentTint;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final bg = primary ? kAdminPrimaryBlue : const Color(0xFFF8FAFC);
    final border = primary ? kAdminPrimaryBlue : const Color(0xFFE2E8F0);
    final iconBg = primary ? Colors.white.withValues(alpha: 0.18) : accentTint;
    final iconFg = primary ? AppColors.white : accentColor;
    final titleColor = primary ? AppColors.white : AppColors.ink;
    final subtitleColor =
        primary ? const Color(0xFFDCEBFF) : AppColors.slate;

    return SizedBox(
      width: 256,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          hoverColor: primary
              ? Colors.white.withValues(alpha: 0.08)
              : const Color(0xFFEFF6FF),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: iconFg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: subtitleColor, fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
