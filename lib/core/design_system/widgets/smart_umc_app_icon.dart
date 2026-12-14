import 'package:flutter/material.dart';

/// Displays the official university crest on the flat blue-to-purple gradient.
class SmartUmcAppIcon extends StatelessWidget {
  const SmartUmcAppIcon({
    this.size = 108,
    this.borderRadius = 24,
    super.key,
  });

  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final padding = size * 0.04;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0EA5E9),
            Color(0xFF2563EB),
            Color(0xFF6D28D9),
          ],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child: Image.asset(
        'assets/design/login/crest.png',
        fit: BoxFit.contain,
        semanticLabel: 'SmartUMC crest',
      ),
    );
  }
}
