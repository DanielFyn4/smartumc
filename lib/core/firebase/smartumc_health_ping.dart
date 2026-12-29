import 'dart:async';

import 'smartumc_callable.dart';
import 'smartumc_health_ping_io.dart'
    if (dart.library.js_interop) 'smartumc_health_ping_web.dart'
    as impl;

/// Sends a lightweight `GET /health` ping to the configured SmartUMC API server
/// to keep free-tier cloud containers warm and prevent idle cold-start drops.
///
/// Returns `true` immediately when no external API base URL is configured
/// (such as local unit tests or Firebase emulator runs).
Future<bool> pingSmartUmcHealth({String? baseUrlOverride}) {
  final rawBase = (baseUrlOverride ?? smartUmcApiBaseUrl).trim();
  if (rawBase.isEmpty) return Future<bool>.value(true);
  final normalized = rawBase.endsWith('/')
      ? rawBase.substring(0, rawBase.length - 1)
      : rawBase;
  return impl.pingHealthUrl('$normalized/health');
}

/// Checks whether a caught callable error looks like a transient cold-start
/// or network disconnect that should be retried automatically.
bool isTransientBackendError(Object error) {
  final msg = error.toString().toLowerCase();
  return msg.contains('internal') ||
      msg.contains('unavailable') ||
      msg.contains('deadline-exceeded') ||
      msg.contains('timeout') ||
      msg.contains('failed to fetch') ||
      msg.contains('xmlhttprequest') ||
      msg.contains('socketexception') ||
      msg.contains('connection closed');
}

/// Periodic heartbeat that keeps the hosted SmartUMC API warm while a web
/// dashboard is open (every 4 minutes — well under Render's 15-minute idle
/// sleep window). Safe no-op when `SMARTUMC_API_BASE_URL` is empty.
class SmartUmcKeepAlive {
  SmartUmcKeepAlive({this.interval = const Duration(minutes: 4)});

  final Duration interval;
  Timer? _timer;

  void start() {
    if (smartUmcApiBaseUrl.trim().isEmpty) return;
    _timer?.cancel();
    unawaited(pingSmartUmcHealth());
    _timer = Timer.periodic(interval, (_) {
      unawaited(pingSmartUmcHealth());
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
