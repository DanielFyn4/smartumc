import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/authentication/auth_service.dart';
import '../../core/design_system/app_colors.dart';
import '../../core/design_system/app_theme.dart';
import '../../core/design_system/widgets/smart_umc_app_icon.dart';
import '../../core/firebase/smartumc_callable.dart';
import '../admin/admin_repository.dart';

enum WebPortalRoleTab { superAdmin, lecturer }

class StaffCaptchaChallenge {
  const StaffCaptchaChallenge({
    required this.challengeToken,
    required this.imageBytes,
  });

  final String challengeToken;
  final Uint8List imageBytes;
}

abstract interface class StaffLoginCaptchaClient {
  Future<StaffCaptchaChallenge> createChallenge();
  Future<void> verifyChallenge({
    required String challengeToken,
    required String answer,
  });
}

class FirebaseStaffLoginCaptchaClient implements StaffLoginCaptchaClient {
  FirebaseStaffLoginCaptchaClient({FirebaseFunctions? functions})
      : _functionsOverride = functions;

  final FirebaseFunctions? _functionsOverride;

  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;

  @override
  Future<StaffCaptchaChallenge> createChallenge() async {
    final callable = smartUmcCallable(_functions, 'createStaffLoginCaptcha');
    final result = await callable.call<dynamic>(<String, dynamic>{});
    final data = result.data is Map
        ? Map<String, dynamic>.from(result.data as Map)
        : <String, dynamic>{};
    final token = (data['challengeToken'] ?? '').toString().trim();
    final imageDataUrl = (data['imageDataUrl'] ?? '').toString().trim();
    if (token.isEmpty || !imageDataUrl.contains(',')) {
      throw StateError('Invalid CAPTCHA challenge response.');
    }
    final bytes = base64Decode(imageDataUrl.split(',').last);
    return StaffCaptchaChallenge(challengeToken: token, imageBytes: bytes);
  }

  @override
  Future<void> verifyChallenge({
    required String challengeToken,
    required String answer,
  }) async {
    final callable = smartUmcCallable(_functions, 'verifyStaffLoginCaptcha');
    await callable.call<dynamic>({
      'challengeToken': challengeToken,
      'answer': answer.trim().toUpperCase(),
    });
  }
}

/// Split-screen Web Administration & Lecturer Portal Login (PDF Pages 1 & 6).
/// Uses solid SmartUMC primary blue (#1A6EBF) for primary CTAs and active states.
class WebPortalLoginScreen extends StatefulWidget {
  const WebPortalLoginScreen({
    required this.authService,
    this.captchaClient,
    this.enableAmbientAnimation = true,
    this.message,
    super.key,
  });

  final AuthService authService;
  final StaffLoginCaptchaClient? captchaClient;
  final bool enableAmbientAnimation;
  final String? message;

  @override
  State<WebPortalLoginScreen> createState() => _WebPortalLoginScreenState();
}

class _WebPortalLoginScreenState extends State<WebPortalLoginScreen> {
  static const _primaryBlue = Color(0xFF1A6EBF);
  static const _primaryBlueDark = Color(0xFF155A9E);

  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  WebPortalRoleTab _selectedRole = WebPortalRoleTab.superAdmin;
  bool _obscurePassword = true;
  bool _submitting = false;
  bool _loadingCaptcha = false;
  StaffCaptchaChallenge? _captcha;
  String? _captchaLoadError;
  String? _errorMessage;

  StaffLoginCaptchaClient? get _effectiveCaptchaClient {
    if (widget.captchaClient != null) return widget.captchaClient;
    if (Firebase.apps.isNotEmpty) return FirebaseStaffLoginCaptchaClient();
    return null;
  }

  bool get _captchaEnabled => _effectiveCaptchaClient != null;

  @override
  void initState() {
    super.initState();
    _errorMessage = widget.message;
    if (_captchaEnabled) {
      unawaited(_loadCaptcha());
    }
  }

  @override
  void didUpdateWidget(covariant WebPortalLoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.message != oldWidget.message && widget.message != null) {
      _errorMessage = widget.message;
    }
  }

  @override
  void dispose() {
    _identifierController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  Future<void> _loadCaptcha({bool clearInput = true}) async {
    final client = _effectiveCaptchaClient;
    if (client == null || _loadingCaptcha) return;
    setState(() {
      _loadingCaptcha = true;
      _captchaLoadError = null;
      if (clearInput) _captchaController.clear();
    });
    try {
      final challenge = await client.createChallenge();
      if (!mounted) return;
      setState(() {
        _captcha = challenge;
        _captchaLoadError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _captcha = null;
        _captchaLoadError = 'Unable to load security code. Tap refresh to retry.';
      });
    } finally {
      if (mounted) {
        setState(() => _loadingCaptcha = false);
      }
    }
  }

  String _classifyLoginFailure(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('user-disabled') || msg.contains('disabled')) {
      return 'account_disabled';
    }
    if (msg.contains('too-many-requests') || msg.contains('too many')) {
      return 'too_many_requests';
    }
    if (msg.contains('wrong-password') ||
        msg.contains('invalid-credential') ||
        msg.contains('user-not-found') ||
        msg.contains('invalid-email')) {
      return 'invalid_credentials';
    }
    if (msg.contains('role') || msg.contains('permission')) {
      return 'role_mismatch';
    }
    return 'invalid_credentials';
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final captchaClient = _effectiveCaptchaClient;
    if (captchaClient != null && _captcha == null) {
      setState(() {
        _errorMessage = 'Please wait for or refresh the security verification code.';
      });
      unawaited(_loadCaptcha());
      return;
    }

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    final rawIdentifier = _identifierController.text.trim();
    final isAdminTab = _selectedRole == WebPortalRoleTab.superAdmin;

    try {
      if (captchaClient != null && _captcha != null) {
        try {
          await captchaClient.verifyChallenge(
            challengeToken: _captcha!.challengeToken,
            answer: _captchaController.text,
          );
        } catch (captchaError) {
          if (!mounted) return;
          final msg = captchaError is FirebaseFunctionsException &&
                  (captchaError.message?.trim().isNotEmpty ?? false)
              ? captchaError.message!.trim()
              : 'Incorrect or expired security code. Please try again.';
          setState(() {
            _errorMessage = msg;
          });
          unawaited(_loadCaptcha());
          return;
        }
      }

      final user = await widget.authService.loginStaff(
        email: rawIdentifier,
        password: _passwordController.text,
      );
      if (user.role.isAdmin) {
        unawaited(
          FirebaseAdminRepository.logAdminAuthEventBestEffort(
            eventType: 'sign_in',
          ),
        );
      }
    } catch (error) {
      if (isAdminTab) {
        unawaited(
          FirebaseAdminRepository.logAdminAuthEventBestEffort(
            eventType: 'login_failed',
            identifier: rawIdentifier,
            reasonCode: _classifyLoginFailure(error),
          ),
        );
      }
      if (_captchaEnabled) {
        unawaited(_loadCaptcha());
      }
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Unable to sign in with those credentials.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.webPortal,
      child: Scaffold(
        key: const ValueKey('web-portal-login-screen'),
        backgroundColor: AppColors.white,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;
            if (!isWide) {
              return SingleChildScrollView(
                child: Column(
                  children: [
                    _buildBrandPanel(compact: true),
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: _buildLoginForm(),
                    ),
                  ],
                ),
              );
            }

            return Row(
              children: [
                Expanded(flex: 5, child: _buildBrandPanel(compact: false)),
                Expanded(
                  flex: 6,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 48,
                        vertical: 32,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: _buildLoginForm(),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBrandPanel({required bool compact}) {
    return _InteractiveBrandBackdrop(
      compact: compact,
      enableAmbientAnimation: widget.enableAmbientAnimation,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 24 : 48,
          vertical: compact ? 32 : 44,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SmartUmcAppIcon(size: 48, borderRadius: 12),
                const SizedBox(width: 14),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SmartUMC',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Universiti Sultan Azlan Shah',
                      style: TextStyle(
                        color: Color(0xFFDCEBFF),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (compact)
              const SizedBox(height: 24)
            else
              const Spacer(flex: 2),
            const Text(
              'Welcome to Academic Portal',
              style: TextStyle(
                color: AppColors.white,
                fontSize: 36,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Unified Campus Administration & Academic Management Portal for Universiti Sultan Azlan Shah.',
              style: TextStyle(
                color: Color(0xFFE2EEFF),
                fontSize: 15,
                height: 1.5,
              ),
            ),
            if (!compact) ...[
              const Spacer(flex: 3),
              const _PortalHighlightCard(
                icon: LucideIcons.shieldUser,
                title: 'Secure Role-Based Access',
                subtitle: 'Separate workspaces for Admins and Lecturers.',
              ),
              const SizedBox(height: 12),
              const _PortalHighlightCard(
                icon: LucideIcons.qrCode,
                title: 'Real-Time Attendance & Scheduling',
                subtitle: 'Live QR attendance sessions and timetable updates.',
              ),
              const SizedBox(height: 12),
              const _PortalHighlightCard(
                icon: LucideIcons.database,
                title: 'Centralized Academic Records',
                subtitle: 'Students, courses, and results in one place.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLoginForm() {
    final isAdmin = _selectedRole == WebPortalRoleTab.superAdmin;
    final identifierLabel =
        isAdmin ? 'Admin ID or Email' : 'Staff ID or University Email';
    const identifierHint = 'Enter your ID/Email';
    final ctaLabel = isAdmin ? 'Sign In as Admin' : 'Sign In as Lecturer';

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'PORTAL ACCESS',
            style: TextStyle(
              color: _primaryBlue,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sign in to your account',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 28,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Select your role and enter your university credentials.',
            style: TextStyle(color: AppColors.slate, fontSize: 14),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _RoleTogglePill(
                    key: const ValueKey('portal-role-super-admin'),
                    icon: LucideIcons.shield,
                    label: 'Admin',
                    selected: isAdmin,
                    onTap: () => setState(() {
                      _selectedRole = WebPortalRoleTab.superAdmin;
                      _errorMessage = null;
                    }),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _RoleTogglePill(
                    key: const ValueKey('portal-role-lecturer'),
                    icon: LucideIcons.graduationCap,
                    label: 'Lecturer',
                    selected: !isAdmin,
                    onTap: () => setState(() {
                      _selectedRole = WebPortalRoleTab.lecturer;
                      _errorMessage = null;
                    }),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: Align(
              key: ValueKey('id-label-$_selectedRole'),
              alignment: Alignment.centerLeft,
              child: Text(
                identifierLabel,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('portal-identifier-field'),
            controller: _identifierController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username, AutofillHints.email],
            decoration: InputDecoration(
              hintText: identifierHint,
              prefixIcon: const Icon(LucideIcons.mail, size: 20),
              filled: true,
              fillColor: AppColors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _primaryBlue, width: 1.8),
              ),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Enter your email or staff ID.';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          const Text(
            'Password',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('portal-password-field'),
            controller: _passwordController,
            obscureText: _obscurePassword,
            autofillHints: const [AutofillHints.password],
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'Enter your password',
              prefixIcon: const Icon(LucideIcons.lock, size: 20),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? LucideIcons.eyeOff
                      : LucideIcons.eye,
                  size: 20,
                  color: const Color(0xFF5A7A9A),
                ),
              ),
              filled: true,
              fillColor: AppColors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _primaryBlue, width: 1.8),
              ),
            ),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return 'Enter your password.';
              }
              return null;
            },
          ),
          if (_captchaEnabled) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(
                  LucideIcons.shieldCheck,
                  size: 15,
                  color: Color(0xFF475569),
                ),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'Security Verification',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Bot protection',
                  style: TextStyle(
                    color: AppColors.slate.withValues(alpha: 0.85),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 54,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: _loadingCaptcha
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _primaryBlue,
                                  ),
                                )
                              : _captcha != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(7),
                                      child: Image.memory(
                                        _captcha!.imageBytes,
                                        key: const ValueKey('portal-captcha-image'),
                                        height: 52,
                                        fit: BoxFit.contain,
                                      ),
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: Text(
                                        _captchaLoadError ??
                                            'Security code unavailable',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFFB91C1C),
                                        ),
                                      ),
                                    ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'New security code',
                        child: IconButton(
                          key: const ValueKey('portal-captcha-refresh'),
                          onPressed: _loadingCaptcha ? null : () => _loadCaptcha(),
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.white,
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                            minimumSize: const Size(44, 54),
                          ),
                          icon: const Icon(
                            LucideIcons.refreshCw,
                            size: 18,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const ValueKey('portal-captcha-field'),
                    controller: _captchaController,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 5,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                    ],
                    onFieldSubmitted: (_) => _submit(),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3.0,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Enter 5-character code',
                      hintStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0,
                      ),
                      prefixIcon: const Icon(LucideIcons.keyRound, size: 18),
                      filled: true,
                      fillColor: AppColors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: _primaryBlue,
                          width: 1.8,
                        ),
                      ),
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.length != 5) {
                        return 'Enter the 5-character security code above.';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(
                  color: Color(0xFFB91C1C),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 22),
          FilledButton(
            key: const ValueKey('portal-sign-in-button'),
            onPressed: _submitting ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _primaryBlue,
              disabledBackgroundColor: _primaryBlueDark.withValues(alpha: 0.65),
              foregroundColor: AppColors.white,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _submitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: AppColors.white,
                    ),
                  )
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: Row(
                      key: ValueKey('cta-$_selectedRole'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          ctaLabel,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(LucideIcons.arrowRight, size: 18),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 20),
          const Divider(color: Color(0xFFE2E8F0)),
          const SizedBox(height: 12),
          const Text(
            'Need access? Contact IT Support & System Administration (05-7732 311).',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.slate, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _RoleTogglePill extends StatelessWidget {
  const _RoleTogglePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF1A6EBF) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? AppColors.white : AppColors.slate,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? AppColors.white : AppColors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PortalHighlightCard extends StatelessWidget {
  const _PortalHighlightCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.white, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFFDCEBFF),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InteractiveBrandBackdrop extends StatefulWidget {
  const _InteractiveBrandBackdrop({
    required this.compact,
    required this.enableAmbientAnimation,
    required this.child,
  });

  final bool compact;
  final bool enableAmbientAnimation;
  final Widget child;

  @override
  State<_InteractiveBrandBackdrop> createState() =>
      _InteractiveBrandBackdropState();
}

class _InteractiveBrandBackdropState extends State<_InteractiveBrandBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _floatController;
  final ValueNotifier<Offset?> _pointerNotifier = ValueNotifier<Offset?>(null);

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
    if (widget.enableAmbientAnimation) {
      _floatController.repeat();
    }
  }

  @override
  void dispose() {
    _floatController.dispose();
    _pointerNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: (event) => _pointerNotifier.value = event.localPosition,
      onPointerMove: (event) => _pointerNotifier.value = event.localPosition,
      child: MouseRegion(
        onHover: (event) => _pointerNotifier.value = event.localPosition,
        onExit: (_) => _pointerNotifier.value = null,
        child: ClipRect(
          child: Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF2B75E8),
                  Color(0xFF1E54B7),
                  Color(0xFF153A8A),
                ],
                stops: [0.0, 0.55, 1.0],
              ),
            ),
            child: Stack(
              children: [
                // 60fps cursor-glowing grid (only repaints this CustomPaint on hover)
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _LoginGridPainter(pointer: _pointerNotifier),
                    ),
                  ),
                ),
                // Floating geometric glass shapes with organic phase-shifted drift
                Positioned.fill(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([
                        _floatController,
                        _pointerNotifier,
                      ]),
                      builder: (context, _) {
                        final t = _floatController.value * 2 * math.pi;
                        final ptr = _pointerNotifier.value;
                        final px = ptr == null
                            ? 0.0
                            : ((ptr.dx - 300) / 300).clamp(-1.0, 1.0);
                        final py = ptr == null
                            ? 0.0
                            : ((ptr.dy - 400) / 400).clamp(-1.0, 1.0);

                        return Stack(
                          children: [
                            // Top-right floating orb
                            Positioned(
                              top: -75 + math.sin(t) * 26 + py * -16,
                              right: -65 + math.cos(t) * 20 + px * -16,
                              child: Container(
                                width: 280,
                                height: 280,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      AppColors.white.withValues(alpha: 0.08),
                                  border: Border.all(
                                    color:
                                        AppColors.white.withValues(alpha: 0.18),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                            // Mid-right floating tilted glass card
                            Positioned(
                              right: -24 + math.sin(t + 1.8) * 24 + px * 18,
                              bottom: (widget.compact ? 20 : 185) +
                                  math.cos(t + 1.1) * 28 +
                                  py * 18,
                              child: Transform.rotate(
                                angle: -0.22 + math.sin(t + 0.6) * 0.09,
                                child: Container(
                                  width: 220,
                                  height: 170,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(28),
                                    color: AppColors.white
                                        .withValues(alpha: 0.075),
                                    border: Border.all(
                                      color: AppColors.white
                                          .withValues(alpha: 0.18),
                                      width: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Bottom-left floating orb
                            Positioned(
                              left: -55 + math.cos(t + 2.4) * 22 + px * -14,
                              bottom: -60 + math.sin(t + 2.4) * 26 + py * -14,
                              child: Container(
                                width: 210,
                                height: 210,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      AppColors.white.withValues(alpha: 0.075),
                                  border: Border.all(
                                    color:
                                        AppColors.white.withValues(alpha: 0.16),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                            ),
                            // Upper-left floating glass diamond accent
                            Positioned(
                              left: 36 + math.sin(t + 3.6) * 18 + px * 12,
                              top: 145 + math.cos(t + 3.1) * 22 + py * 12,
                              child: Transform.rotate(
                                angle: 0.45 + math.cos(t) * 0.12,
                                child: Container(
                                  width: 78,
                                  height: 78,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    color: AppColors.white
                                        .withValues(alpha: 0.065),
                                    border: Border.all(
                                      color: AppColors.white
                                          .withValues(alpha: 0.16),
                                      width: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                widget.child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginGridPainter extends CustomPainter {
  _LoginGridPainter({required this.pointer}) : super(repaint: pointer);

  final ValueNotifier<Offset?> pointer;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 44.0;

    // 1. Base subtle grid
    final basePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), basePaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), basePaint);
    }

    // 2. Cursor-tracking luminous spotlight + glowing grid lines + intersection nodes
    final pos = pointer.value;
    if (pos == null) return;

    const glowRadius = 210.0;
    final rect = Rect.fromCircle(center: pos, radius: glowRadius);

    // Subtle ambient radial light bloom (keeps white text crisp & readable)
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF7DD3FC).withValues(alpha: 0.11),
          const Color(0xFF38BDF8).withValues(alpha: 0.035),
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawCircle(pos, glowRadius, haloPaint);

    // Refined glowing grid lines masked to cursor spotlight
    final glowLinePaint = Paint()
      ..strokeWidth = 1.2
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFE0F2FE).withValues(alpha: 0.36),
          const Color(0xFF7DD3FC).withValues(alpha: 0.14),
          Colors.transparent,
        ],
        stops: const [0.0, 0.50, 1.0],
      ).createShader(rect);

    final minX = math.max(0.0, ((pos.dx - glowRadius) / step).floor() * step);
    final maxX =
        math.min(size.width, ((pos.dx + glowRadius) / step).ceil() * step);
    final minY = math.max(0.0, ((pos.dy - glowRadius) / step).floor() * step);
    final maxY =
        math.min(size.height, ((pos.dy + glowRadius) / step).ceil() * step);

    for (double x = minX; x <= maxX; x += step) {
      canvas.drawLine(Offset(x, minY), Offset(x, maxY), glowLinePaint);
    }
    for (double y = minY; y <= maxY; y += step) {
      canvas.drawLine(Offset(minX, y), Offset(maxX, y), glowLinePaint);
    }

    // Subtle glowing intersection dots near cursor
    final dotPaint = Paint();
    for (double x = minX; x <= maxX; x += step) {
      for (double y = minY; y <= maxY; y += step) {
        final dist = (Offset(x, y) - pos).distance;
        if (dist <= glowRadius * 0.85) {
          final intensity = 1.0 - (dist / (glowRadius * 0.85));
          dotPaint.color = const Color(0xFFFFFFFF).withValues(
            alpha: (intensity * intensity * 0.44).clamp(0.0, 0.44),
          );
          canvas.drawCircle(Offset(x, y), 1.4 + intensity * 0.9, dotPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LoginGridPainter oldDelegate) =>
      oldDelegate.pointer != pointer;
}
