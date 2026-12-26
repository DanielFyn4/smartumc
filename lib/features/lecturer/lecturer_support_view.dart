import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/authentication/auth_user.dart';
import '../../core/design_system/app_colors.dart';
import '../admin/admin_form_modal.dart';
import '../student/portal/student_portal_models.dart';
import '../student/portal/student_portal_repository.dart';
import 'lecturer_widgets.dart';

/// Lecturer Help & Technical Support workspace.
/// Allows lecturers to submit technical or class support tickets directly to
/// the Admin / Super Admin portal and track live ticket statuses & replies.
class LecturerSupportView extends StatefulWidget {
  const LecturerSupportView({
    required this.user,
    required this.portalRepository,
    super.key,
  });

  final AuthUser user;
  final StudentPortalRepository portalRepository;

  @override
  State<LecturerSupportView> createState() => _LecturerSupportViewState();
}

class _LecturerSupportViewState extends State<LecturerSupportView> {
  final _formKey = GlobalKey<FormState>();
  final _subjectCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();

  String _category = 'QR Attendance';
  String _priority = 'medium';
  bool _submitting = false;
  String? _statusMessage;
  bool _statusIsError = false;

  late Stream<List<StudentSupportTicket>> _ticketsStream =
      widget.portalRepository.watchSupportTickets(widget.user.uid);

  @override
  void didUpdateWidget(covariant LecturerSupportView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid ||
        oldWidget.portalRepository != widget.portalRepository) {
      _ticketsStream =
          widget.portalRepository.watchSupportTickets(widget.user.uid);
    }
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _descriptionCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final code = await widget.portalRepository.submitSupportTicket(
        subject: _subjectCtrl.text.trim(),
        description: _descriptionCtrl.text.trim(),
        category: _category,
        priority: _priority,
      );
      if (!mounted) return;
      _subjectCtrl.clear();
      _descriptionCtrl.clear();
      setState(() {
        _category = 'QR Attendance';
        _priority = 'medium';
        _statusMessage =
            'Ticket $code submitted. Campus administration will review and reply shortly.';
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Unable to submit support ticket: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Help & Technical Support',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            fontFamily: 'PlusJakartaSans',
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Report a technical issue, QR session problem, or course roster request directly to the Administration Portal.',
          style: TextStyle(color: AppColors.slate, fontSize: 14),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 960;
            if (!isWide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildFormCard(),
                  const SizedBox(height: 20),
                  _buildTicketsCard(),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: _buildFormCard()),
                const SizedBox(width: 20),
                Expanded(flex: 6, child: _buildTicketsCard()),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildFormCard() {
    return lecturerCard(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(
                  LucideIcons.lifeBuoy,
                  color: kLecturerPrimaryBlue,
                  size: 20,
                ),
                SizedBox(width: 10),
                Text(
                  'File a Support Ticket',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'PlusJakartaSans',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Tickets are routed directly to campus administrators for follow-up.',
              style: TextStyle(color: AppColors.slate, fontSize: 12.5),
            ),
            const SizedBox(height: 18),
            AdminModalRow(
              left: AdminLabeledField(
                label: 'Category',
                requiredField: true,
                child: PortalDropdownField<String>(
                  key: const ValueKey('lecturer-ticket-category'),
                  value: _category,
                  options: const [
                    PortalDropdownOption(
                      value: 'QR Attendance',
                      label: 'QR Attendance',
                    ),
                    PortalDropdownOption(
                      value: 'Technical',
                      label: 'Technical Issue',
                    ),
                    PortalDropdownOption(
                      value: 'Account Access',
                      label: 'Account Access',
                    ),
                    PortalDropdownOption(
                      value: 'Academic Results',
                      label: 'Academic Results',
                    ),
                    PortalDropdownOption(
                      value: 'Registration',
                      label: 'Course / Roster',
                    ),
                    PortalDropdownOption(value: 'Other', label: 'Other'),
                  ],
                  onChanged: (v) =>
                      setState(() => _category = v ?? 'QR Attendance'),
                ),
              ),
              right: AdminLabeledField(
                label: 'Priority',
                child: PortalDropdownField<String>(
                  key: const ValueKey('lecturer-ticket-priority'),
                  value: _priority,
                  options: const [
                    PortalDropdownOption(value: 'low', label: 'Low'),
                    PortalDropdownOption(value: 'medium', label: 'Medium'),
                    PortalDropdownOption(value: 'high', label: 'High'),
                  ],
                  onChanged: (v) => setState(() => _priority = v ?? 'medium'),
                ),
              ),
            ),
            const SizedBox(height: 14),
            AdminLabeledField(
              label: 'Subject',
              requiredField: true,
              child: TextFormField(
                key: const ValueKey('lecturer-ticket-subject'),
                controller: _subjectCtrl,
                decoration: adminInputDecoration(
                  hintText: 'Brief summary of the issue...',
                ),
                validator: (v) => (v == null || v.trim().length < 4)
                    ? 'Enter a short subject (at least 4 characters).'
                    : null,
              ),
            ),
            const SizedBox(height: 14),
            AdminLabeledField(
              label: 'Description',
              requiredField: true,
              child: TextFormField(
                key: const ValueKey('lecturer-ticket-description'),
                controller: _descriptionCtrl,
                minLines: 4,
                maxLines: 6,
                decoration: adminInputDecoration(
                  hintText:
                      'Describe what happened, the course/session affected, and any steps to reproduce.',
                ),
                validator: (v) => (v == null || v.trim().length < 10)
                    ? 'Please provide at least 10 characters of detail.'
                    : null,
              ),
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? kLecturerRedBg
                      : const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _statusIsError
                        ? kLecturerRedBorder
                        : const Color(0xFFA7F3D0),
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _statusIsError
                        ? const Color(0xFFB91C1C)
                        : const Color(0xFF047857),
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const ValueKey('lecturer-ticket-submit'),
                style: lecturerPrimaryButtonStyle(),
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.white,
                        ),
                      )
                    : const Icon(LucideIcons.send, size: 17),
                label: Text(_submitting ? 'Submitting...' : 'Submit Ticket'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketsCard() {
    return lecturerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                LucideIcons.ticket,
                color: kLecturerPrimaryBlue,
                size: 20,
              ),
              SizedBox(width: 10),
              Text(
                'My Submitted Tickets',
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'PlusJakartaSans',
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Status updates and administrator replies appear here automatically.',
            style: TextStyle(color: AppColors.slate, fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          StreamBuilder<List<StudentSupportTicket>>(
            stream: _ticketsStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final tickets = snapshot.data ?? const [];
              if (tickets.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kLecturerBorder),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        LucideIcons.inbox,
                        size: 32,
                        color: AppColors.slate,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'No support tickets yet',
                        style: TextStyle(
                          color: AppColors.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Use the form on the left to submit a technical or class support request.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.slate, fontSize: 12.5),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                children: [
                  for (var i = 0; i < tickets.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _ticketTile(tickets[i]),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _ticketTile(StudentSupportTicket ticket) {
    final (bg, fg, statusLabel) = switch (ticket.status) {
      'resolved' => (
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
        'Resolved',
      ),
      'in_progress' => (
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        'In Progress',
      ),
      _ => (
        const Color(0xFFFEF2F2),
        const Color(0xFFB91C1C),
        'Open',
      ),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kLecturerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                ticket.ticketCode,
                style: const TextStyle(
                  color: kLecturerPrimaryBlue,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  ticket.category,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: fg,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            ticket.subject,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            ticket.description,
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          if (ticket.resolutionNote != null &&
              ticket.resolutionNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Admin Reply',
                    style: TextStyle(
                      color: kLecturerPrimaryBlue,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ticket.resolutionNote!,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
