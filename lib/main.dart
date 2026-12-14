import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'core/authentication/auth_service.dart';
import 'core/authentication/firebase_auth_repository.dart';
import 'core/academics/firebase_academic_repository.dart';
import 'core/academics/academic_repository.dart';
import 'core/design_system/app_theme.dart';
import 'features/authentication/authentication_gate.dart';
import 'features/student/settings/student_settings_controller.dart';
import 'firebase_options.dart';

const _useFirebaseEmulators = bool.fromEnvironment(
  'SMARTUMC_USE_FIREBASE_EMULATORS',
  defaultValue: false,
);
const _firebaseEmulatorHostOverride = String.fromEnvironment(
  'SMARTUMC_FIREBASE_EMULATOR_HOST',
  defaultValue: '',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  if (_useFirebaseEmulators) {
    if (!kDebugMode) {
      throw StateError(
        'Firebase Emulators may only be enabled in a debug build.',
      );
    }
    final host = _firebaseEmulatorHostOverride.isNotEmpty
        ? _firebaseEmulatorHostOverride
        : (kIsWeb || defaultTargetPlatform != TargetPlatform.android
              ? '127.0.0.1'
              : '10.0.2.2');
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirebaseFunctions.instance.useFunctionsEmulator(host, 5001);
  }

  if (kIsWeb) {
    try {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (_) {
      // Keep startup resilient if the browser blocks persistence.
    }
  }

  final authService = AuthService(
    repository: FirebaseAuthRepository(
      auth: FirebaseAuth.instance,
      firestore: FirebaseFirestore.instance,
    ),
  );
  final academicRepository = FirebaseAcademicRepository(
    auth: FirebaseAuth.instance,
    firestore: FirebaseFirestore.instance,
  );
  runApp(
    SmartUMCApp(
      authService: authService,
      academicRepository: academicRepository,
      authStatusTransitionDuration: const Duration(milliseconds: 900),
    ),
  );
}

class SmartUMCApp extends StatefulWidget {
  const SmartUMCApp({
    required this.authService,
    required this.academicRepository,
    this.settingsController,
    this.authStatusTransitionDuration = Duration.zero,
    super.key,
  });

  final AuthService authService;
  final AcademicRepository academicRepository;
  final StudentSettingsController? settingsController;
  final Duration authStatusTransitionDuration;

  @override
  State<SmartUMCApp> createState() => _SmartUMCAppState();
}

class _SmartUMCAppState extends State<SmartUMCApp> {
  StudentSettingsController? _ownedSettingsController;

  StudentSettingsController get _settingsController =>
      widget.settingsController ??
      (_ownedSettingsController ??= StudentSettingsController());

  @override
  void initState() {
    super.initState();
    if (widget.settingsController == null) {
      unawaited(_settingsController.loadPreferences());
    }
  }

  @override
  void dispose() {
    _ownedSettingsController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _settingsController,
      builder: (context, _) {
        return MaterialApp(
          title: 'SmartUMC',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: _settingsController.themeMode,
          home: AuthenticationGate(
            authService: widget.authService,
            academicRepository: widget.academicRepository,
            settingsController: _settingsController,
            statusTransitionDuration: widget.authStatusTransitionDuration,
          ),
        );
      },
    );
  }
}
