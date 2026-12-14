import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';
import '../../core/design_system/widgets/login_background.dart';

/// Initial loading screen matching the SmartUMC Figma Splash Screen (237:182).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LoginBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final topInset = MediaQuery.paddingOf(context).top;
              final headerTop = (127 - topInset).clamp(32.0, 127.0);
              final contentWidth = math.min(constraints.maxWidth, 393.0);

              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: SizedBox(
                      width: contentWidth,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            children: [
                              SizedBox(height: headerTop),
                              Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(28),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.brandCyan.withValues(
                                        alpha: 0.08,
                                      ),
                                      blurRadius: 12,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: Image.asset(
                                      'assets/design/login/crest.png',
                                      width: 105,
                                      height: 105,
                                      fit: BoxFit.cover,
                                      semanticLabel: 'SmartUMC crest',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 23),
                              const Text(
                                'SmartUMC',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.brandNavy,
                                  fontSize: 34,
                                  fontWeight: FontWeight.w700,
                                  height: 1.18,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              const Text(
                                'Your campus, connected.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: AppColors.brandCyan,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Column(
                              children: [
                                Container(
                                  width: 72,
                                  height: 72,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Center(
                                    child: SvgPicture.asset(
                                      'assets/design/login/book_open.svg',
                                      width: 32,
                                      height: 32,
                                      fit: BoxFit.contain,
                                      excludeFromSemantics: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xl),
                                const Text(
                                  '“The beautiful thing about learning is that no one can take it away from you.”',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppColors.brandNavy,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w500,
                                    height: 1.5,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                const Text(
                                  'B.B. King',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppColors.slate,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 44),
                            child: Column(
                              children: [
                                const Text(
                                  'Preparing your campus experience...',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: AppColors.slate,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Container(
                                  width: 220,
                                  height: 4,
                                  clipBehavior: Clip.antiAlias,
                                  decoration: BoxDecoration(
                                    color: AppColors.progressTrack,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: AnimatedBuilder(
                                    animation: _progress,
                                    builder: (context, child) {
                                      return Align(
                                        alignment: Alignment(
                                          -1.0 + 2.0 * _progress.value,
                                          0,
                                        ),
                                        child: child,
                                      );
                                    },
                                    child: Container(
                                      width: 112,
                                      height: 4,
                                      decoration: BoxDecoration(
                                        color: AppColors.brandCyan,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                SvgPicture.asset(
                                  'assets/design/login/loading_dots.svg',
                                  width: 34,
                                  height: 6,
                                  fit: BoxFit.contain,
                                  excludeFromSemantics: true,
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
            },
          ),
        ),
      ),
    );
  }
}
