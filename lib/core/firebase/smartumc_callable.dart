import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Optional HTTPS/HTTP base URL for SmartUMC's standalone Spark-mode Callable
/// API server (e.g. `http://127.0.0.1:8787` during `npm run dev` or a free
/// Render/cloud HTTPS URL). When empty, falls back to Firebase Cloud Functions.
const String smartUmcApiBaseUrl = String.fromEnvironment(
  'SMARTUMC_API_BASE_URL',
  defaultValue: '',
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
