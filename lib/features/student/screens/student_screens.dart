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
      IconButton(
        onPressed: onOpenSettings,
        tooltip: 'Settings',
        icon: const Icon(Icons.settings_outlined),
      ),
    ],
    body: _scroll([
      StudentCard(
        child: Column(
          children: [
            const CircleAvatar(
              radius: 52,
              backgroundColor: AppColors.paleBlue,
              child: Icon(
                Icons.person_outline,
                size: 52,
                color: AppColors.brandCyan,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              user.displayName?.trim().isNotEmpty == true
                  ? user.displayName!
                  : 'Name unavailable',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Student',
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(color: AppColors.slate),
            ),
          ],
        ),
      ),
      _ProfileSection(
        title: 'Student information',
        rows: [
          ('Matric number', user.matricNumber ?? 'Unavailable'),
          ('Email', user.email ?? 'Unavailable'),
        ],
      ),
      _ProfileSection(
        title: 'Academic information',
        rows: const [('Programme', 'Not available in the current profile')],
      ),
      _ProfileSection(
        title: 'Parents & Guardians',
        rows: const [('Information', 'Not provided in the current profile')],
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
      const StudentCard(
        child: Text(
          'Keep your account secure. Never share your password with anyone.',
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      const StudentCard(
        child: Text(
          'Password reset is not available in SmartUMC. The student sign-in alias is not a real email address.',
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      OutlinedButton.icon(
        onPressed: onContactAdministrator,
        icon: const Icon(Icons.support_agent),
        label: const Text('Administrator help'),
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
  @override
  Widget build(BuildContext context) => const StudentPageScaffold(
    title: 'About SmartUMC',
    body: Center(
      child: StudentCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 38,
              backgroundColor: AppColors.paleBlue,
              child: Icon(
                Icons.school_outlined,
                size: 40,
                color: AppColors.brandCyan,
              ),
            ),
            SizedBox(height: AppSpacing.md),
            Text(
              'SmartUMC',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            SizedBox(height: AppSpacing.sm),
            Text(
              'A student application for academic information and campus activities.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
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

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({required this.title, required this.rows});
  final String title;
  final List<(String, String)> rows;
  @override
  Widget build(BuildContext context) => StudentCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const Divider(height: AppSpacing.lg),
        ...rows.map(
          (row) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    row.$1,
                    style: const TextStyle(color: AppColors.slate),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(child: Text(row.$2, textAlign: TextAlign.end)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
