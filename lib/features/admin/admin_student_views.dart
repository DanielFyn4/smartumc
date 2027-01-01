import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/media/web_file_picker.dart';
import 'admin_form_modal.dart';
import 'admin_models.dart';
import 'admin_repository.dart';

const kAdminPrimaryBlue = Color(0xFF1A6EBF);

ButtonStyle adminPrimaryButtonStyle() => FilledButton.styleFrom(
      backgroundColor: kAdminPrimaryBlue,
      foregroundColor: AppColors.white,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );

Widget adminSurfaceCard({
  required Widget child,
  EdgeInsetsGeometry padding = const EdgeInsets.all(20),
}) {
  return Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: child,
  );
}

/// Full-width styled DataTable with a subtle #F8FAFC header strip.
Widget adminFullWidthTable({
  required List<DataColumn> columns,
  required List<DataRow> rows,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: DataTable(
              headingRowColor: const WidgetStatePropertyAll(Color(0xFFF8FAFC)),
              headingRowHeight: 46,
              dataRowMinHeight: 54,
              dataRowMaxHeight: 62,
              horizontalMargin: 20,
              columnSpacing: 26,
              dividerThickness: 1,
              headingTextStyle: const TextStyle(
                color: Color(0xFF475569),
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
              columns: columns,
              rows: rows,
            ),
          ),
        ),
      );
    },
  );
}

Widget adminStatCard({
  required String label,
  required String value,
  required String subtitle,
  required IconData icon,
}) {
  return adminSurfaceCard(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  color: AppColors.slate,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Icon(icon, size: 18, color: kAdminPrimaryBlue),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 28,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: AppColors.slate, fontSize: 12),
        ),
      ],
    ),
  );
}

Widget adminStatusBadge(String status) {
  final normalized = status.trim().toLowerCase();
  final label = normalized.isEmpty
      ? '-'
      : normalized
            .replaceAll('_', ' ')
            .split(' ')
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');

  final (Color fg, Color bg, Color border) = switch (normalized) {
    'active' || 'enrolled' || 'published' || 'resolved' || 'pass' => (
      const Color(0xFF047857),
      const Color(0xFFECFDF5),
      const Color(0xFFA7F3D0),
    ),
    'inactive' ||
    'rejected' ||
    'dropped' ||
    'archived' ||
    'conflict' ||
    'suspended' ||
    'withdrawn' ||
    'fail' => (
      const Color(0xFFB91C1C),
      const Color(0xFFFEF2F2),
      const Color(0xFFFECACA),
    ),
    'pending' || 'draft' || 'scheduled' || 'in_progress' || 'on_leave' => (
      const Color(0xFFB45309),
      const Color(0xFFFFFBEB),
      const Color(0xFFFDE68A),
    ),
    'open' => (
      const Color(0xFF1D4ED8),
      const Color(0xFFEFF6FF),
      const Color(0xFFBFDBFE),
    ),
    _ => (
      const Color(0xFF334155),
      const Color(0xFFF1F5F9),
      const Color(0xFFE2E8F0),
    ),
  };

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ],
    ),
  );
}

/// Add New Student form matching PDF Page 13 with synthetic password provisioning.
class AdminAddStudentView extends StatefulWidget {
  const AdminAddStudentView({
    required this.repository,
    required this.semesters,
    required this.onCancel,
    required this.onSaved,
    super.key,
  });

  final AdminRepository repository;
  final List<Map<String, dynamic>> semesters;
  final VoidCallback onCancel;
  final ValueChanged<Map<String, dynamic>> onSaved;

  @override
  State<AdminAddStudentView> createState() => _AdminAddStudentViewState();
}

class _AdminAddStudentViewState extends State<AdminAddStudentView> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _matricCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _icCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _sponsorCtrl = TextEditingController();
  final _guardianNameCtrl = TextEditingController();
  final _guardianRelCtrl = TextEditingController();
  final _guardianPhoneCtrl = TextEditingController();
  final _guardianEmailCtrl = TextEditingController();
  final _guardian2NameCtrl = TextEditingController();
  final _guardian2RelCtrl = TextEditingController();
  final _guardian2PhoneCtrl = TextEditingController();
  final _guardian2EmailCtrl = TextEditingController();

  String _programme = 'Diploma in Information Technology';
  String _academicStatus = 'enrolled';
  String _accountStatus = 'active';
  String? _semesterId;
  String? _avatarDataUrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.semesters.isNotEmpty) {
      _semesterId = widget.semesters.first['id'] as String?;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _matricCtrl.dispose();
    _passwordCtrl.dispose();
    _icCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _sponsorCtrl.dispose();
    _guardianNameCtrl.dispose();
    _guardianRelCtrl.dispose();
    _guardianPhoneCtrl.dispose();
    _guardianEmailCtrl.dispose();
    _guardian2NameCtrl.dispose();
    _guardian2RelCtrl.dispose();
    _guardian2PhoneCtrl.dispose();
    _guardian2EmailCtrl.dispose();
    super.dispose();
  }

  void _generateSyntheticPassword() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rng = Random.secure();
    final suffix = List.generate(8, (_) => chars[rng.nextInt(chars.length)]).join();
    setState(() => _passwordCtrl.text = 'Umc!$suffix');
  }

  Future<void> _submit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.repository.createSyntheticStudent({
        'displayName': _nameCtrl.text.trim(),
        'matricNumber': _matricCtrl.text.trim(),
        'password': _passwordCtrl.text,
        'contactEmail': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'icNumberMasked': _icCtrl.text.trim(),
        'programme': _programme,
        'academicStatus': _academicStatus,
        'currentSemesterId': _semesterId,
        'sponsor': _sponsorCtrl.text.trim(),
        'status': _accountStatus,
        if (_avatarDataUrl != null) 'avatarDataUrl': _avatarDataUrl,
        'guardian': {
          'name': _guardianNameCtrl.text.trim(),
          'relationship': _guardianRelCtrl.text.trim(),
          'phone': _guardianPhoneCtrl.text.trim(),
          'email': _guardianEmailCtrl.text.trim(),
        },
        'guardian2': {
          'name': _guardian2NameCtrl.text.trim(),
          'relationship': _guardian2RelCtrl.text.trim(),
          'phone': _guardian2PhoneCtrl.text.trim(),
          'email': _guardian2EmailCtrl.text.trim(),
        },
      });
      if (!mounted) return;
      widget.onSaved({
        ...created,
        'initialPassword': _passwordCtrl.text,
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Failed to create student: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TextButton.icon(
                onPressed: widget.onCancel,
                icon: const Icon(LucideIcons.arrowLeft, size: 18),
                label: const Text('Back to Student Management'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Add New Student',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Create a new student profile and sign-in account (courses are enrolled separately).',
            style: TextStyle(color: AppColors.slate, fontSize: 14),
          ),
          const SizedBox(height: 20),
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13),
              ),
            ),
          ],
          Wrap(
            spacing: 24,
            runSpacing: 24,
            children: [
              SizedBox(
                width: 540,
                child: adminSurfaceCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'A. Student Information',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 18),
                      _AdminAvatarPickerRow(
                        displayName: _nameCtrl.text.trim().isEmpty
                            ? 'S'
                            : _nameCtrl.text.trim(),
                        avatarDataUrl: _avatarDataUrl,
                        onPick: () async {
                          final picked = await pickWebAvatarDataUrl();
                          if (picked != null && mounted) {
                            setState(() => _avatarDataUrl = picked);
                          }
                        },
                        onClear: _avatarDataUrl == null
                            ? null
                            : () => setState(() => _avatarDataUrl = null),
                      ),
                      const SizedBox(height: 18),
                      _field(
                        controller: _nameCtrl,
                        label: 'Full Name',
                        hint: 'e.g. Aina Sofea',
                        required: true,
                      ),
                      const SizedBox(height: 16),
                      _field(
                        controller: _matricCtrl,
                        label: 'Matric Number',
                        hint: 'e.g. DIT2026005',
                        required: true,
                      ),
                      const SizedBox(height: 16),
                      _field(
                        controller: _emailCtrl,
                        label: 'Contact Email',
                        hint: 'e.g. student@example.com',
                      ),
                      const SizedBox(height: 16),
                      AdminModalRow(
                        left: _field(
                          controller: _phoneCtrl,
                          label: 'Phone Number',
                          hint: 'e.g. +60 12-000 0005',
                        ),
                        right: _field(
                          controller: _icCtrl,
                          label: 'Masked IC (optional)',
                          hint: 'e.g. ••••••-••-0005',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 540,
                child: adminSurfaceCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'B. Academic & Account Setup',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 18),
                      AdminLabeledField(
                        label: 'Programme',
                        child: DropdownButtonFormField<String>(
                          initialValue: _programme,
                          isExpanded: true,
                          decoration: adminInputDecoration(),
                          items: const [
                            DropdownMenuItem(
                              value: 'Diploma in Information Technology',
                              child: Text('Diploma in Information Technology'),
                            ),
                          ],
                          onChanged: (v) =>
                              setState(() => _programme = v ?? _programme),
                        ),
                      ),
                      const SizedBox(height: 16),
                      AdminModalRow(
                        left: AdminLabeledField(
                          label: 'Academic Status',
                          child: DropdownButtonFormField<String>(
                            initialValue: _academicStatus,
                            isExpanded: true,
                            decoration: adminInputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: 'enrolled',
                                child: Text('Enrolled'),
                              ),
                              DropdownMenuItem(
                                value: 'on_leave',
                                child: Text('On Leave'),
                              ),
                              DropdownMenuItem(
                                value: 'graduated',
                                child: Text('Graduated'),
                              ),
                            ],
                            onChanged: (v) => setState(
                              () => _academicStatus = v ?? 'enrolled',
                            ),
                          ),
                        ),
                        right: AdminLabeledField(
                          label: 'Account Status',
                          child: DropdownButtonFormField<String>(
                            initialValue: _accountStatus,
                            isExpanded: true,
                            decoration: adminInputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: 'active',
                                child: Text('Active'),
                              ),
                              DropdownMenuItem(
                                value: 'inactive',
                                child: Text('Inactive'),
                              ),
                            ],
                            onChanged: (v) =>
                                setState(() => _accountStatus = v ?? 'active'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (widget.semesters.isNotEmpty) ...[
                        AdminLabeledField(
                          label: 'Current Semester',
                          child: DropdownButtonFormField<String>(
                            initialValue: _semesterId,
                            isExpanded: true,
                            decoration: adminInputDecoration(),
                            items: widget.semesters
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
                            onChanged: (v) => setState(() => _semesterId = v),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      _field(
                        controller: _sponsorCtrl,
                        label: 'Sponsor (optional)',
                        hint: 'e.g. PTPTN',
                      ),
                      const SizedBox(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: _field(
                              controller: _passwordCtrl,
                              label: 'Initial Password',
                              hint: 'Min. 8 characters',
                              required: true,
                              minLength: 8,
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: _generateSyntheticPassword,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Generate'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: 540,
                child: adminSurfaceCard(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'C. Parent / Guardian Information (Optional)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Guardian 1',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slate,
                        ),
                      ),
                      const SizedBox(height: 10),
                      AdminModalRow(
                        left: _field(
                          controller: _guardianNameCtrl,
                          label: 'Guardian 1 Name',
                          hint: 'e.g. Ahmad bin Ismail',
                        ),
                        right: _field(
                          controller: _guardianRelCtrl,
                          label: 'Relationship',
                          hint: 'e.g. Father',
                        ),
                      ),
                      const SizedBox(height: 14),
                      AdminModalRow(
                        left: _field(
                          controller: _guardianPhoneCtrl,
                          label: 'Guardian 1 Phone',
                          hint: 'e.g. +60 12-000 1005',
                        ),
                        right: _field(
                          controller: _guardianEmailCtrl,
                          label: 'Guardian 1 Email',
                          hint: 'e.g. guardian1@example.com',
                        ),
                      ),
                      const Divider(height: 28, color: kPortalBorder),
                      const Text(
                        'Guardian 2',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slate,
                        ),
                      ),
                      const SizedBox(height: 10),
                      AdminModalRow(
                        left: _field(
                          controller: _guardian2NameCtrl,
                          label: 'Guardian 2 Name',
                          hint: 'e.g. Nadia Sofea',
                        ),
                        right: _field(
                          controller: _guardian2RelCtrl,
                          label: 'Relationship',
                          hint: 'e.g. Mother',
                        ),
                      ),
                      const SizedBox(height: 14),
                      AdminModalRow(
                        left: _field(
                          controller: _guardian2PhoneCtrl,
                          label: 'Guardian 2 Phone',
                          hint: 'e.g. +60 13-000 2005',
                        ),
                        right: _field(
                          controller: _guardian2EmailCtrl,
                          label: 'Guardian 2 Email',
                          hint: 'e.g. guardian2@example.com',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          adminSurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Flexible(
                  child: Text(
                    'Password is saved securely for sign-in and never shown in student records.',
                    style: TextStyle(color: AppColors.slate, fontSize: 13),
                  ),
                ),
                const SizedBox(width: 16),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: _saving ? null : widget.onCancel,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(100, 44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      key: const ValueKey('admin-save-student-button'),
                      onPressed: _saving ? null : _submit,
                      style: adminPrimaryButtonStyle(),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.white,
                              ),
                            )
                          : const Text('Save Student'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool required = false,
    int minLength = 0,
  }) {
    return AdminLabeledField(
      label: label,
      requiredField: required,
      child: TextFormField(
        controller: controller,
        decoration: adminInputDecoration(hintText: hint),
        validator: (value) {
          final trimmed = value?.trim() ?? '';
          if (required && trimmed.isEmpty) return 'Required';
          if (minLength > 0 && trimmed.length < minLength) {
            return 'At least $minLength characters required';
          }
          return null;
        },
      ),
    );
  }
}

/// Student Profile view matching PDF Page 16 with Edit Profile & status toggle.
class AdminStudentProfileView extends StatefulWidget {
  const AdminStudentProfileView({
    required this.repository,
    required this.studentUid,
    required this.onBack,
    this.initialStudent,
    this.initialEnrollments,
    super.key,
  });

  final AdminRepository repository;
  final String studentUid;
  final VoidCallback onBack;
  final AdminUserRecord? initialStudent;
  final List<Map<String, dynamic>>? initialEnrollments;

  @override
  State<AdminStudentProfileView> createState() =>
      _AdminStudentProfileViewState();
}

class _AdminStudentProfileViewState extends State<AdminStudentProfileView> {
  AdminStudentProfileDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialStudent != null) {
      _detail = AdminStudentProfileDetail(
        student: widget.initialStudent!,
        enrollments: widget.initialEnrollments ?? const [],
      );
      _loading = false;
    }
    _load();
  }

  Future<void> _load() async {
    final hasCached = _detail != null;
    if (!hasCached) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final detail = await widget.repository.getStudentProfile(widget.studentUid);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (!hasCached) {
        setState(() {
          _error = 'Unable to load student profile: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _toggleStatus() async {
    final student = _detail?.student;
    if (student == null) return;
    final isDeactivating = student.status == 'active';
    if (isDeactivating) {
      final confirmed = await showPortalDeleteDialog(
        context: context,
        title: 'Deactivate Student Account',
        itemLabel:
            '${student.displayName} (${(student.matricNumber ?? '').toUpperCase()})',
        message:
            'This immediately revokes SmartUMC mobile app sign-in access for this student until reactivated.',
        confirmLabel: 'Deactivate',
      );
      if (!confirmed || !mounted) return;
    }
    try {
      await widget.repository.updateUserStatus(
        targetUid: student.uid,
        status: isDeactivating ? 'inactive' : 'active',
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDeactivating
                ? 'Deactivated "${student.displayName}".'
                : 'Activated "${student.displayName}".',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update student status: $e')),
      );
    }
  }

  Future<void> _resetStudentPassword() async {
    final student = _detail?.student;
    if (student == null) return;
    final pwCtrl = TextEditingController();
    final saved = await showAdminFormModal<bool>(
      context: context,
      builder: (ctx) => AdminFormModal(
        title: 'Reset Student Password',
        subtitle:
            'Set a new sign-in password for ${student.displayName} (${(student.matricNumber ?? '').toUpperCase()}).',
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
              helperText:
                  'Share this temporary password directly with the student.',
            ),
          ),
        ),
      ),
    );
    try {
      if (saved == true && pwCtrl.text.trim().length >= 8) {
        await widget.repository.resetUserPassword(
          targetUid: student.uid,
          newPassword: pwCtrl.text,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Password reset for ${student.displayName}.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to reset password: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([pwCtrl]);
    }
  }

  Future<void> _editProfile() async {
    final student = _detail?.student;
    if (student == null) return;
    final nameCtrl = TextEditingController(text: student.displayName);
    final phoneCtrl = TextEditingController(text: student.phone ?? '');
    final emailCtrl = TextEditingController(text: student.contactEmail ?? '');
    final sponsorCtrl = TextEditingController(text: student.sponsor ?? '');
    final g1NameCtrl = TextEditingController(
      text: (student.guardian?['name'] as String?) ?? '',
    );
    final g1PhoneCtrl = TextEditingController(
      text: (student.guardian?['phone'] as String?) ?? '',
    );
    final g2NameCtrl = TextEditingController(
      text: (student.guardian2?['name'] as String?) ?? '',
    );
    final g2PhoneCtrl = TextEditingController(
      text: (student.guardian2?['phone'] as String?) ?? '',
    );
    var avatarDataUrl = student.avatarDataUrl;
    var avatarChanged = false;

    final saved = await showAdminFormModal<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AdminFormModal(
          title: 'Edit Student Profile',
          subtitle:
              'Update student contact details, sponsor, and circular profile photo.',
          icon: LucideIcons.userRound,
          primaryLabel: 'Save Changes',
          onSubmit: () => Navigator.pop(context, true),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AdminAvatarPickerRow(
                displayName: nameCtrl.text.trim().isEmpty
                    ? student.displayName
                    : nameCtrl.text.trim(),
                avatarDataUrl: avatarDataUrl,
                onPick: () async {
                  final picked = await pickWebAvatarDataUrl();
                  if (picked != null && context.mounted) {
                    setLocal(() {
                      avatarDataUrl = picked;
                      avatarChanged = true;
                    });
                  }
                },
                onClear: avatarDataUrl == null
                    ? null
                    : () => setLocal(() {
                        avatarDataUrl = null;
                        avatarChanged = true;
                      }),
              ),
              const SizedBox(height: 18),
              AdminLabeledField(
                label: 'Full Name',
                requiredField: true,
                child: TextField(
                  controller: nameCtrl,
                  decoration: adminInputDecoration(hintText: 'Student full name'),
                ),
              ),
              const SizedBox(height: 16),
              AdminLabeledField(
                label: 'Contact Email',
                child: TextField(
                  controller: emailCtrl,
                  decoration: adminInputDecoration(
                    hintText: 'e.g. student@example.com',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Phone Number',
                  child: TextField(
                    controller: phoneCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'e.g. +60 12-000 0000',
                    ),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Sponsor',
                  child: TextField(
                    controller: sponsorCtrl,
                    decoration: adminInputDecoration(hintText: 'e.g. PTPTN'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Guardian 1 Name',
                  child: TextField(
                    controller: g1NameCtrl,
                    decoration: adminInputDecoration(hintText: 'Father / Guardian 1'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Guardian 1 Phone',
                  child: TextField(
                    controller: g1PhoneCtrl,
                    decoration: adminInputDecoration(hintText: '+60 12-000 0000'),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              AdminModalRow(
                left: AdminLabeledField(
                  label: 'Guardian 2 Name',
                  child: TextField(
                    controller: g2NameCtrl,
                    decoration: adminInputDecoration(hintText: 'Mother / Guardian 2'),
                  ),
                ),
                right: AdminLabeledField(
                  label: 'Guardian 2 Phone',
                  child: TextField(
                    controller: g2PhoneCtrl,
                    decoration: adminInputDecoration(hintText: '+60 13-000 0000'),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              AdminDangerZoneSection(
                title: 'Account & Security Actions',
                subtitle:
                    'Reset sign-in password or change account access status for this student.',
                actions: [
                  portalActionButton(
                    key: const ValueKey('admin-reset-student-password'),
                    icon: LucideIcons.keyRound,
                    label: 'Reset Password',
                    tone: PortalActionTone.primary,
                    onPressed: () {
                      Navigator.pop(context, false);
                      _resetStudentPassword();
                    },
                  ),
                  portalActionButton(
                    icon: student.status == 'active'
                        ? LucideIcons.userX
                        : LucideIcons.userCheck,
                    label: student.status == 'active'
                        ? 'Deactivate Account'
                        : 'Activate Account',
                    tone: student.status == 'active'
                        ? PortalActionTone.danger
                        : PortalActionTone.success,
                    onPressed: () {
                      Navigator.pop(context, false);
                      _toggleStatus();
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
      if (saved == true) {
        await widget.repository.updateStudentProfile({
          'studentUid': student.uid,
          'displayName': nameCtrl.text.trim(),
          'contactEmail': emailCtrl.text.trim(),
          'phone': phoneCtrl.text.trim(),
          'sponsor': sponsorCtrl.text.trim(),
          'guardian': {
            ...?student.guardian,
            'name': g1NameCtrl.text.trim(),
            'phone': g1PhoneCtrl.text.trim(),
          },
          'guardian2': {
            ...?student.guardian2,
            'name': g2NameCtrl.text.trim(),
            'phone': g2PhoneCtrl.text.trim(),
          },
          if (avatarChanged) 'avatarDataUrl': avatarDataUrl,
        });
        await _load();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Unable to update student profile: $e')),
        );
      }
    } finally {
      disposeControllersAfterTransition([
        nameCtrl,
        phoneCtrl,
        emailCtrl,
        sponsorCtrl,
        g1NameCtrl,
        g1PhoneCtrl,
        g2NameCtrl,
        g2PhoneCtrl,
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_error != null || _detail == null) {
      return adminSurfaceCard(child: Text(_error ?? 'Student not found.'));
    }

    final student = _detail!.student;
    final guardian = student.guardian;
    final guardian2 = student.guardian2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              portalActionButton(
                onPressed: widget.onBack,
                icon: LucideIcons.arrowLeft,
                label: 'Back to Student Management',
              ),
              FilledButton.icon(
                key: const ValueKey('admin-edit-student-button'),
                onPressed: _editProfile,
                style: adminPrimaryButtonStyle(),
                icon: const Icon(LucideIcons.pencil, size: 15),
                label: const Text('Edit Student'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        adminSurfaceCard(
          child: Row(
            children: [
              _AdminStudentAvatar(
                displayName: student.displayName,
                avatarDataUrl: student.avatarDataUrl,
                radius: 28,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          student.displayName,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(width: 10),
                        adminStatusBadge(student.status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${(student.matricNumber ?? '-').toUpperCase()} · ${student.programme ?? 'Diploma in Information Technology'}',
                      style: const TextStyle(color: AppColors.slate, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            SizedBox(
              width: 520,
              child: adminSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Personal Information',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    _kv('Matric Number', (student.matricNumber ?? '-').toUpperCase()),
                    _kv('Login Email', student.email),
                    _kv('Contact Email', student.contactEmail ?? 'Not provided'),
                    _kv('Phone Number', student.phone ?? 'Not provided'),
                    _kv('IC Number (Restricted)', student.icNumberMasked ?? 'Not provided'),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 520,
              child: adminSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Academic & Account Information',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    _kv('Programme', student.programme ?? 'Diploma in Information Technology'),
                    _kv('Academic Status', student.academicStatus ?? 'enrolled'),
                    _kv('Current Semester', student.currentSemesterId ?? 'Unassigned'),
                    _kv('Sponsor', student.sponsor ?? 'Not provided'),
                    _kv('Enrolled Courses', '${_detail!.enrollments.length}'),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: 520,
              child: adminSurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Parent / Guardian Information',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Guardian 1',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slate,
                      ),
                    ),
                    _kv('Name', (guardian?['name'] as String?) ?? 'Not provided'),
                    _kv('Relationship', (guardian?['relationship'] as String?) ?? 'Not provided'),
                    _kv('Phone', (guardian?['phone'] as String?) ?? 'Not provided'),
                    _kv('Email', (guardian?['email'] as String?) ?? 'Not provided'),
                    const Divider(height: 22, color: kPortalBorder),
                    const Text(
                      'Guardian 2',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slate,
                      ),
                    ),
                    _kv('Name', (guardian2?['name'] as String?) ?? 'Not provided'),
                    _kv('Relationship', (guardian2?['relationship'] as String?) ?? 'Not provided'),
                    _kv('Phone', (guardian2?['phone'] as String?) ?? 'Not provided'),
                    _kv('Email', (guardian2?['email'] as String?) ?? 'Not provided'),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: AppColors.slate, fontSize: 13)),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminStudentAvatar extends StatelessWidget {
  const _AdminStudentAvatar({
    required this.displayName,
    required this.avatarDataUrl,
    this.radius = 28,
  });

  final String displayName;
  final String? avatarDataUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final bytes = decodeBase64OrDataUrl(avatarDataUrl);
    if (bytes != null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFFEFF6FF),
        backgroundImage: MemoryImage(bytes),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFEFF6FF),
      child: Text(
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'S',
        style: TextStyle(
          color: kAdminPrimaryBlue,
          fontSize: radius * 0.72,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AdminAvatarPickerRow extends StatelessWidget {
  const _AdminAvatarPickerRow({
    required this.displayName,
    required this.avatarDataUrl,
    required this.onPick,
    this.onClear,
  });

  final String displayName;
  final String? avatarDataUrl;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          _AdminStudentAvatar(
            displayName: displayName,
            avatarDataUrl: avatarDataUrl,
            radius: 26,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Student Profile Photo',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  avatarDataUrl != null
                      ? 'Photo attached (auto-resized 256x256 JPEG)'
                      : 'Optional JPG, PNG, or WebP circular avatar',
                  style: const TextStyle(color: AppColors.slate, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: onPick,
            icon: const Icon(LucideIcons.upload, size: 16),
            label: Text(avatarDataUrl != null ? 'Change' : 'Upload'),
          ),
          if (onClear != null) ...[
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Remove photo',
              onPressed: onClear,
              icon: const Icon(LucideIcons.trash2, size: 18, color: Color(0xFFDC2626)),
            ),
          ],
        ],
      ),
    );
  }
}
