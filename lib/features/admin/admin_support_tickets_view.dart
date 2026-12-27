import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/design_system/app_colors.dart';
import 'admin_form_modal.dart';
import 'admin_repository.dart';
import 'admin_student_views.dart';

/// Dedicated Support Tickets workspace for Super Admin and Admin roles.
/// Surfaces student and lecturer support/technical tickets end-to-end,
/// allowing status/priority triage and official resolution replies.
class AdminSupportTicketsView extends StatefulWidget {
  const AdminSupportTicketsView({
    required this.tickets,
    required this.repository,
    required this.onRefresh,
    super.key,
  });

  final List<Map<String, dynamic>> tickets;
  final AdminRepository repository;
  final Future<void> Function() onRefresh;

  @override
  State<AdminSupportTicketsView> createState() =>
      _AdminSupportTicketsViewState();
}

class _AdminSupportTicketsViewState extends State<AdminSupportTicketsView> {
  final _searchCtrl = TextEditingController();
  final Set<String> _selectedIds = {};
  String _statusFilter = 'all';
  String _roleFilter = 'all';
  bool _clearing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  String _formatDate(dynamic raw) {
    final dt = _parseTimestamp(raw);
    if (dt == null) return '-';
    final local = dt.toLocal();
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

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.tickets]
      ..sort((a, b) {
        final aDt = _parseTimestamp(a['createdAt']);
        final bDt = _parseTimestamp(b['createdAt']);
        if (aDt == null && bDt == null) return 0;
        if (aDt == null) return 1;
        if (bDt == null) return -1;
        return bDt.compareTo(aDt);
      });

    final totalCount = sorted.length;
    final openCount = sorted
        .where((t) => (t['status'] as String? ?? 'open') == 'open')
        .length;
    final inProgressCount = sorted
        .where((t) => (t['status'] as String? ?? '') == 'in_progress')
        .length;
    final resolvedCount = sorted
        .where((t) => (t['status'] as String? ?? '') == 'resolved')
        .length;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = sorted.where((t) {
      final status = (t['status'] as String? ?? 'open').toLowerCase();
      final role = (t['requesterRole'] as String? ?? 'student').toLowerCase();
      if (_statusFilter != 'all' && status != _statusFilter) return false;
      if (_roleFilter != 'all' && role != _roleFilter) return false;
      if (query.isEmpty) return true;
      final hay = [
        t['ticketCode'],
        t['subject'],
        t['category'],
        t['description'],
        t['requesterName'],
        t['requesterRole'],
      ].whereType<String>().join(' ').toLowerCase();
      return hay.contains(query);
    }).toList();

    final visibleIds = filtered
        .map((t) => (t['id'] as String?) ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
    final selectedVisibleCount = visibleIds
        .where(_selectedIds.contains)
        .length;
    final allVisibleSelected =
        visibleIds.isNotEmpty && selectedVisibleCount == visibleIds.length;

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
                    'Support Tickets',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'PlusJakartaSans',
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Review, resolve, or clear technical issues and campus support requests filed by students and lecturers.',
                    style: TextStyle(color: AppColors.slate, fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (_selectedIds.isNotEmpty)
                  FilledButton.icon(
                    key: const ValueKey('admin-clear-selected-tickets'),
                    onPressed: _clearing
                        ? null
                        : () => _confirmClearTickets(
                            context,
                            _selectedIds.toList(),
                          ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: AppColors.white,
                      minimumSize: const Size(0, 42),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(LucideIcons.trash2, size: 16),
                    label: Text('Clear Selected (${_selectedIds.length})'),
                  ),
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
                  icon: const Icon(LucideIcons.refreshCw, size: 17),
                  label: const Text('Refresh Tickets'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 900;
            final cards = [
              _kpiCard(
                label: 'Total Tickets',
                value: '$totalCount',
                subtitle: 'All student & lecturer tickets',
                icon: LucideIcons.lifeBuoy,
                iconBg: const Color(0xFFEFF6FF),
                iconColor: kAdminPrimaryBlue,
              ),
              _kpiCard(
                label: 'Open',
                value: '$openCount',
                subtitle: 'Awaiting initial response',
                icon: LucideIcons.mailWarning,
                iconBg: const Color(0xFFFEF2F2),
                iconColor: const Color(0xFFDC2626),
              ),
              _kpiCard(
                label: 'In Progress',
                value: '$inProgressCount',
                subtitle: 'Currently being investigated',
                icon: LucideIcons.clock,
                iconBg: const Color(0xFFFFFBEB),
                iconColor: const Color(0xFFD97706),
              ),
              _kpiCard(
                label: 'Resolved',
                value: '$resolvedCount',
                subtitle: 'Completed with reply',
                icon: LucideIcons.circleCheck,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF059669),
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
                    hintText: 'Search by code, subject, category, or sender...',
                    prefixIcon: const Icon(LucideIcons.search, size: 19),
                    suffixIcon: _searchCtrl.text.isEmpty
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
                width: 180,
                child: PortalDropdownField<String>(
                  value: _statusFilter,
                  options: const [
                    PortalDropdownOption(value: 'all', label: 'All Statuses'),
                    PortalDropdownOption(value: 'open', label: 'Open'),
                    PortalDropdownOption(
                      value: 'in_progress',
                      label: 'In Progress',
                    ),
                    PortalDropdownOption(value: 'resolved', label: 'Resolved'),
                  ],
                  onChanged: (v) => setState(() => _statusFilter = v ?? 'all'),
                ),
              ),
              SizedBox(
                width: 175,
                child: PortalDropdownField<String>(
                  value: _roleFilter,
                  options: const [
                    PortalDropdownOption(value: 'all', label: 'All Senders'),
                    PortalDropdownOption(value: 'student', label: 'Students'),
                    PortalDropdownOption(value: 'lecturer', label: 'Lecturers'),
                  ],
                  onChanged: (v) => setState(() => _roleFilter = v ?? 'all'),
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
                      'No support tickets match the selected filters.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : adminFullWidthTable(
                  columns: [
                    DataColumn(
                      label: Checkbox(
                        key: const ValueKey('admin-tickets-select-all'),
                        value: allVisibleSelected,
                        onChanged: (checked) {
                          setState(() {
                            if (checked == true) {
                              _selectedIds.addAll(visibleIds);
                            } else {
                              _selectedIds.removeAll(visibleIds);
                            }
                          });
                        },
                      ),
                    ),
                    const DataColumn(label: Text('Code')),
                    const DataColumn(label: Text('Subject & Category')),
                    const DataColumn(label: Text('Submitted By')),
                    const DataColumn(label: Text('Priority')),
                    const DataColumn(label: Text('Status')),
                    const DataColumn(label: Text('Submitted')),
                    const DataColumn(label: Text('Action')),
                  ],
                  rows: filtered.map((ticket) {
                    final ticketId = (ticket['id'] as String?) ?? '';
                    final code = (ticket['ticketCode'] as String?) ?? '-';
                    final subject = (ticket['subject'] as String?) ?? 'Issue';
                    final category =
                        (ticket['category'] as String?) ?? 'Technical';
                    final requesterName =
                        (ticket['requesterName'] as String?) ?? 'User';
                    final requesterRole =
                        (ticket['requesterRole'] as String?) ?? 'student';
                    final priority =
                        (ticket['priority'] as String?) ?? 'medium';
                    final status = (ticket['status'] as String?) ?? 'open';
                    final isSelected = _selectedIds.contains(ticketId);

                    return DataRow(
                      cells: [
                        DataCell(
                          Checkbox(
                            key: ValueKey('ticket-select-$ticketId'),
                            value: isSelected,
                            onChanged: ticketId.isEmpty
                                ? null
                                : (checked) {
                                    setState(() {
                                      if (checked == true) {
                                        _selectedIds.add(ticketId);
                                      } else {
                                        _selectedIds.remove(ticketId);
                                      }
                                    });
                                  },
                          ),
                        ),
                        DataCell(
                          Text(
                            code,
                            style: const TextStyle(
                              color: kAdminPrimaryBlue,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        DataCell(
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 260),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  subject,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  category,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.slate,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        DataCell(
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                requesterName,
                                style: const TextStyle(
                                  color: AppColors.ink,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              _rolePill(requesterRole),
                            ],
                          ),
                        ),
                        DataCell(_priorityPill(priority)),
                        DataCell(_statusPill(status)),
                        DataCell(
                          Text(
                            _formatDate(ticket['createdAt']),
                            style: const TextStyle(
                              color: AppColors.slate,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    _openReviewModal(context, ticket),
                                child: const Text('Review & Reply'),
                              ),
                              if (ticketId.isNotEmpty)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFB91C1C),
                                  ),
                                  onPressed: _clearing
                                      ? null
                                      : () => _confirmClearTickets(
                                          context,
                                          [ticketId],
                                        ),
                                  child: const Text('Clear'),
                                ),
                            ],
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

  Future<void> _openReviewModal(
    BuildContext context,
    Map<String, dynamic> ticket,
  ) async {
    final ticketId = (ticket['id'] as String?) ?? '';
    final code = (ticket['ticketCode'] as String?) ?? ticketId;
    final subject = (ticket['subject'] as String?) ?? 'Support Ticket';
    final category = (ticket['category'] as String?) ?? 'Technical';
    final description = (ticket['description'] as String?) ?? '';
    final requesterName = (ticket['requesterName'] as String?) ?? 'User';
    final requesterRole = (ticket['requesterRole'] as String?) ?? 'student';

    var status = (ticket['status'] as String?) ?? 'open';
    var priority = (ticket['priority'] as String?) ?? 'medium';
    final noteCtrl = TextEditingController(
      text: (ticket['resolutionNote'] as String?) ?? '',
    );

    final save = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AdminFormModal(
          title: 'Ticket $code',
          subtitle: '$subject · $category',
          icon: LucideIcons.lifeBuoy,
          primaryLabel: 'Save Update',
          maxWidth: 620,
          onSubmit: () => Navigator.pop(ctx, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminFormSection(
                title: 'Submitted by $requesterName',
                subtitle:
                    '${_roleLabel(requesterRole)} · ${_formatDate(ticket['createdAt'])}',
                icon: LucideIcons.userRound,
                child: Text(
                  description.isEmpty ? 'No description provided.' : description,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 13.5,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Ticket Status',
                  requiredField: true,
                  child: PortalDropdownField<String>(
                    value: status,
                    options: const [
                      PortalDropdownOption(value: 'open', label: 'Open'),
                      PortalDropdownOption(
                        value: 'in_progress',
                        label: 'In Progress',
                      ),
                      PortalDropdownOption(
                        value: 'resolved',
                        label: 'Resolved',
                      ),
                    ],
                    onChanged: (v) => setLocal(() => status = v ?? 'open'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Priority',
                  child: PortalDropdownField<String>(
                    value: priority,
                    options: const [
                      PortalDropdownOption(value: 'low', label: 'Low'),
                      PortalDropdownOption(value: 'medium', label: 'Medium'),
                      PortalDropdownOption(value: 'high', label: 'High'),
                    ],
                    onChanged: (v) => setLocal(() => priority = v ?? 'medium'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Admin Reply / Resolution Note',
                child: TextField(
                  controller: noteCtrl,
                  minLines: 3,
                  maxLines: 5,
                  decoration: adminInputDecoration(
                    hintText:
                        'Write a clear response or fix summary. The sender will see this reply immediately.',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      if (save == true && ticketId.isNotEmpty) {
        await widget.repository.updateSupportTicket({
          'ticketId': ticketId,
          'status': status,
          'priority': priority,
          if (noteCtrl.text.trim().isNotEmpty)
            'resolutionNote': noteCtrl.text.trim(),
        });
        await widget.onRefresh();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Updated ticket $code ($status).')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to update ticket: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([noteCtrl]);
    }
  }

  Widget _kpiCard({
    required String label,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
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
                  style: const TextStyle(
                    color: AppColors.ink,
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

  String _roleLabel(String role) => switch (role) {
    'lecturer' => 'Lecturer',
    'super_admin' => 'Super Admin',
    'admin' => 'Admin',
    _ => 'Student',
  };

  Future<void> _confirmClearTickets(
    BuildContext context,
    List<String> ticketIds,
  ) async {
    if (ticketIds.isEmpty) return;
    final count = ticketIds.length;
    final confirmed = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: count == 1 ? 'Clear Support Ticket' : 'Clear $count Support Tickets',
        subtitle:
            'Permanently remove ${count == 1 ? 'this ticket' : 'these $count tickets'} across Admin, Student, and Lecturer portals?',
        icon: LucideIcons.trash2,
        primaryLabel: 'Clear Tickets',
        maxWidth: 480,
        onSubmit: () => Navigator.pop(ctx, true),
        child: const Text(
          'Cleared tickets are permanently deleted for both administrators and the students or lecturers who submitted them, and an audit log entry is recorded.',
          style: TextStyle(
            color: AppColors.slate,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await widget.repository.deleteSupportTickets(ticketIds);
      if (!mounted) return;
      setState(() {
        _selectedIds.removeAll(ticketIds);
        _clearing = false;
      });
      await widget.onRefresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cleared $count support ticket${count == 1 ? '' : 's'}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _clearing = false);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to clear support tickets: $e')),
        );
      }
    }
  }

  Widget _rolePill(String role) {
    return Text(
      _roleLabel(role),
      style: const TextStyle(
        color: AppColors.slate,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _priorityPill(String priority) {
    final (fg, label) = switch (priority) {
      'high' => (const Color(0xFFB91C1C), 'High'),
      'low' => (AppColors.slate, 'Low'),
      _ => (AppColors.ink, 'Medium'),
    };
    return Text(
      label,
      style: TextStyle(
        color: fg,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _statusPill(String status) {
    final (fg, label) = switch (status) {
      'resolved' => (AppColors.ink, 'Resolved'),
      'in_progress' => (AppColors.slate, 'In Progress'),
      _ => (const Color(0xFFB91C1C), 'Open'),
    };
    return Text(
      label,
      style: TextStyle(
        color: fg,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}
