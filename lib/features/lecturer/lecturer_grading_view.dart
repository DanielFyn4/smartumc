import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/academics/academic_models.dart';
import '../../core/design_system/app_colors.dart';
import '../admin/admin_form_modal.dart';
import 'lecturer_attendance_models.dart';
import 'lecturer_widgets.dart';

String _gradingOfferingLabel(CourseOffering offering) {
  final code = offering.schedule.isNotEmpty &&
          offering.schedule.first.courseCode != null &&
          offering.schedule.first.courseCode!.trim().isNotEmpty
      ? offering.schedule.first.courseCode!.trim()
      : offering.courseId;
  final name = offering.schedule.isNotEmpty &&
          offering.schedule.first.courseName.trim().isNotEmpty
      ? offering.schedule.first.courseName.trim()
      : offering.courseId;
  return '$code · $name (${offering.groupId})';
}

/// Official USAS continuous mark-to-grade and pointer calculation.
/// - 80-100 => A (4.00)
/// - 35-79  => linear per-mark pointer `1.00 + (roundedMark - 35) / 15`
///   aligned with every USAS Petunjuk Gred anchor (75=3.67, 70=3.33, 65=3.00,
///   60=2.67, 55=2.33, 50=2.00, 45=1.67, 40=1.33, 35=1.00).
/// - 0-34   => F (0.00)
/// - Pointer <= 1.99 is Fail; >= 2.00 is Pass.
({
  double totalMark,
  int roundedMark,
  String grade,
  double gradePoint,
  bool passed,
})
calculateUsasGrade(double rawMark) {
  final clamped = rawMark.clamp(0.0, 100.0);
  final totalMark = (clamped * 100).round() / 100.0;
  final roundedMark = totalMark.round();

  final String grade;
  if (roundedMark >= 80) {
    grade = 'A';
  } else if (roundedMark >= 75) {
    grade = 'A-';
  } else if (roundedMark >= 70) {
    grade = 'B+';
  } else if (roundedMark >= 65) {
    grade = 'B';
  } else if (roundedMark >= 60) {
    grade = 'B-';
  } else if (roundedMark >= 55) {
    grade = 'C+';
  } else if (roundedMark >= 50) {
    grade = 'C';
  } else if (roundedMark >= 45) {
    grade = 'C-';
  } else if (roundedMark >= 40) {
    grade = 'D+';
  } else if (roundedMark >= 35) {
    grade = 'D';
  } else {
    grade = 'F';
  }

  final double gradePoint;
  if (roundedMark >= 80) {
    gradePoint = 4.00;
  } else if (roundedMark < 35) {
    gradePoint = 0.00;
  } else {
    gradePoint = double.parse(
      (1.0 + (roundedMark - 35) / 15.0).toStringAsFixed(2),
    );
  }

  return (
    totalMark: totalMark,
    roundedMark: roundedMark,
    grade: grade,
    gradePoint: gradePoint,
    passed: gradePoint >= 2.00,
  );
}

String _formatMarkNum(double mark) {
  if (mark % 1 == 0) return mark.toInt().toString();
  return mark.toStringAsFixed(1);
}

String _formatMarkDisplay(double mark) => '${_formatMarkNum(mark)}%';

const Map<String, double> kUniversityGradeScale = {
  'A': 4.00,
  'A-': 3.67,
  'B+': 3.33,
  'B': 3.00,
  'B-': 2.67,
  'C+': 2.33,
  'C': 2.00,
  'C-': 1.67,
  'D+': 1.33,
  'D': 1.00,
  'F': 0.00,
};

/// Dedicated Lecturer Carry Marks (0-60%) or Exam Marks (0-40%) entry view.
/// Enforces Super Admin lock state, allows submitting unlock requests when
/// locked, and saves marks in Draft until Super Admin pushes grades.
class LecturerMarkEntryView extends StatefulWidget {
  const LecturerMarkEntryView({
    required this.markType,
    required this.offerings,
    required this.selectedOffering,
    required this.offeringStudents,
    required this.courseGrades,
    required this.lockStatus,
    required this.unlockRequests,
    required this.busy,
    required this.onSelectOffering,
    required this.onSaveMark,
    required this.onRequestUnlock,
    super.key,
  });

  /// `'carry'` (max 60%) or `'exam'` (max 40%).
  final String markType;
  final List<CourseOffering> offerings;
  final CourseOffering? selectedOffering;
  final List<LecturerOfferingStudent> offeringStudents;
  final List<LecturerCourseGrade> courseGrades;
  final LecturerGradeLockStatus lockStatus;
  final List<LecturerGradeUnlockRequest> unlockRequests;
  final bool busy;
  final ValueChanged<CourseOffering> onSelectOffering;
  final Future<void> Function({
    required String studentUid,
    required String markType,
    required double mark,
  })
  onSaveMark;
  final Future<void> Function({
    required String markType,
    required String reason,
  })
  onRequestUnlock;

  @override
  State<LecturerMarkEntryView> createState() => _LecturerMarkEntryViewState();
}

class _LecturerMarkEntryViewState extends State<LecturerMarkEntryView> {
  final _searchCtrl = TextEditingController();

  bool get _isCarry => widget.markType == 'carry';
  double get _maxMark => _isCarry ? 60.0 : 40.0;
  String get _title => _isCarry ? 'Carry Marks (60%)' : 'Exam Marks (40%)';
  String get _shortLabel => _isCarry ? 'Carry Mark' : 'Exam Mark';
  bool get _isLocked =>
      _isCarry ? widget.lockStatus.carryLocked : widget.lockStatus.examLocked;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openMarkModal({
    required LecturerOfferingStudent student,
    required LecturerCourseGrade? existing,
  }) async {
    final currentMark = _isCarry ? existing?.carryMark : existing?.examMark;
    final otherMark = _isCarry ? existing?.examMark : existing?.carryMark;
    final markCtrl = TextEditingController(
      text: currentMark != null ? _formatMarkNum(currentMark) : '',
    );
    String? validationError;

    final result = await showAdminFormModal<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final parsed = double.tryParse(markCtrl.text.trim());
          final validMark =
              parsed != null && parsed >= 0 && parsed <= _maxMark;
          final combinedPreview = validMark && otherMark != null
              ? calculateUsasGrade(parsed + otherMark)
              : null;

          return AdminFormModal(
            title: currentMark == null
                ? 'Enter $_shortLabel'
                : 'Update $_shortLabel',
            subtitle:
                '${student.displayName} (${student.matricNumber.toUpperCase()})',
            icon: _isCarry ? LucideIcons.clipboardList : LucideIcons.fileCheck2,
            primaryLabel: 'Save $_shortLabel',
            maxWidth: 500,
            onSubmit: () {
              final raw = double.tryParse(markCtrl.text.trim());
              if (raw == null || raw < 0 || raw > _maxMark) {
                setModalState(() {
                  validationError =
                      'Enter a valid $_shortLabel between 0 and ${_maxMark.toInt()}.';
                });
                return;
              }
              Navigator.pop(ctx, (raw * 100).round() / 100.0);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminLabeledField(
                  label: '$_shortLabel (0 – ${_maxMark.toInt()}%)',
                  requiredField: true,
                  child: TextField(
                    key: ValueKey('lecturer-${widget.markType}-mark-input'),
                    controller: markCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    autofocus: true,
                    decoration: adminInputDecoration(
                      hintText: _isCarry
                          ? 'e.g. 48 (max 60)'
                          : 'e.g. 32 (max 40)',
                    ).copyWith(
                      suffixText: '/ ${_maxMark.toInt()}',
                      errorText: validationError,
                    ),
                    onChanged: (_) =>
                        setModalState(() => validationError = null),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: combinedPreview != null
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Combined USAS Preview',
                                  style: TextStyle(
                                    color: AppColors.slate,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_formatMarkDisplay(combinedPreview.totalMark)} · Grade ${combinedPreview.grade} (${combinedPreview.gradePoint.toStringAsFixed(2)})',
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            _statusPill(
                              label: combinedPreview.passed ? 'Pass' : 'Fail',
                              bg: combinedPreview.passed
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEE2E2),
                              fg: combinedPreview.passed
                                  ? const Color(0xFF166534)
                                  : const Color(0xFF991B1B),
                            ),
                          ],
                        )
                      : Text(
                          otherMark == null
                              ? 'Combined grade will calculate automatically once both Carry (60%) and Exam (40%) marks are entered.'
                              : 'Enter a valid mark (0–${_maxMark.toInt()}) to preview the combined USAS grade.',
                          style: const TextStyle(
                            color: AppColors.slate,
                            fontSize: 12.5,
                          ),
                        ),
                ),
                const SizedBox(height: 10),
                Text(
                  existing?.status == 'published'
                      ? 'Note: Editing an already-published grade resets it to Draft until Super Admin pushes it again.'
                      : 'Saved marks stay in Draft until Super Admin pushes grades to the Student App.',
                  style: const TextStyle(
                    color: AppColors.slate,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    disposeControllersAfterTransition([markCtrl]);
    if (result == null) return;
    await widget.onSaveMark(
      studentUid: student.studentUid,
      markType: widget.markType,
      mark: result,
    );
  }

  Future<void> _openUnlockRequestModal() async {
    final offering = widget.selectedOffering;
    if (offering == null) return;
    final reasonCtrl = TextEditingController();
    String? errorText;

    final reason = await showAdminFormModal<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AdminFormModal(
          title: 'Request $_shortLabel Unlock',
          subtitle: _gradingOfferingLabel(offering),
          icon: LucideIcons.lockOpen,
          primaryLabel: 'Submit Request',
          maxWidth: 520,
          onSubmit: () {
            final text = reasonCtrl.text.trim();
            if (text.length < 5) {
              setModalState(() {
                errorText = 'Please enter a reason (at least 5 characters).';
              });
              return;
            }
            Navigator.pop(ctx, text);
          },
          child: AdminLabeledField(
            label: 'Reason for Unlock Request',
            requiredField: true,
            child: TextField(
              key: ValueKey('lecturer-${widget.markType}-unlock-reason'),
              controller: reasonCtrl,
              maxLines: 3,
              autofocus: true,
              decoration: adminInputDecoration(
                hintText:
                    'Explain why $_shortLabel entry needs to be unlocked (e.g., medical appeal, remarking)...',
              ).copyWith(errorText: errorText),
              onChanged: (_) => setModalState(() => errorText = null),
            ),
          ),
        ),
      ),
    );
    disposeControllersAfterTransition([reasonCtrl]);
    if (reason == null) return;
    await widget.onRequestUnlock(markType: widget.markType, reason: reason);
  }

  @override
  Widget build(BuildContext context) {
    final offering = widget.selectedOffering;
    final gradeByUid = {for (final g in widget.courseGrades) g.studentUid: g};

    final relevantRequests = widget.unlockRequests
        .where((r) => r.markType == widget.markType)
        .toList();
    final hasPendingRequest = relevantRequests.any(
      (r) => r.status == 'pending',
    );
    final latestRequest =
        relevantRequests.isNotEmpty ? relevantRequests.first : null;

    final totalStudents = widget.offeringStudents.length;
    final enteredMarks = <double>[];
    for (final s in widget.offeringStudents) {
      final g = gradeByUid[s.studentUid];
      final m = _isCarry ? g?.carryMark : g?.examMark;
      if (m != null) enteredMarks.add(m);
    }
    final enteredCount = enteredMarks.length;
    final remainingCount = totalStudents - enteredCount;
    final avgMark = enteredMarks.isEmpty
        ? null
        : enteredMarks.reduce((a, b) => a + b) / enteredMarks.length;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredStudents = widget.offeringStudents.where((s) {
      if (query.isEmpty) return true;
      return s.displayName.toLowerCase().contains(query) ||
          s.matricNumber.toLowerCase().contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _title,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            fontFamily: 'PlusJakartaSans',
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _isCarry
              ? 'Enter continuous assessment / coursework marks (max 60%). Automatically combines with Exam Marks in Grading.'
              : 'Enter final examination marks (max 40%). Automatically combines with Carry Marks in Grading.',
          style: const TextStyle(color: AppColors.slate, fontSize: 14),
        ),
        const SizedBox(height: 16),
        // Lock status banner
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: _isLocked
                ? const Color(0xFFFFFBEB)
                : const Color(0xFFF0FDF4),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _isLocked
                  ? const Color(0xFFFDE68A)
                  : const Color(0xFFBBF7D0),
            ),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _isLocked ? LucideIcons.lock : LucideIcons.lockOpen,
                    size: 18,
                    color: _isLocked
                        ? const Color(0xFFB45309)
                        : const Color(0xFF15803D),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isLocked
                              ? '$_shortLabel Entry Locked by Super Admin'
                              : '$_shortLabel Entry Unlocked',
                          style: TextStyle(
                            color: _isLocked
                                ? const Color(0xFF92400E)
                                : const Color(0xFF166534),
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isLocked
                              ? (hasPendingRequest
                                    ? 'Unlock request pending Super Admin review.'
                                    : 'Submit an unlock request for Super Admin approval to edit marks.')
                              : 'Marks save as Draft and appear in the Student App only after Super Admin pushes grades.',
                          style: TextStyle(
                            color: _isLocked
                                ? const Color(0xFFB45309)
                                : const Color(0xFF15803D),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_isLocked && offering != null)
                FilledButton.icon(
                  key: ValueKey('lecturer-${widget.markType}-request-unlock'),
                  onPressed: widget.busy || hasPendingRequest
                      ? null
                      : _openUnlockRequestModal,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(LucideIcons.lockOpen, size: 15),
                  label: Text(
                    hasPendingRequest ? 'Request Pending' : 'Request Unlock',
                  ),
                )
              else if (latestRequest != null && !_isLocked)
                _statusPill(
                  label: 'Unlocked (${latestRequest.status})',
                  bg: const Color(0xFFDCFCE7),
                  fg: const Color(0xFF166534),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        lecturerCard(
          child: Wrap(
            spacing: 16,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 380,
                child: AdminLabeledField(
                  label: 'Assigned Course Offering',
                  child: widget.offerings.isEmpty
                      ? const Text(
                          'No courses assigned yet.',
                          style: TextStyle(color: AppColors.slate),
                        )
                      : PortalDropdownField<String>(
                          key: ValueKey(
                            'lecturer-${widget.markType}-course-select',
                          ),
                          value: offering?.id ?? widget.offerings.first.id,
                          options: [
                            for (final o in widget.offerings)
                              PortalDropdownOption(
                                value: o.id,
                                label: _gradingOfferingLabel(o),
                              ),
                          ],
                          onChanged: (id) {
                            if (id == null) return;
                            final match = widget.offerings.where(
                              (o) => o.id == id,
                            );
                            if (match.isNotEmpty) {
                              widget.onSelectOffering(match.first);
                            }
                          },
                        ),
                ),
              ),
              SizedBox(
                width: 300,
                child: AdminLabeledField(
                  label: 'Search Student',
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'Filter by name or matric number...',
                      prefixIcon: const Icon(LucideIcons.search, size: 18),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 16),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _buildKpiRow(
          context,
          cards: [
            _kpiCard(
              label: 'Enrolled Students',
              value: '$totalStudents',
              subtitle: offering?.groupId ?? 'Selected course',
              icon: LucideIcons.users,
              iconBg: const Color(0xFFEFF6FF),
              iconColor: kLecturerPrimaryBlue,
            ),
            _kpiCard(
              label: 'Entered',
              value: '$enteredCount / $totalStudents',
              subtitle: '$_shortLabel recorded',
              icon: LucideIcons.circleCheck,
              iconBg: const Color(0xFFECFDF5),
              iconColor: const Color(0xFF059669),
            ),
            _kpiCard(
              label: 'Remaining',
              value: '$remainingCount',
              subtitle: 'Not yet entered',
              icon: LucideIcons.clock,
              iconBg: const Color(0xFFFFFBEB),
              iconColor: const Color(0xFFD97706),
            ),
            _kpiCard(
              label: 'Average $_shortLabel',
              value: avgMark == null
                  ? '—'
                  : '${_formatMarkNum(avgMark)} / ${_maxMark.toInt()}',
              subtitle: 'Across entered marks',
              icon: LucideIcons.chartColumn,
              iconBg: const Color(0xFFF5F3FF),
              iconColor: const Color(0xFF7C3AED),
            ),
          ],
        ),
        const SizedBox(height: 18),
        lecturerCard(
          padding: EdgeInsets.zero,
          child: filteredStudents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No students enrolled in this course offering.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 720),
                    child: DataTable(
                      horizontalMargin: 16,
                      columnSpacing: 18,
                      headingRowColor: const WidgetStatePropertyAll(
                        Color(0xFFF8FAFC),
                      ),
                      dataRowMinHeight: 58,
                      dataRowMaxHeight: 68,
                      columns: [
                        const DataColumn(label: Text('Student')),
                        const DataColumn(label: Text('Matric No.')),
                        DataColumn(
                          label: Text('$_shortLabel (/${_maxMark.toInt()})'),
                        ),
                        DataColumn(
                          label: Text(
                            _isCarry ? 'Exam (/40)' : 'Carry (/60)',
                          ),
                        ),
                        const DataColumn(label: Text('Combined Total')),
                        const DataColumn(label: Text('Status')),
                        const DataColumn(label: Text('Action')),
                      ],
                      rows: filteredStudents.map((student) {
                        final g = gradeByUid[student.studentUid];
                        final thisMark = _isCarry ? g?.carryMark : g?.examMark;
                        final otherMark = _isCarry ? g?.examMark : g?.carryMark;
                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                student.displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                student.matricNumber.toUpperCase(),
                                style: const TextStyle(
                                  color: AppColors.slate,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                thisMark == null
                                    ? '—'
                                    : '${_formatMarkNum(thisMark)} / ${_maxMark.toInt()}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                otherMark == null
                                    ? 'Pending'
                                    : '${_formatMarkNum(otherMark)} / ${_isCarry ? 40 : 60}',
                                style: TextStyle(
                                  color: otherMark == null
                                      ? const Color(0xFFB45309)
                                      : AppColors.slate,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                g != null && g.isComplete && g.totalMark != null
                                    ? '${_formatMarkDisplay(g.totalMark!)} (${g.grade})'
                                    : 'Pending',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: g != null && g.isComplete
                                      ? AppColors.ink
                                      : AppColors.slate,
                                ),
                              ),
                            ),
                            DataCell(_resultStatusBadge(g)),
                            DataCell(
                              FilledButton.tonalIcon(
                                key: ValueKey(
                                  'lecturer-${widget.markType}-edit-${student.studentUid}',
                                ),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 38),
                                ),
                                onPressed: widget.busy || _isLocked
                                    ? null
                                    : () => _openMarkModal(
                                        student: student,
                                        existing: g,
                                      ),
                                icon: Icon(
                                  _isLocked
                                      ? LucideIcons.lock
                                      : (thisMark == null
                                            ? LucideIcons.plus
                                            : LucideIcons.pencil),
                                  size: 14,
                                ),
                                label: Text(
                                  _isLocked
                                      ? 'Locked'
                                      : (thisMark == null
                                            ? 'Enter Mark'
                                            : 'Edit Mark'),
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Read-Only Combined Academic Grading Summary.
/// Automatically combines Carry Marks (60%) + Exam Marks (40%) into official
/// USAS grades & pointers; publishing to the Student App is controlled by Super Admin.
class LecturerGradingView extends StatefulWidget {
  const LecturerGradingView({
    required this.offerings,
    required this.selectedOffering,
    required this.offeringStudents,
    required this.courseGrades,
    required this.busy,
    required this.onSelectOffering,
    this.onSaveGrade,
    this.onOpenCarryMarks,
    this.onOpenExamMarks,
    super.key,
  });

  final List<CourseOffering> offerings;
  final CourseOffering? selectedOffering;
  final List<LecturerOfferingStudent> offeringStudents;
  final List<LecturerCourseGrade> courseGrades;
  final bool busy;
  final ValueChanged<CourseOffering> onSelectOffering;
  final Future<void> Function({
    required String studentUid,
    required double totalMark,
    required String status,
  })?
  onSaveGrade;
  final VoidCallback? onOpenCarryMarks;
  final VoidCallback? onOpenExamMarks;

  @override
  State<LecturerGradingView> createState() => _LecturerGradingViewState();
}

class _LecturerGradingViewState extends State<LecturerGradingView> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final offering = widget.selectedOffering;
    final gradeByUid = {for (final g in widget.courseGrades) g.studentUid: g};

    final totalStudents = widget.offeringStudents.length;
    final completeCount = widget.offeringStudents
        .where((s) => gradeByUid[s.studentUid]?.isComplete == true)
        .length;
    final publishedCount = widget.offeringStudents
        .where((s) => gradeByUid[s.studentUid]?.status == 'published')
        .length;
    final pendingCount = totalStudents - completeCount;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredStudents = widget.offeringStudents.where((s) {
      if (query.isEmpty) return true;
      return s.displayName.toLowerCase().contains(query) ||
          s.matricNumber.toLowerCase().contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Academic Grading',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'PlusJakartaSans',
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Read-only combined summary of Carry Marks (60%) + Exam Marks (40%). Super Admin publishes completed grades to the Student App.',
                  style: TextStyle(color: AppColors.slate, fontSize: 14),
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (widget.onOpenCarryMarks != null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: widget.onOpenCarryMarks,
                    icon: const Icon(LucideIcons.clipboardList, size: 15),
                    label: const Text('Carry Marks (60%)'),
                  ),
                if (widget.onOpenExamMarks != null)
                  FilledButton.icon(
                    onPressed: widget.onOpenExamMarks,
                    style: FilledButton.styleFrom(
                      backgroundColor: kLecturerPrimaryBlue,
                      minimumSize: const Size(0, 40),
                    ),
                    icon: const Icon(LucideIcons.fileCheck2, size: 15),
                    label: const Text('Exam Marks (40%)'),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 20),
        lecturerCard(
          child: Wrap(
            spacing: 16,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: 380,
                child: AdminLabeledField(
                  label: 'Assigned Course Offering',
                  child: widget.offerings.isEmpty
                      ? const Text(
                          'No courses assigned yet.',
                          style: TextStyle(color: AppColors.slate),
                        )
                      : PortalDropdownField<String>(
                          key: const ValueKey('lecturer-grading-course-select'),
                          value: offering?.id ?? widget.offerings.first.id,
                          options: [
                            for (final o in widget.offerings)
                              PortalDropdownOption(
                                value: o.id,
                                label: _gradingOfferingLabel(o),
                              ),
                          ],
                          onChanged: (id) {
                            if (id == null) return;
                            final match = widget.offerings.where(
                              (o) => o.id == id,
                            );
                            if (match.isNotEmpty) {
                              widget.onSelectOffering(match.first);
                            }
                          },
                        ),
                ),
              ),
              SizedBox(
                width: 300,
                child: AdminLabeledField(
                  label: 'Search Student',
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: adminInputDecoration(
                      hintText: 'Filter by name or matric number...',
                      prefixIcon: const Icon(LucideIcons.search, size: 18),
                      suffixIcon: _searchCtrl.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () => setState(_searchCtrl.clear),
                              icon: const Icon(LucideIcons.x, size: 16),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _buildKpiRow(
          context,
          cards: [
            _kpiCard(
              label: 'Enrolled Students',
              value: '$totalStudents',
              subtitle: offering?.groupId ?? 'Selected course',
              icon: LucideIcons.users,
              iconBg: const Color(0xFFEFF6FF),
              iconColor: kLecturerPrimaryBlue,
            ),
            _kpiCard(
              label: 'Complete Grades',
              value: '$completeCount / $totalStudents',
              subtitle: 'Carry + Exam entered',
              icon: LucideIcons.award,
              iconBg: const Color(0xFFECFDF5),
              iconColor: const Color(0xFF059669),
            ),
            _kpiCard(
              label: 'Pending Marks',
              value: '$pendingCount',
              subtitle: 'Awaiting Carry or Exam',
              icon: LucideIcons.clock,
              iconBg: const Color(0xFFFFFBEB),
              iconColor: const Color(0xFFD97706),
            ),
            _kpiCard(
              label: 'Published to Students',
              value: '$publishedCount',
              subtitle: 'Pushed by Super Admin',
              icon: LucideIcons.send,
              iconBg: const Color(0xFFF0F9FF),
              iconColor: const Color(0xFF0284C7),
            ),
          ],
        ),
        const SizedBox(height: 18),
        lecturerCard(
          padding: EdgeInsets.zero,
          child: filteredStudents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No students enrolled in this course offering.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 820),
                    child: DataTable(
                      columnSpacing: 22,
                      headingRowColor: const WidgetStatePropertyAll(
                        Color(0xFFF8FAFC),
                      ),
                      dataRowMinHeight: 58,
                      dataRowMaxHeight: 68,
                      columns: const [
                        DataColumn(label: Text('Student')),
                        DataColumn(label: Text('Matric No.')),
                        DataColumn(label: Text('Carry (/60)')),
                        DataColumn(label: Text('Exam (/40)')),
                        DataColumn(label: Text('Total (/100)')),
                        DataColumn(label: Text('Grade')),
                        DataColumn(label: Text('GPA')),
                        DataColumn(label: Text('Result')),
                        DataColumn(label: Text('Status')),
                      ],
                      rows: filteredStudents.map((student) {
                        final g = gradeByUid[student.studentUid];
                        final complete = g?.isComplete == true;
                        final passed = complete && (g?.gradePoint ?? 0) >= 2.0;
                        return DataRow(
                          cells: [
                            DataCell(
                              Text(
                                student.displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                student.matricNumber.toUpperCase(),
                                style: const TextStyle(
                                  color: AppColors.slate,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                g?.carryMark != null
                                    ? _formatMarkNum(g!.carryMark!)
                                    : '—',
                                style: const TextStyle(color: AppColors.ink),
                              ),
                            ),
                            DataCell(
                              Text(
                                g?.examMark != null
                                    ? _formatMarkNum(g!.examMark!)
                                    : '—',
                                style: const TextStyle(color: AppColors.ink),
                              ),
                            ),
                            DataCell(
                              Text(
                                complete && g?.totalMark != null
                                    ? _formatMarkDisplay(g!.totalMark!)
                                    : '—',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                complete ? g!.grade : '—',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                complete
                                    ? g!.gradePoint.toStringAsFixed(2)
                                    : '—',
                                style: const TextStyle(color: AppColors.ink),
                              ),
                            ),
                            DataCell(
                              !complete
                                  ? const Text(
                                      '—',
                                      style: TextStyle(color: AppColors.slate),
                                    )
                                  : _statusPill(
                                      label: passed ? 'Pass' : 'Fail',
                                      bg: passed
                                          ? const Color(0xFFDCFCE7)
                                          : const Color(0xFFFEE2E2),
                                      fg: passed
                                          ? const Color(0xFF166534)
                                          : const Color(0xFF991B1B),
                                    ),
                            ),
                            DataCell(_resultStatusBadge(g)),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

Widget _resultStatusBadge(LecturerCourseGrade? g) {
  if (g == null || !g.isComplete) {
    return _statusPill(
      label: 'Pending',
      bg: const Color(0xFFFEF3C7),
      fg: const Color(0xFF92400E),
    );
  }
  if (g.status == 'published') {
    return _statusPill(
      label: 'Published',
      bg: const Color(0xFFDCFCE7),
      fg: const Color(0xFF166534),
    );
  }
  return _statusPill(
    label: 'Draft',
    bg: const Color(0xFFEFF6FF),
    fg: const Color(0xFF1D4ED8),
  );
}

Widget _statusPill({
  required String label,
  required Color bg,
  required Color fg,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: fg,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

Widget _buildKpiRow(BuildContext context, {required List<Widget> cards}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 860;
      if (compact) {
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: cards
              .map((c) => SizedBox(width: (constraints.maxWidth - 12) / 2, child: c))
              .toList(),
        );
      }
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i != cards.length - 1) const SizedBox(width: 14),
          ],
        ],
      );
    },
  );
}

Widget _kpiCard({
  required String label,
  required String value,
  required String subtitle,
  required IconData icon,
  required Color iconBg,
  required Color iconColor,
}) {
  return lecturerCard(
    padding: const EdgeInsets.all(16),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.slate,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'PlusJakartaSans',
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.slate,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
