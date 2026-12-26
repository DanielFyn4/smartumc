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

String _formatMarkDisplay(double mark) {
  if (mark % 1 == 0) return '${mark.toInt()}%';
  return '${mark.toStringAsFixed(1)}%';
}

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

/// Lecturer Academic Grading workspace.
/// Allows lecturers to enter total marks (0-100) and publish auto-calculated
/// USAS course grades for students enrolled in their assigned course offerings.
class LecturerGradingView extends StatefulWidget {
  const LecturerGradingView({
    required this.offerings,
    required this.selectedOffering,
    required this.offeringStudents,
    required this.courseGrades,
    required this.busy,
    required this.onSelectOffering,
    required this.onSaveGrade,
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
  })
  onSaveGrade;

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
    final gradeByUid = {
      for (final g in widget.courseGrades) g.studentUid: g,
    };

    final totalStudents = widget.offeringStudents.length;
    final gradedCount = widget.offeringStudents
        .where((s) => gradeByUid.containsKey(s.studentUid))
        .length;
    final publishedCount = widget.offeringStudents
        .where((s) => gradeByUid[s.studentUid]?.status == 'published')
        .length;
    final pendingCount = totalStudents - gradedCount;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredStudents = widget.offeringStudents.where((s) {
      if (query.isEmpty) return true;
      return s.displayName.toLowerCase().contains(query) ||
          s.matricNumber.toLowerCase().contains(query);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Academic Grading',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            fontFamily: 'PlusJakartaSans',
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Record and publish final grades for students enrolled in your assigned courses.',
          style: TextStyle(color: AppColors.slate, fontSize: 14),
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
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 860;
            final cards = [
              _kpiCard(
                label: 'Enrolled Students',
                value: '$totalStudents',
                subtitle: offering?.groupId ?? 'Selected course',
                icon: LucideIcons.users,
                iconBg: const Color(0xFFEFF6FF),
                iconColor: kLecturerPrimaryBlue,
              ),
              _kpiCard(
                label: 'Graded',
                value: '$gradedCount',
                subtitle: 'Draft or published',
                icon: LucideIcons.award,
                iconBg: const Color(0xFFEEF2FF),
                iconColor: const Color(0xFF4F46E5),
              ),
              _kpiCard(
                label: 'Published',
                value: '$publishedCount',
                subtitle: 'Visible to students',
                icon: LucideIcons.circleCheck,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF059669),
              ),
              _kpiCard(
                label: 'Pending Grading',
                value: '$pendingCount',
                subtitle: 'Awaiting lecturer marks',
                icon: LucideIcons.clock,
                iconBg: const Color(0xFFFFFBEB),
                iconColor: const Color(0xFFD97706),
              ),
            ];
            if (compact) {
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: cards
                    .map((c) => SizedBox(width: 240, child: c))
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
        lecturerCard(
          padding: EdgeInsets.zero,
          child: widget.busy && filteredStudents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: CircularProgressIndicator()),
                )
              : filteredStudents.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No enrolled students found for this course.',
                      style: TextStyle(color: AppColors.slate, fontSize: 14),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          const Color(0xFFF8FAFC),
                        ),
                        columnSpacing: 24,
                        dataRowMinHeight: 56,
                        dataRowMaxHeight: 64,
                        columns: const [
                          DataColumn(label: Text('Student')),
                          DataColumn(label: Text('Matric Number')),
                          DataColumn(label: Text('Total Mark')),
                          DataColumn(label: Text('Grade')),
                          DataColumn(label: Text('GPA Point')),
                          DataColumn(label: Text('Status')),
                          DataColumn(label: Text('Action')),
                        ],
                        rows: filteredStudents.map((student) {
                          final existing = gradeByUid[student.studentUid];
                          final hasGrade = existing != null;
                          return DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  student.displayName,
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontWeight: FontWeight.w600,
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
                                  existing?.totalMark != null
                                      ? _formatMarkDisplay(existing!.totalMark!)
                                      : '-',
                                  style: TextStyle(
                                    color: existing?.totalMark != null
                                        ? AppColors.ink
                                        : AppColors.slate,
                                    fontWeight: existing?.totalMark != null
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              DataCell(
                                hasGrade
                                    ? _gpaPill(
                                        existing.grade,
                                        existing.gradePoint,
                                      )
                                    : const Text(
                                        'Not graded',
                                        style: TextStyle(
                                          color: AppColors.slate,
                                          fontStyle: FontStyle.italic,
                                        ),
                                      ),
                              ),
                              DataCell(
                                Text(
                                  hasGrade
                                      ? existing.gradePoint.toStringAsFixed(2)
                                      : '-',
                                  style: TextStyle(
                                    color: hasGrade
                                        ? AppColors.ink
                                        : AppColors.slate,
                                    fontWeight: hasGrade
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              ),
                              DataCell(
                                _statusBadge(
                                  hasGrade ? existing.status : 'pending',
                                ),
                              ),
                              DataCell(
                                FilledButton.icon(
                                  key: ValueKey(
                                    'grade-student-${student.studentUid}',
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: hasGrade
                                        ? const Color(0xFFEFF6FF)
                                        : kLecturerPrimaryBlue,
                                    foregroundColor: hasGrade
                                        ? kLecturerPrimaryBlue
                                        : AppColors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: widget.busy
                                      ? null
                                      : () => _openGradeModal(
                                          context,
                                          student,
                                          existing,
                                        ),
                                  icon: Icon(
                                    hasGrade
                                        ? LucideIcons.pencil
                                        : LucideIcons.award,
                                    size: 14,
                                  ),
                                  label: Text(
                                    hasGrade ? 'Edit Mark' : 'Enter Mark',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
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
        ),
      ],
    );
  }

  Future<void> _openGradeModal(
    BuildContext context,
    LecturerOfferingStudent student,
    LecturerCourseGrade? existing,
  ) async {
    final initialMark = existing?.totalMark;
    var markText = initialMark != null
        ? (initialMark % 1 == 0
              ? initialMark.toInt().toString()
              : initialMark.toStringAsFixed(1))
        : '';
    var selectedStatus = existing?.status ?? 'published';
    String? validationError;

    double? parseValidMark(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      final value = double.tryParse(trimmed);
      if (value == null || !value.isFinite || value < 0 || value > 100) {
        return null;
      }
      return value;
    }

    final savedMark = await showAdminFormModal<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final parsed = parseValidMark(markText);
          final computed = parsed != null ? calculateUsasGrade(parsed) : null;
          return AdminFormModal(
            title: existing == null ? 'Enter Student Mark' : 'Update Mark',
            subtitle:
                '${student.displayName} (${student.matricNumber.toUpperCase()})',
            icon: LucideIcons.award,
            primaryLabel: 'Save Grade',
            maxWidth: 520,
            onSubmit: () {
              final value = parseValidMark(markText);
              if (value == null) {
                setLocal(
                  () => validationError =
                      'Enter a valid mark between 0 and 100.',
                );
                return;
              }
              Navigator.pop(ctx, value);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminModalRow(
                  left: AdminLabeledField(
                    label: 'Total Mark (0 – 100)',
                    requiredField: true,
                    child: TextFormField(
                      key: const ValueKey('lecturer-mark-input'),
                      initialValue: markText,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: adminInputDecoration(
                        hintText: 'e.g. 82 or 78.5',
                      ).copyWith(
                        errorText: validationError,
                        suffixText: '/ 100',
                      ),
                      onChanged: (v) => setLocal(() {
                        markText = v;
                        validationError = null;
                      }),
                    ),
                  ),
                  right: AdminLabeledField(
                    label: 'Visibility Status',
                    requiredField: true,
                    child: PortalDropdownField<String>(
                      value: selectedStatus,
                      options: const [
                        PortalDropdownOption(
                          value: 'published',
                          label: 'Published (Visible)',
                        ),
                        PortalDropdownOption(
                          value: 'draft',
                          label: 'Draft (Hidden)',
                        ),
                      ],
                      onChanged: (v) =>
                          setLocal(() => selectedStatus = v ?? 'published'),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kLecturerBorder),
                  ),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'USAS Calculated Grade:',
                        style: TextStyle(
                          color: AppColors.slate,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (computed != null)
                        _gpaPill(
                          '${computed.grade} · ${computed.gradePoint.toStringAsFixed(2)} (${computed.passed ? 'Pass' : 'Fail'})',
                          computed.gradePoint,
                        )
                      else
                        const Text(
                          'Enter a mark (0–100)',
                          style: TextStyle(
                            color: AppColors.slate,
                            fontSize: 12.5,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'USAS Scale: 80–100 = A (4.00) · 75–79 = A- (3.67–3.93) · 70–74 = B+ (3.33–3.60) · 65–69 = B (3.00–3.27) · 50–54 = C (2.00–2.27) · ≤ 1.99 = Fail.',
                  style: TextStyle(
                    color: AppColors.slate,
                    fontSize: 11.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (savedMark != null) {
      await widget.onSaveGrade(
        studentUid: student.studentUid,
        totalMark: savedMark,
        status: selectedStatus,
      );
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
        border: Border.all(color: kLecturerBorder),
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

  Widget _gpaPill(String label, double gradePoint) {
    final (bg, fg) = gradePoint >= 3.50
        ? (const Color(0xFFECFDF5), const Color(0xFF047857))
        : gradePoint >= 2.00
        ? (const Color(0xFFFFFBEB), const Color(0xFFB45309))
        : (const Color(0xFFFEF2F2), const Color(0xFFB91C1C));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _statusBadge(String status) {
    final (bg, fg, label) = switch (status) {
      'published' => (
        const Color(0xFFECFDF5),
        const Color(0xFF047857),
        'Published',
      ),
      'draft' => (
        const Color(0xFFFFFBEB),
        const Color(0xFFB45309),
        'Draft',
      ),
      _ => (
        const Color(0xFFF1F5F9),
        const Color(0xFF475569),
        'Pending',
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
