import 'package:flutter/material.dart';

import '../../core/design_system/app_colors.dart';
import 'admin_form_modal.dart';
import 'admin_student_views.dart';

/// Remastered enterprise Audit Logs view (Super Admin only).
/// Displays KPI summary cards, Category / Role / Outcome filters, formatted
/// local timestamps, color-coded event badges, and a full Event Details modal.
class AdminAuditLogsView extends StatefulWidget {
  const AdminAuditLogsView({
    required this.logs,
    required this.onRefresh,
    super.key,
  });

  final List<Map<String, dynamic>> logs;
  final Future<void> Function() onRefresh;

  @override
  State<AdminAuditLogsView> createState() => _AdminAuditLogsViewState();
}

class _AdminAuditLogsViewState extends State<AdminAuditLogsView> {
  final _searchCtrl = TextEditingController();
  String _categoryFilter = 'all';
  String _roleFilter = 'all';
  String _outcomeFilter = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _categoryFor(Map<String, dynamic> log) {
    final explicit = (log['category'] as String? ?? '').trim();
    if (explicit.isNotEmpty) return explicit;
    final action = (log['action'] as String? ?? '').toLowerCase();
    if (action.startsWith('auth_')) return 'authentication';
    if (action.contains('support_ticket')) return 'support';
    if (action.contains('bulletin') || action.contains('calendar')) {
      return 'campus';
    }
    if (action.contains('course') ||
        action.contains('enrollment') ||
        action.contains('result') ||
        action.contains('offering')) {
      return 'academics';
    }
    return 'users';
  }

  String _outcomeFor(Map<String, dynamic> log) {
    final explicit = (log['outcome'] as String? ?? '').trim().toLowerCase();
    if (explicit == 'failure') return 'failure';
    final action = (log['action'] as String? ?? '').toLowerCase();
    if (action == 'auth_login_failed') return 'failure';
    return 'success';
  }

  @override
  Widget build(BuildContext context) {
    final allLogs = widget.logs;
    final totalCount = allLogs.length;
    final authSuccessCount = allLogs.where((l) {
      final a = (l['action'] as String? ?? '');
      return a == 'auth_sign_in' || a == 'auth_sign_out';
    }).length;
    final failedLoginCount = allLogs
        .where((l) => _outcomeFor(l) == 'failure')
        .length;
    final mutationCount = totalCount - authSuccessCount - failedLoginCount;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = allLogs.where((log) {
      if (_categoryFilter != 'all' && _categoryFor(log) != _categoryFilter) {
        return false;
      }
      if (_roleFilter != 'all' &&
          (log['actorRole'] as String? ?? '').toLowerCase() != _roleFilter) {
        return false;
      }
      if (_outcomeFilter != 'all' && _outcomeFor(log) != _outcomeFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final hay = [
        log['actorName'],
        log['actorRole'],
        log['action'],
        _eventMeta(log['action'] as String? ?? '').label,
        log['summary'],
        log['targetType'],
        log['targetId'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Audit Logs',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'PlusJakartaSans',
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Complete security and activity trail covering sign-ins, failed logins, and every Super Admin and Admin change.',
                    style: TextStyle(color: AppColors.slate, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            OutlinedButton.icon(
              onPressed: widget.onRefresh,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.ink,
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Refresh Logs'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 900;
            final cards = [
              _auditKpiCard(
                label: 'Total Events',
                value: '$totalCount',
                subtitle: 'Latest 200 recorded entries',
                icon: Icons.history_rounded,
                iconBg: const Color(0xFFEFF6FF),
                iconColor: kAdminPrimaryBlue,
              ),
              _auditKpiCard(
                label: 'Admin Changes',
                value: '$mutationCount',
                subtitle: 'Creates, edits & deletions',
                icon: Icons.edit_note_rounded,
                iconBg: const Color(0xFFEEF2FF),
                iconColor: const Color(0xFF4F46E5),
              ),
              _auditKpiCard(
                label: 'Sign-Ins & Sign-Outs',
                value: '$authSuccessCount',
                subtitle: 'Verified portal sessions',
                icon: Icons.login_rounded,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF059669),
              ),
              _auditKpiCard(
                label: 'Failed Logins',
                value: '$failedLoginCount',
                subtitle: failedLoginCount > 0
                    ? 'Review rejected sign-in attempts'
                    : 'No failed attempts recorded',
                icon: Icons.gpp_maybe_outlined,
                iconBg: failedLoginCount > 0
                    ? const Color(0xFFFEF2F2)
                    : const Color(0xFFF1F5F9),
                iconColor: failedLoginCount > 0
                    ? const Color(0xFFDC2626)
                    : AppColors.slate,
                highlightDanger: failedLoginCount > 0,
              ),
            ];
            if (compact) {
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: cards
                    .map((c) => SizedBox(width: 260, child: c))
                    .toList(),
              );
            }
            return Row(
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 14),
                  Expanded(child: cards[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        adminSurfaceCard(
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 340,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'Search actor, event, or summary...',
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: _searchCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () => setState(_searchCtrl.clear),
                            icon: const Icon(Icons.close, size: 17),
                          ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              SizedBox(
                width: 205,
                child: PortalDropdownField<String>(
                  value: _categoryFilter,
                  options: const [
                    PortalDropdownOption(
                      value: 'all',
                      label: 'All Categories',
                    ),
                    PortalDropdownOption(
                      value: 'authentication',
                      label: 'Authentication',
                    ),
                    PortalDropdownOption(
                      value: 'users',
                      label: 'Users & Accounts',
                    ),
                    PortalDropdownOption(
                      value: 'academics',
                      label: 'Academics & Classes',
                    ),
                    PortalDropdownOption(
                      value: 'campus',
                      label: 'Bulletins & Calendar',
                    ),
                    PortalDropdownOption(
                      value: 'support',
                      label: 'Support Tickets',
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _categoryFilter = v ?? 'all'),
                ),
              ),
              SizedBox(
                width: 165,
                child: PortalDropdownField<String>(
                  value: _roleFilter,
                  options: const [
                    PortalDropdownOption(value: 'all', label: 'All Roles'),
                    PortalDropdownOption(
                      value: 'super_admin',
                      label: 'Super Admin',
                    ),
                    PortalDropdownOption(value: 'admin', label: 'Admin'),
                  ],
                  onChanged: (v) => setState(() => _roleFilter = v ?? 'all'),
                ),
              ),
              SizedBox(
                width: 165,
                child: PortalDropdownField<String>(
                  value: _outcomeFilter,
                  options: const [
                    PortalDropdownOption(value: 'all', label: 'All Outcomes'),
                    PortalDropdownOption(value: 'success', label: 'Success'),
                    PortalDropdownOption(value: 'failure', label: 'Failed'),
                  ],
                  onChanged: (v) =>
                      setState(() => _outcomeFilter = v ?? 'all'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        adminSurfaceCard(
          padding: EdgeInsets.zero,
          child: filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No audit log entries match the selected filters.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : adminFullWidthTable(
                  columns: const [
                    DataColumn(label: Text('Date & Time')),
                    DataColumn(label: Text('Actor')),
                    DataColumn(label: Text('Role')),
                    DataColumn(label: Text('Event')),
                    DataColumn(label: Text('Summary')),
                    DataColumn(label: Text('Details')),
                  ],
                  rows: filtered.map((log) {
                    final action = (log['action'] as String?) ?? '';
                    final meta = _eventMeta(action);
                    final role = (log['actorRole'] as String?) ?? 'admin';
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            _formatLocalTimestamp(log['createdAt'] as String?),
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            (log['actorName'] as String?) ?? '-',
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        DataCell(_roleBadge(role)),
                        DataCell(_eventBadge(meta)),
                        DataCell(
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: Text(
                              (log['summary'] as String?) ?? '-',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 2,
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          TextButton(
                            onPressed: () => _showDetailsModal(context, log),
                            child: const Text('Inspect'),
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

  Widget _auditKpiCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    bool highlightDanger = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlightDanger
              ? const Color(0xFFFCA5A5)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.slate,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    color: highlightDanger
                        ? const Color(0xFFB91C1C)
                        : AppColors.ink,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'PlusJakartaSans',
                  ),
                ),
                Text(
                  subtitle,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.slate, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _roleBadge(String role) {
    final isSuper = role == 'super_admin';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isSuper ? const Color(0xFFEEF2FF) : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        isSuper ? 'Super Admin' : 'Admin',
        style: TextStyle(
          color: isSuper ? const Color(0xFF4338CA) : kAdminPrimaryBlue,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _eventBadge(_AuditEventMeta meta) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: meta.bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(meta.icon, size: 13, color: meta.fg),
          const SizedBox(width: 5),
          Text(
            meta.label,
            style: TextStyle(
              color: meta.fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showDetailsModal(
    BuildContext context,
    Map<String, dynamic> log,
  ) async {
    final action = (log['action'] as String?) ?? '';
    final meta = _eventMeta(action);
    final outcome = _outcomeFor(log);
    final role = (log['actorRole'] as String?) ?? 'admin';
    final category = _categoryFor(log);

    await showAdminFormModal<void>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Audit Event Details',
        subtitle: meta.label,
        icon: meta.icon,
        primaryLabel: 'Close',
        cancelLabel: 'Dismiss',
        maxWidth: 560,
        onSubmit: () => Navigator.pop(ctx),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminFormSection(
              title: 'Event Summary',
              subtitle: _formatLocalTimestamp(log['createdAt'] as String?),
              icon: Icons.description_outlined,
              child: Text(
                (log['summary'] as String?) ?? '-',
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 14),
            AdminFormSection(
              title: 'Metadata',
              icon: Icons.info_outline,
              child: Column(
                children: [
                  _detailRow('Actor', (log['actorName'] as String?) ?? '-'),
                  _detailRow(
                    'Role',
                    role == 'super_admin' ? 'Super Admin' : 'Admin',
                  ),
                  _detailRow('Category', _categoryLabel(category)),
                  _detailRow(
                    'Outcome',
                    outcome == 'failure' ? 'Failed' : 'Success',
                  ),
                  _detailRow(
                    'Target Type',
                    (log['targetType'] as String?) ?? '-',
                  ),
                  _detailRow('Target ID', (log['targetId'] as String?) ?? '-'),
                  _detailRow(
                    'Event ID',
                    (log['id'] as String?) ?? '-',
                    isLast: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.slate,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '-' : value,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _categoryLabel(String category) => switch (category) {
    'authentication' => 'Authentication',
    'users' => 'Users & Accounts',
    'academics' => 'Academics & Classes',
    'campus' => 'Bulletins & Calendar',
    'support' => 'Support Tickets',
    _ => category,
  };
}

class _AuditEventMeta {
  const _AuditEventMeta({
    required this.label,
    required this.icon,
    required this.bg,
    required this.fg,
  });

  final String label;
  final IconData icon;
  final Color bg;
  final Color fg;
}

_AuditEventMeta _eventMeta(String action) {
  switch (action) {
    case 'auth_sign_in':
      return const _AuditEventMeta(
        label: 'Sign In',
        icon: Icons.login_rounded,
        bg: Color(0xFFECFDF5),
        fg: Color(0xFF047857),
      );
    case 'auth_sign_out':
      return const _AuditEventMeta(
        label: 'Sign Out',
        icon: Icons.logout_rounded,
        bg: Color(0xFFF1F5F9),
        fg: Color(0xFF475569),
      );
    case 'auth_login_failed':
      return const _AuditEventMeta(
        label: 'Login Failed',
        icon: Icons.gpp_bad_outlined,
        bg: Color(0xFFFEF2F2),
        fg: Color(0xFFB91C1C),
      );
    case 'create_student':
      return const _AuditEventMeta(
        label: 'Student Created',
        icon: Icons.person_add_outlined,
        bg: Color(0xFFEFF6FF),
        fg: kAdminPrimaryBlue,
      );
    case 'update_student_profile':
      return const _AuditEventMeta(
        label: 'Student Updated',
        icon: Icons.edit_outlined,
        bg: Color(0xFFEFF6FF),
        fg: kAdminPrimaryBlue,
      );
    case 'create_lecturer':
      return const _AuditEventMeta(
        label: 'Lecturer Created',
        icon: Icons.school_outlined,
        bg: Color(0xFFEEF2FF),
        fg: Color(0xFF4338CA),
      );
    case 'create_admin':
      return const _AuditEventMeta(
        label: 'Admin Created',
        icon: Icons.admin_panel_settings_outlined,
        bg: Color(0xFFEEF2FF),
        fg: Color(0xFF4338CA),
      );
    case 'delete_admin':
      return const _AuditEventMeta(
        label: 'Admin Deleted',
        icon: Icons.person_remove_outlined,
        bg: Color(0xFFFEF2F2),
        fg: Color(0xFFB91C1C),
      );
    case 'reset_admin_password':
    case 'reset_user_password':
      return const _AuditEventMeta(
        label: 'Password Reset',
        icon: Icons.key_outlined,
        bg: Color(0xFFFFFBEB),
        fg: Color(0xFFB45309),
      );
    case 'update_user_status':
      return const _AuditEventMeta(
        label: 'Status Updated',
        icon: Icons.toggle_on_outlined,
        bg: Color(0xFFFFFBEB),
        fg: Color(0xFFB45309),
      );
    case 'upsert_course':
      return const _AuditEventMeta(
        label: 'Course Saved',
        icon: Icons.menu_book_outlined,
        bg: Color(0xFFECFDF5),
        fg: Color(0xFF047857),
      );
    case 'upsert_course_offering':
      return const _AuditEventMeta(
        label: 'Class Slot Saved',
        icon: Icons.calendar_today_outlined,
        bg: Color(0xFFECFDF5),
        fg: Color(0xFF047857),
      );
    case 'assign_enrollment':
    case 'update_enrollment_status':
      return const _AuditEventMeta(
        label: 'Enrollment Updated',
        icon: Icons.assignment_turned_in_outlined,
        bg: Color(0xFFEFF6FF),
        fg: kAdminPrimaryBlue,
      );
    case 'upsert_academic_result':
      return const _AuditEventMeta(
        label: 'Result Saved',
        icon: Icons.bar_chart_outlined,
        bg: Color(0xFFEEF2FF),
        fg: Color(0xFF4338CA),
      );
    case 'upsert_bulletin':
      return const _AuditEventMeta(
        label: 'Bulletin Saved',
        icon: Icons.campaign_outlined,
        bg: Color(0xFFF5F3FF),
        fg: Color(0xFF6D28D9),
      );
    case 'upsert_calendar_event':
      return const _AuditEventMeta(
        label: 'Calendar Saved',
        icon: Icons.event_note_outlined,
        bg: Color(0xFFF5F3FF),
        fg: Color(0xFF6D28D9),
      );
    case 'update_support_ticket':
      return const _AuditEventMeta(
        label: 'Ticket Updated',
        icon: Icons.support_agent_outlined,
        bg: Color(0xFFF0FDFA),
        fg: Color(0xFF0F766E),
      );
    default:
      if (action.startsWith('delete_')) {
        return const _AuditEventMeta(
          label: 'Record Deleted',
          icon: Icons.delete_outline,
          bg: Color(0xFFFEF2F2),
          fg: Color(0xFFB91C1C),
        );
      }
      final fallback = action
          .replaceAll('_', ' ')
          .split(' ')
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
      return _AuditEventMeta(
        label: fallback.isEmpty ? 'Activity' : fallback,
        icon: Icons.history_outlined,
        bg: const Color(0xFFF1F5F9),
        fg: const Color(0xFF475569),
      );
  }
}

String _formatLocalTimestamp(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '-';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour >= 12 ? 'PM' : 'AM';
  return '${local.day.toString().padLeft(2, '0')} ${months[local.month - 1]} ${local.year} · $hour12:$minute $period';
}
