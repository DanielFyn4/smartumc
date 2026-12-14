import 'package:flutter/material.dart';

import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_spacing.dart';
import '../../core/design_system/widgets/login_background.dart';

/// Transition screen matching Figma Login Successful (237:402) and
/// Log out Successful (243:127).
class AuthStatusScreen extends StatelessWidget {
  const AuthStatusScreen({required this.message, super.key});

  const AuthStatusScreen.loginSuccess({Key? key})
    : this(message: 'LOG IN SUCCESSFUL.', key: key);

  const AuthStatusScreen.logoutSuccess({Key? key})
    : this(message: 'LOG OUT SUCCESSFUL.', key: key);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LoginBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
