import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/design_system/app_colors.dart';
import '../portal/student_portal_models.dart';
import '../portal/student_portal_repository.dart';

/// Built-in fallback motivation quotes shown immediately on Frame 0 before live
/// Admin-managed quotes from `dailyQuotes` arrive (or when offline).
const List<StudentDailyQuote> kDefaultDailyQuotes = [
  StudentDailyQuote(
    id: 'default_01',
    quoteText:
        'You have power over your mind, not outside events. Realize this, and you will find strength.',
    author: 'Marcus Aurelius',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_02',
    quoteText: 'We suffer more often in imagination than in reality.',
    author: 'Seneca',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_03',
    quoteText:
        'It is not what happens to you, but how you react to it that matters.',
    author: 'Epictetus',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_04',
    quoteText:
        'The impediment to action advances action. What stands in the way becomes the way.',
    author: 'Marcus Aurelius',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_05',
    quoteText: 'Luck is what happens when preparation meets opportunity.',
    author: 'Seneca',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_06',
    quoteText: 'Small steps every day add up to big results.',
    author: 'SmartUMC Campus',
    category: 'Growth',
  ),
  StudentDailyQuote(
    id: 'default_07',
    quoteText:
        'We are what we repeatedly do. Excellence, then, is not an act, but a habit.',
    author: 'Aristotle',
    category: 'Discipline',
  ),
  StudentDailyQuote(
    id: 'default_08',
    quoteText:
        'It does not matter how slowly you go as long as you do not stop.',
    author: 'Confucius',
    category: 'Resilience',
  ),
  StudentDailyQuote(
    id: 'default_09',
    quoteText:
        'First say to yourself what you would be; and then do what you have to do.',
    author: 'Epictetus',
    category: 'Stoicism',
  ),
  StudentDailyQuote(
    id: 'default_10',
    quoteText:
        'Focus on the process, and the progress will take care of itself.',
    author: 'SmartUMC Campus',
    category: 'Focus',
  ),
];

/// Special Daily Motivation hero card on the Student Homepage.
/// Rotates smoothly every 1 minute (and on tap) using Admin-managed quotes
/// from Firestore, with a plain-text `DAILY MOTIVATION` header (no badge).
class DailyMotivationCard extends StatefulWidget {
  const DailyMotivationCard({
    this.portalRepository,
    this.nowProvider = DateTime.now,
    this.rotationInterval = const Duration(minutes: 1),
    super.key,
  });

  final StudentPortalRepository? portalRepository;
  final DateTime Function() nowProvider;
  final Duration rotationInterval;

  @override
  State<DailyMotivationCard> createState() => _DailyMotivationCardState();
}

class _DailyMotivationCardState extends State<DailyMotivationCard> {
  List<StudentDailyQuote> _quotes = kDefaultDailyQuotes;
  late int _currentIndex =
      widget.nowProvider().minute % kDefaultDailyQuotes.length;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadLiveQuotes();
    _timer = Timer.periodic(widget.rotationInterval, (_) => _nextQuote());
  }

  Future<void> _loadLiveQuotes() async {
    final repo = widget.portalRepository;
    if (repo == null) return;
    try {
      final fetched = await repo.fetchDailyQuotes();
      if (!mounted || fetched.isEmpty) return;
      setState(() {
        _quotes = fetched;
        _currentIndex = widget.nowProvider().minute % fetched.length;
      });
    } catch (_) {
      // Keep default quotes on transient errors.
    }
  }

  void _nextQuote() {
    if (!mounted || _quotes.length <= 1) return;
    setState(() {
      _currentIndex = (_currentIndex + 1) % _quotes.length;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final quote = _quotes[_currentIndex % _quotes.length];

    return GestureDetector(
      key: const ValueKey('student-daily-motivation-card'),
      onTap: _nextQuote,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? const [
                    Color(0xFF1F346B),
                    Color(0xFF4B377B),
                    Color(0xFF9F5368),
                    Color(0xFFC47364),
                  ]
                : const [
                    Color(0xFF28438C),
                    Color(0xFF5D4693),
                    Color(0xFFC86F82),
                    Color(0xFFEC9679),
                  ],
            stops: const [0.0, 0.36, 0.74, 1.0],
          ),
          boxShadow: isDark
              ? const []
              : [
                  BoxShadow(
                    color: const Color(0xFF28438C).withValues(alpha: 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _MotivationWavePainter()),
              ),
              Positioned(
                top: 4,
                right: 16,
                child: IgnorePointer(
                  child: Text(
                    '\u201D',
                    style: TextStyle(
                      fontFamily: 'PlusJakartaSans',
                      fontSize: 96,
                      height: 1.0,
                      fontWeight: FontWeight.w800,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 22, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DAILY MOTIVATION',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 10),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.08),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: Column(
                        key: ValueKey('quote-${quote.id}-$_currentIndex'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            quote.quoteText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                              height: 1.38,
                              letterSpacing: -0.15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            quote.author,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.82),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MotivationWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final path1 = Path()
      ..moveTo(0, size.height * 0.72)
      ..quadraticBezierTo(
        size.width * 0.35,
        size.height * 0.48,
        size.width * 0.7,
        size.height * 0.78,
      )
      ..quadraticBezierTo(
        size.width * 0.88,
        size.height * 0.92,
        size.width,
        size.height * 0.74,
      );
    canvas.drawPath(path1, wavePaint);

    final path2 = Path()
      ..moveTo(size.width * 0.18, 0)
      ..quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.34,
        size.width,
        size.height * 0.18,
      );
    canvas.drawPath(path2, wavePaint);

    final glowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.88, size.height * 0.84),
      44,
      glowPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
