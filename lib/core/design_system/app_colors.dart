import 'package:flutter/material.dart';

/// Color tokens sampled from the approved SmartUMC Figma login design,
/// paired with a low-glare slate-navy dark palette.
abstract final class AppColors {
  static const brandCyan = Color(0xFF0085B0);
  static const actionBlue = Color(0xFF1A6EBF);
  static const brandNavy = Color(0xFF163653);
  static const navy = Color(0xFF1A3A5C);
  static const ink = Color(0xFF0F172A);
  static const body = Color(0xFF22252A);
  static const slate = Color(0xFF64748B);
  static const muted = Color(0xFF50647A);
  static const background = Color(0xFFF8FAFC);
  static const paleBlue = Color(0xFFF0F6FF);
  static const paleBlueBorder = Color(0xFFC8D8EC);
  static const divider = Color(0xFFE0E8F0);
  static const progressTrack = Color(0xFFE2E8F0);
  static const white = Color(0xFFFFFFFF);

  // Dark theme palette (soft slate-navy, low glare).
  static const darkBackground = Color(0xFF0F172A);
  static const darkSurface = Color(0xFF1E293B);
  static const darkSurfaceElevated = Color(0xFF263348);
  static const darkBorder = Color(0xFF334155);
  static const darkInk = Color(0xFFF1F5F9);
  static const darkBody = Color(0xFFCBD5E1);
  static const darkMuted = Color(0xFF94A3B8);
  static const darkCyan = Color(0xFF38BDF8);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color backgroundOf(BuildContext context) =>
      isDark(context) ? darkBackground : background;

  static Color surfaceOf(BuildContext context) =>
      isDark(context) ? darkSurface : white;

  static Color paleSurfaceOf(BuildContext context) =>
      isDark(context) ? darkSurfaceElevated : paleBlue;

  static Color inkOf(BuildContext context) => isDark(context) ? darkInk : ink;

  static Color bodyOf(BuildContext context) =>
      isDark(context) ? darkBody : body;

  static Color mutedOf(BuildContext context) =>
      isDark(context) ? darkMuted : slate;

  static Color borderOf(BuildContext context) =>
      isDark(context) ? darkBorder : progressTrack;

  static Color dividerOf(BuildContext context) =>
      isDark(context) ? darkBorder : const Color(0xFFF1F5F9);

  static Color accentOf(BuildContext context) =>
      isDark(context) ? darkCyan : brandCyan;
}
