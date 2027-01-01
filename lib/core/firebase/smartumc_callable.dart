import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

const bool _useFirebaseEmulators = bool.fromEnvironment(
  'SMARTUMC_USE_FIREBASE_EMULATORS',
  defaultValue: false,
);

/// HTTPS/HTTP base URL for SmartUMC's standalone Spark-mode Callable API server
/// on Render (`https://smartumc-api.onrender.com`). Defaults to the production
/// Render API unless Firebase Emulators are explicitly enabled or overridden.
const String smartUmcApiBaseUrl = String.fromEnvironment(
  'SMARTUMC_API_BASE_URL',
  defaultValue: _useFirebaseEmulators ? '' : 'https://smartumc-api.onrender.com',
);

HttpsCallable smartUmcCallable(
  FirebaseFunctions functions,
  String name, {
  String? baseUrlOverride,
}) {
  final rawBase = (baseUrlOverride ?? smartUmcApiBaseUrl).trim();
  if (rawBase.isNotEmpty) {
    if (!kDebugMode && !rawBase.toLowerCase().startsWith('https://')) {
      throw StateError(
        'SMARTUMC_API_BASE_URL must use HTTPS in release builds.',
      );
    }
    final normalized = rawBase.endsWith('/')
        ? rawBase.substring(0, rawBase.length - 1)
        : rawBase;
    return functions.httpsCallableFromUrl(
      '$normalized/$name',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
    );
  }
  return functions.httpsCallable(
    name,
    options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
  );
}
