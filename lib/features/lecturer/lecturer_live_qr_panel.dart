import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../core/design_system/app_colors.dart';
import 'lecturer_attendance_models.dart';
import 'lecturer_attendance_repository.dart';
import 'lecturer_widgets.dart';

/// Live scannable QR display for an active Lecturer attendance session.
///
/// Calls `getAttendanceQr(sessionId)` to obtain an HMAC-signed token:
/// - In **dynamic** mode, displays a real ticking 60-second countdown synced
///   to `validUntilMs` and automatically fetches a fresh token at each window
///   boundary so screenshots/expired codes cannot be replayed.
/// - In **static** mode, renders the active QR code until the session closes.
class LecturerLiveQrPanel extends StatefulWidget {
  const LecturerLiveQrPanel({
    required this.session,
    required this.attendanceRepository,
    this.size = 360,
    this.compact = false,
    super.key,
  });

  final LecturerSessionSummary session;
  final LecturerAttendanceRepository attendanceRepository;
  final double size;
  final bool compact;

  @override
  State<LecturerLiveQrPanel> createState() => _LecturerLiveQrPanelState();
}

class _LecturerLiveQrPanelState extends State<LecturerLiveQrPanel> {
  LecturerQrTokenResult? _qr;
  bool _loading = false;
  String? _error;
  Timer? _tickTimer;
  int _secondsRemaining = 60;
  bool _rotationInFlight = false;

  @override
  void initState() {
    super.initState();
    _syncForSession();
  }

  @override
  void didUpdateWidget(covariant LecturerLiveQrPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.sessionId != widget.session.sessionId ||
        oldWidget.session.status != widget.session.status ||
        oldWidget.session.qrMode != widget.session.qrMode) {
      _syncForSession();
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  void _syncForSession() {
    _tickTimer?.cancel();
    if (widget.session.status != 'open') {
      setState(() {
        _qr = null;
        _loading = false;
        _error = null;
        _secondsRemaining = 0;
      });
      return;
    }
    unawaited(_fetchToken());
  }

  Future<void> _fetchToken({bool silent = false}) async {
    if (_rotationInFlight || widget.session.status != 'open') return;
    _rotationInFlight = true;
    final requestedSessionId = widget.session.sessionId;
    if (!silent && mounted) {
      setState(() {
        _loading = _qr == null;
        _error = null;
      });
    }
    try {
      final result = await widget.attendanceRepository.getAttendanceQr(
        requestedSessionId,
      );
      if (!mounted || widget.session.sessionId != requestedSessionId) return;
      if (widget.session.status != 'open') return;

      final remaining = _computeSecondsRemaining(result.validUntilMs);
      setState(() {
        _qr = result;
        _loading = false;
        _error = null;
        _secondsRemaining = remaining;
      });
      _startTickerIfDynamic(result);
    } catch (e) {
      if (!mounted || widget.session.sessionId != requestedSessionId) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load live QR code. Check connection and retry.';
      });
    } finally {
      _rotationInFlight = false;
    }
  }

  int _computeSecondsRemaining(int? validUntilMs) {
    if (validUntilMs == null) return 60;
    final diffMs = validUntilMs - DateTime.now().millisecondsSinceEpoch;
    if (diffMs <= 0) return 0;
    return (diffMs / 1000).ceil().clamp(0, 60);
  }

  void _startTickerIfDynamic(LecturerQrTokenResult qr) {
    _tickTimer?.cancel();
    if (qr.mode != 'dynamic' || widget.session.status != 'open') return;

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || widget.session.status != 'open') {
        _tickTimer?.cancel();
        return;
      }
      final nextRemaining = _computeSecondsRemaining(_qr?.validUntilMs);
      if (nextRemaining <= 0) {
        if (_secondsRemaining != 0) {
          setState(() => _secondsRemaining = 0);
        }
        unawaited(_fetchToken(silent: true));
      } else if (nextRemaining != _secondsRemaining) {
        setState(() => _secondsRemaining = nextRemaining);
      }
    });
  }

  String _formatCountdown(int seconds) {
    final clamped = seconds.clamp(0, 60);
    final mins = (clamped ~/ 60).toString().padLeft(2, '0');
    final secs = (clamped % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final isDynamic = (_qr?.mode ?? widget.session.qrMode) == 'dynamic';
    final isUrgent = isDynamic && _secondsRemaining <= 10;
    final progress = isDynamic ? (_secondsRemaining / 60.0).clamp(0.0, 1.0) : 1.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.compact) ...[
          Text(
            isDynamic ? 'Next QR refresh in' : 'Session QR Mode',
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            key: const ValueKey('lecturer-live-qr-countdown'),
            isDynamic ? _formatCountdown(_secondsRemaining) : 'STATIC',
            style: TextStyle(
              color: isUrgent
                  ? const Color(0xFFD97706)
                  : kLecturerPrimaryBlue,
              fontSize: 38,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              fontFamily: 'PlusJakartaSans',
            ),
          ),
          const SizedBox(height: 6),
          if (isDynamic)
            SizedBox(
              width: 240,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: const Color(0xFFE2E8F0),
                  color: isUrgent
                      ? const Color(0xFFD97706)
                      : kLecturerPrimaryBlue,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            isDynamic
                ? 'Live dynamic QR · Automatically rotates every 60 seconds'
                : 'Static QR · Remains valid until you close this session',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.slate, fontSize: 12),
          ),
          const SizedBox(height: 22),
        ],
        Container(
          key: ValueKey(
            widget.compact
                ? 'qr-inline-live-frame'
                : 'qr-details-large-frame',
          ),
          width: widget.size,
          height: widget.size,
          padding: EdgeInsets.all(widget.compact ? 14 : 22),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(widget.compact ? 16 : 22),
            border: Border.all(
              color: isUrgent
                  ? const Color(0xFFFCD34D)
                  : const Color(0xFFCBD5E1),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.ink.withValues(alpha: 0.06),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: _buildQrContent(),
        ),
        if (!widget.compact) ...[
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('lecturer-qr-refresh-btn'),
                onPressed: _loading ? null : () => _fetchToken(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  side: const BorderSide(color: Color(0xFFCBD5E1)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(LucideIcons.refreshCw, size: 15),
                label: const Text(
                  'Sync QR Now',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildQrContent() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 2.5),
            SizedBox(height: 12),
            Text(
              'Generating signed QR...',
              style: TextStyle(color: AppColors.slate, fontSize: 12.5),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.triangleAlert,
                size: 28,
                color: kLecturerRed,
              ),
              const SizedBox(height: 10),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.slate, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => _fetchToken(),
                icon: const Icon(LucideIcons.refreshCw, size: 15),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final token = _qr?.token ?? '';
    if (token.isEmpty) {
      return const Center(
        child: Text(
          'Waiting for open session...',
          style: TextStyle(color: AppColors.slate, fontSize: 12.5),
        ),
      );
    }

    return Center(
      child: QrImageView(
        key: ValueKey('qr-image-$token'),
        data: token,
        version: QrVersions.auto,
        size: widget.size - (widget.compact ? 28 : 44),
        backgroundColor: Colors.white,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Color(0xFF0F172A),
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Color(0xFF0F172A),
        ),
      ),
    );
  }
}
