import 'package:flutter/material.dart';

import '../../../core/authentication/auth_user.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../student_routes.dart';
import '../widgets/student_page_scaffold.dart';

export '../attendance/qr_scanner_screen.dart';
export '../home/student_home_screen.dart';
export '../settings/student_settings_screens.dart';
export 'student_academic_screens.dart';

class ActivitiesScreen extends StatelessWidget {
  const ActivitiesScreen({required this.onOpen, super.key});
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => StudentPageScaffold(
    title: 'Activities',
    body: _scroll([
      const Text(
        'Your academic life, organised in one place.',
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.slate, fontSize: 14),
      ),
      _LinkCard(
        icon: Icons.calendar_today_outlined,
        title: 'My Class Schedule',
        subtitle: 'View your daily and weekly timetable',
        onTap: () => onOpen(StudentRoutes.timetable),
      ),
      _LinkCard(
        icon: Icons.bar_chart_rounded,
        title: 'Academic Progress',
        subtitle: 'Review GPA, CGPA and academic results',
        onTap: () => onOpen(StudentRoutes.academicProgress),
      ),
      _LinkCard(
        icon: Icons.event_note_outlined,
        title: 'Academic Calendar',
        subtitle: 'Important academic dates and deadlines',
        onTap: () => onOpen(StudentRoutes.academicCalendar),
      ),
      _LinkCard(
        icon: Icons.assignment_turned_in_outlined,
        title: 'Attendance History',
        subtitle: 'Review your personal attendance records',
        onTap: () => onOpen(StudentRoutes.attendanceHistory),
      ),
    ]),
  );
}

class StudentProfileScreen extends StatelessWidget {
  const StudentProfileScreen({
    required this.user,
    required this.onOpenSettings,
    super.key,
  });
  final AuthUser user;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) => StudentPageScaffold(
    title: 'Profile',
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: AppSpacing.md),
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.progressTrack),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              onPressed: onOpenSettings,
              tooltip: 'Settings',
              icon: const Icon(
                Icons.settings_outlined,
                color: AppColors.ink,
                size: 20,
              ),
            ),
          ),
        ),
      ),
    ],
    body: _scroll([
      StudentCard(
        child: Column(
          children: [
            Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.paleBlue,
                border: Border.all(color: AppColors.progressTrack, width: 3),
              ),
              child: const Icon(
                Icons.person_outline,
                size: 48,
                color: AppColors.brandCyan,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              user.displayName?.trim().isNotEmpty == true
                  ? user.displayName!
                  : 'Name unavailable',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Student',
              style: TextStyle(color: AppColors.slate, fontSize: 14),
            ),
          ],
        ),
      ),
      _ProfileSection(
        icon: Icons.person_outline,
        title: 'Student Information',
        rows: [
          ('Matric No', user.matricNumber ?? 'Unavailable'),
          ('Email', user.email ?? 'Unavailable'),
        ],
      ),
      const _ProfileSection(
        icon: Icons.school_outlined,
        title: 'Academic Information',
        rows: [('Programme', 'Not available in the current profile')],
      ),
      const _ProfileSection(
        icon: Icons.people_outline,
        title: 'Parents & Guardians',
        rows: [('Information', 'Not provided in the current profile')],
      ),
    ]),
  );
}

class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});
  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> {
  int _selected = 0;

  @override
  Widget build(BuildContext context) => StudentPageScaffold(
    title: 'Events',
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, AppSpacing.md, 0, 104),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _BulletinTabButton(
                  label: 'University Bulletin',
                  selected: _selected == 0,
                  onTap: () => setState(() => _selected = 0),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _BulletinTabButton(
                  label: 'Club Bulletins',
                  selected: _selected == 1,
                  onTap: () => setState(() => _selected = 1),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          StudentEmptyState(
            title: _selected == 0
                ? 'No university bulletins'
                : 'No club bulletins',
            message:
                'Bulletin content is not available yet. No announcements are being shown.',
            icon: Icons.campaign_outlined,
          ),
        ],
      ),
    ),
  );
}

class _BulletinTabButton extends StatelessWidget {
  const _BulletinTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.brandCyan : AppColors.white,
      borderRadius: BorderRadius.circular(20),
      elevation: 2,
      shadowColor: AppColors.ink.withValues(alpha: 0.08),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? AppColors.white : AppColors.ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SecurityPasswordScreen extends StatelessWidget {
  const SecurityPasswordScreen({
    required this.onContactAdministrator,
    required this.onLogout,
    super.key,
  });
  final VoidCallback onContactAdministrator;
  final VoidCallback onLogout;
  @override
  Widget build(BuildContext context) => StudentPageScaffold(
    title: 'Security & Password',
    body: _scroll([
      StudentCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.shield_outlined,
                color: AppColors.brandCyan,
                size: 24,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Keep your account secure',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Having trouble accessing your SmartUMC account? Our university administrator can help you reset your password.',
                    style: TextStyle(
                      color: AppColors.slate,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      StudentCard(
        color: AppColors.paleBlue,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Password Reset Assistance',
              style: TextStyle(
                color: AppColors.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'For security reasons, students cannot reset or change their passwords directly through SmartUMC. Please contact the university administrator to request a password reset.',
              style: TextStyle(
                color: AppColors.slate,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.brandCyan,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: onContactAdministrator,
              icon: const Icon(Icons.phone_outlined, size: 18),
              label: const Text('Contact Administrator'),
            ),
          ],
        ),
      ),
      StudentCard(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.shield_outlined,
                color: AppColors.brandCyan,
                size: 22,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Protect your account',
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    "Never share your password with anyone. Follow the university's official account recovery instructions.",
                    style: TextStyle(
                      color: AppColors.slate,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      TextButton.icon(
        onPressed: onLogout,
        icon: const Icon(Icons.logout),
        label: const Text('Sign out'),
      ),
    ]),
  );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  void _showInfoDialog(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StudentPageScaffold(
    title: 'About SmartUMC',
    body: _scroll([
      StudentCard(
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/design/login/crest.png',
                width: 88,
                height: 88,
                fit: BoxFit.cover,
                semanticLabel: 'SmartUMC crest',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'SmartUMC',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Version 1.0.0',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.brandCyan,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'A student university application for academic information, activities, events and QR attendance.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.slate,
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
      const Text(
        'INFORMATION & CREDITS',
        style: TextStyle(
          color: AppColors.slate,
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
      StudentCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            _AboutLinkRow(
              icon: Icons.shield_outlined,
              title: 'Privacy Policy',
              onTap: () => _showInfoDialog(
                context,
                'Privacy Policy',
                'SmartUMC collects only the academic and attendance verification data required for university demonstration workflows.',
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            _AboutLinkRow(
              icon: Icons.description_outlined,
              title: 'Terms of Use',
              onTap: () => _showInfoDialog(
                context,
                'Terms of Use',
                'SmartUMC is an academic FYP demonstration application using synthetic demonstration records.',
              ),
            ),
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            _AboutLinkRow(
              icon: Icons.groups_outlined,
              title: 'Development Team / Credits',
              onTap: () => _showInfoDialog(
                context,
                'Development Team / Credits',
                'Built for the Diploma in Information Technology (DIT) SmartUMC Final Year Project.',
              ),
            ),
          ],
        ),
      ),
    ]),
  );
}

class UnknownStudentScreen extends StatelessWidget {
  const UnknownStudentScreen({super.key});
  @override
  Widget build(BuildContext context) => const StudentPageScaffold(
    title: 'Unavailable',
    body: Center(child: Text('This screen is unavailable.')),
  );
}

Widget _scroll(List<Widget> children) => SingleChildScrollView(
  padding: const EdgeInsets.fromLTRB(0, AppSpacing.md, 0, 104),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(height: AppSpacing.md),
        children[i],
      ],
    ],
  ),
);

class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: StudentCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppColors.brandCyan, size: 24),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: AppColors.slate,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            const Icon(
              Icons.arrow_forward,
              size: 20,
              color: AppColors.slate,
            ),
          ],
        ),
      ),
    ),
  );
}

class _AboutLinkRow extends StatelessWidget {
  const _AboutLinkRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.paleBlue,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.brandCyan, size: 20),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Icon(Icons.arrow_forward, size: 18, color: AppColors.slate),
        ],
      ),
    ),
  );
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.icon,
    required this.title,
    required this.rows,
  });
  final IconData icon;
  final String title;
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => StudentCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 26,
              decoration: BoxDecoration(
                color: AppColors.paleBlue,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Icon(icon, color: AppColors.brandCyan, size: 16),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: Color(0xFFF1F5F9)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    rows[i].$1,
                    style: const TextStyle(
                      color: AppColors.slate,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    rows[i].$2,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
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
