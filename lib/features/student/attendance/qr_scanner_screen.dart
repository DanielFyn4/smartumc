import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/design_system/app_colors.dart';
import 'attendance_location_service.dart';
import 'attendance_repository.dart';
import 'firebase_attendance_repository.dart';
import 'qr_attendance_models.dart';

typedef QrCameraViewBuilder =
    Widget Function(
      BuildContext context,
      ValueChanged<String> onQrDetected,
    );

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    this.attendanceRepository,
    this.locationService,
    this.cameraBuilder,
    super.key,
  });

  final AttendanceRepository? attendanceRepository;
  final AttendanceLocationService? locationService;
  final QrCameraViewBuilder? cameraBuilder;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with WidgetsBindingObserver {
  late final AttendanceRepository _repository =
      widget.attendanceRepository ?? FirebaseAttendanceRepository();
  late final AttendanceLocationService _locationService =
      widget.locationService ?? const GeolocatorAttendanceLocationService();

  LocationAccessState _locationState = LocationAccessState.unknown;
  bool _scanLocked = false;
  bool _isSubmitting = false;
  double _zoomScale = 0.0;
  double _pinchBaseZoom = 0.0;
  bool _torchEnabled = false;
  Future<void> Function()? _toggleTorchHandler;

  void _setZoomScale(double next) {
    final clamped = next.clamp(0.0, 1.0);
    if ((clamped - _zoomScale).abs() < 0.005) return;
    setState(() => _zoomScale = clamped);
  }

  Future<void> _handleToggleTorch() async {
    final handler = _toggleTorchHandler;
    if (handler == null) return;
    await handler();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshLocationAccess());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshLocationAccess());
    }
  }

  Future<void> _refreshLocationAccess() async {
    final status = await _locationService.checkAccessState();
    if (!mounted) return;
    setState(() => _locationState = status);
  }

  Future<void> _handleRequestLocation() async {
    final status = await _locationService.requestAccess();
    if (!mounted) return;
    setState(() => _locationState = status);
  }

  Future<void> _handleQrDetected(String rawValue) async {
    if (_scanLocked) return;
    setState(() {
      _scanLocked = true;
      _isSubmitting = true;
    });

    try {
      ParsedQrToken.parse(rawValue);
      final locationEvidence = await _locationService.collectPhysicalEvidence();
      if (mounted) {
        final refreshed = await _locationService.checkAccessState();
        if (mounted) {
          setState(() => _locationState = refreshed);
        }
      }

      final result = await _repository.submitQrAttendance(
        rawQrToken: rawValue,
        locationEvidence: locationEvidence,
      );
      final scannedAt = DateTime.now();

      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final isYellow =
          result.locationEvidenceStatus != 'captured' &&
          result.locationEvidenceStatus != 'not_required';
      await _showOutcomeDialog(
        success: true,
        isWarning: isYellow,
        title: 'Attendance Recorded',
        message: _successSummary(result),
        scannedAt: scannedAt,
        detail: 'Session: ${result.sessionId}',
      );
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showOutcomeDialog(
        success: false,
        title: 'Invalid QR Code',
        message: error.message,
      );
    } on AttendanceSubmissionException catch (error) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showOutcomeDialog(
        success: false,
        title: error.code == 'already-exists'
            ? 'Already Submitted'
            : 'Submission Failed',
        message: error.message,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showOutcomeDialog(
        success: false,
        title: 'Submission Failed',
        message: 'Unable to submit attendance right now. Please try again.',
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _scanLocked = false;
        });
      }
    }
  }

  String _successSummary(AttendanceSubmissionResult result) {
    return switch (result.locationEvidenceStatus) {
      'captured' => 'Attendance recorded with location verified.',
      'not_required' =>
        'Attendance recorded for this online session.',
      'permission_denied' =>
        'Attendance recorded without location because permission was denied.',
      'unavailable' || 'unreliable' =>
        'Attendance recorded without GPS coordinates.',
      'not_opened' =>
        'Attendance recorded with location services turned off.',
      _ => 'Attendance recorded.',
    };
  }

  String _formatScannedAt(DateTime timestamp) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = timestamp.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    final month = months[local.month - 1];
    return '$hour:$min $period · ${local.day} $month ${local.year}';
  }

  Future<void> _showOutcomeDialog({
    required bool success,
    required String title,
    required String message,
    bool isWarning = false,
    DateTime? scannedAt,
    String? detail,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final isDark = AppColors.isDark(dialogContext);
        final iconData = !success
            ? LucideIcons.circleAlert
            : isWarning
            ? LucideIcons.triangleAlert
            : LucideIcons.circleCheck;
        final iconColor = !success
            ? (isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626))
            : isWarning
            ? (isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706))
            : (isDark ? const Color(0xFF34D399) : const Color(0xFF15803D));
        final metaBg = isDark
            ? const Color(0xFF1E293B)
            : const Color(0xFFF8FAFC);
        final metaBorder = AppColors.borderOf(dialogContext);

        return Dialog(
          key: const ValueKey('qr-outcome-dialog'),
          backgroundColor: AppColors.surfaceOf(dialogContext),
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 24,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: isDark
                ? BorderSide(color: AppColors.borderOf(dialogContext))
                : BorderSide.none,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Icon(iconData, color: iconColor, size: 44),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: AppColors.inkOf(dialogContext),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.bodyOf(dialogContext),
                      height: 1.45,
                    ),
                  ),
                  if (scannedAt != null || detail != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: metaBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: metaBorder),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (scannedAt != null)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.clock,
                                  size: 15,
                                  color: AppColors.mutedOf(dialogContext),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Scanned at ${_formatScannedAt(scannedAt)}',
                                    key: const ValueKey(
                                      'qr-outcome-scanned-time',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.inkOf(dialogContext),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (scannedAt != null && detail != null)
                            const SizedBox(height: 6),
                          if (detail != null)
                            Text(
                              detail,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppColors.mutedOf(dialogContext),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  FilledButton(
                    key: const ValueKey('qr-outcome-action'),
                    onPressed: () => Navigator.pop(dialogContext),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.brandCyan,
                      foregroundColor: AppColors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(success ? 'Done' : 'Scan Again'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey('student-screen-qr-scanner'),
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed camera viewfinder with pinch-to-zoom support.
          GestureDetector(
            key: const ValueKey('qr-camera-gesture-surface'),
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) => _pinchBaseZoom = _zoomScale,
            onScaleUpdate: (details) {
              if (details.pointerCount < 2 && details.scale == 1.0) return;
              final delta = (details.scale - 1.0) * 0.55;
              _setZoomScale(_pinchBaseZoom + delta);
            },
            child: widget.cameraBuilder != null
                ? widget.cameraBuilder!(context, _handleQrDetected)
                : _LiveCameraScanner(
                    zoomScale: _zoomScale,
                    onQrDetected: _handleQrDetected,
                    onTorchChanged: (enabled) {
                      if (mounted && _torchEnabled != enabled) {
                        setState(() => _torchEnabled = enabled);
                      }
                    },
                    onRegisterTorchToggle: (handler) {
                      _toggleTorchHandler = handler;
                    },
                  ),
          ),

          // Viewfinder cutout scrim and corner brackets.
          const IgnorePointer(child: _ScannerFrameOverlay()),

          // Top & bottom subtle gradient scrims so overlaid controls stay legible.
          IgnorePointer(
            child: Column(
              children: [
                Container(
                  height: 112,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.62),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  height: 210,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Top HUD bar: title + torch toggle.
          SafeArea(
            bottom: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Text(
                          'QR Scanner',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.white,
                            shadows: [
                              Shadow(
                                color: Color(0x66000000),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                        if (widget.cameraBuilder == null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: const CircleBorder(),
                              child: IconButton(
                                key: const ValueKey('qr-torch-toggle'),
                                tooltip: _torchEnabled
                                    ? 'Turn off flash'
                                    : 'Turn on flash',
                                onPressed: _handleToggleTorch,
                                icon: Icon(
                                  _torchEnabled
                                      ? LucideIcons.zap
                                      : LucideIcons.zapOff,
                                  color: _torchEnabled
                                      ? const Color(0xFFFBBF24)
                                      : AppColors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Bottom HUD: zoom presets + slider, guidance text, location badge.
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _QrZoomControls(
                        zoomScale: _zoomScale,
                        onZoomChanged: _setZoomScale,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Align QR code within frame',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.white,
                          shadows: [
                            Shadow(
                              color: Color(0x80000000),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: _LocationPermissionBadge(
                          state: _locationState,
                          onTap: _handleRequestLocation,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          if (_isSubmitting)
            ColoredBox(
              color: Colors.black.withValues(alpha: 0.55),
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(
                      color: AppColors.white,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Verifying attendance...',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QrZoomControls extends StatelessWidget {
  const _QrZoomControls({
    required this.zoomScale,
    required this.onZoomChanged,
  });

  final double zoomScale;
  final ValueChanged<double> onZoomChanged;

  static const _presets = [
    (label: '1x', value: 0.0),
    (label: '2x', value: 0.33),
    (label: '3x', value: 0.66),
    (label: '4x', value: 1.0),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('qr-zoom-controls'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // Quick zoom preset pills (1x, 2x, 3x, 4x)
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.52),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: _presets.map((preset) {
              final isSelected = (zoomScale - preset.value).abs() < 0.12;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Material(
                  color: isSelected ? AppColors.brandCyan : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    key: ValueKey('qr-zoom-preset-${preset.label}'),
                    onTap: () => onZoomChanged(preset.value),
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        preset.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? AppColors.white
                              : Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        // Fine-tune zoom slider with - / + buttons
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.52),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            children: [
              IconButton(
                key: const ValueKey('qr-zoom-out-btn'),
                tooltip: 'Zoom out',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: zoomScale > 0.0
                    ? () => onZoomChanged((zoomScale - 0.15).clamp(0.0, 1.0))
                    : null,
                icon: Icon(
                  LucideIcons.zoomOut,
                  size: 16,
                  color: zoomScale > 0.0
                      ? AppColors.white
                      : Colors.white.withValues(alpha: 0.35),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: AppColors.brandCyan,
                    inactiveTrackColor: Colors.white.withValues(alpha: 0.28),
                    thumbColor: AppColors.white,
                    overlayColor: AppColors.brandCyan.withValues(alpha: 0.25),
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 7,
                    ),
                  ),
                  child: Slider(
                    key: const ValueKey('qr-zoom-slider'),
                    value: zoomScale,
                    min: 0.0,
                    max: 1.0,
                    onChanged: onZoomChanged,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('qr-zoom-in-btn'),
                tooltip: 'Zoom in',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: zoomScale < 1.0
                    ? () => onZoomChanged((zoomScale + 0.15).clamp(0.0, 1.0))
                    : null,
                icon: Icon(
                  LucideIcons.zoomIn,
                  size: 16,
                  color: zoomScale < 1.0
                      ? AppColors.white
                      : Colors.white.withValues(alpha: 0.35),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveCameraScanner extends StatefulWidget {
  const _LiveCameraScanner({
    required this.zoomScale,
    required this.onQrDetected,
    required this.onTorchChanged,
    required this.onRegisterTorchToggle,
  });

  final double zoomScale;
  final ValueChanged<String> onQrDetected;
  final ValueChanged<bool> onTorchChanged;
  final ValueChanged<Future<void> Function()?> onRegisterTorchToggle;

  @override
  State<_LiveCameraScanner> createState() => _LiveCameraScannerState();
}

class _LiveCameraScannerState extends State<_LiveCameraScanner> {
  late final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.normal,
    autoZoom: true,
  );
  bool _torchEnabled = false;

  @override
  void initState() {
    super.initState();
    widget.onRegisterTorchToggle(_toggleTorch);
  }

  @override
  void didUpdateWidget(covariant _LiveCameraScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.zoomScale - widget.zoomScale).abs() >= 0.005) {
      unawaited(_applyZoom(widget.zoomScale));
    }
  }

  @override
  void dispose() {
    widget.onRegisterTorchToggle(null);
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _applyZoom(double scale) async {
    try {
      await _controller.setZoomScale(scale.clamp(0.0, 1.0));
    } catch (_) {
      // Ignore on devices/browsers without camera zoom support.
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
      if (mounted) {
        setState(() => _torchEnabled = !_torchEnabled);
        widget.onTorchChanged(_torchEnabled);
      }
    } catch (_) {
      // Ignore on devices/browsers without torch support.
    }
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      controller: _controller,
      fit: BoxFit.cover,
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final raw = barcode.rawValue;
          if (raw != null && raw.trim().isNotEmpty) {
            widget.onQrDetected(raw);
            break;
          }
        }
      },
      placeholderBuilder: (context) => const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(
                color: AppColors.brandCyan,
              ),
              SizedBox(height: 12),
              Text(
                'Starting camera...',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
      errorBuilder: (context, error) => _CameraErrorFallback(
        error: error,
        onRetry: () => unawaited(_controller.start()),
      ),
    );
  }
}

class _CameraErrorFallback extends StatelessWidget {
  const _CameraErrorFallback({required this.error, required this.onRetry});

  final MobileScannerException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final permissionDenied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    return ColoredBox(
      color: AppColors.surfaceOf(context),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.videoOff,
                size: 40,
                color: AppColors.accentOf(context),
              ),
              const SizedBox(height: 12),
              Text(
                permissionDenied
                    ? 'Camera permission is required'
                    : 'Camera unavailable',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkOf(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                permissionDenied
                    ? 'Allow camera access to scan your lecturer\'s attendance QR code.'
                    : 'Check that a camera is available and try again.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.mutedOf(context),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brandCyan,
                  minimumSize: const Size(140, 40),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Retry Camera'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScannerFrameOverlay extends StatelessWidget {
  const _ScannerFrameOverlay();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final maxSide = constraints.biggest.shortestSide;
        final boxSize = (maxSide * 0.68).clamp(160.0, 272.0);
        // Position slightly above center so the scan frame never collides with
        // the bottom zoom controls and location badge.
        final minY = boxSize / 2 + 56;
        final maxY = height - boxSize / 2 - 140;
        final centerY = maxY >= minY
            ? (height * 0.43).clamp(minY, maxY)
            : height / 2;
        final rect = Rect.fromCenter(
          center: Offset(width / 2, centerY),
          width: boxSize,
          height: boxSize,
        );
        return CustomPaint(
          size: Size(width, height),
          painter: _ScannerCutoutPainter(scanRect: rect),
        );
      },
    );
  }
}

class _ScannerCutoutPainter extends CustomPainter {
  const _ScannerCutoutPainter({required this.scanRect});

  final Rect scanRect;

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()..addRect(Offset.zero & size);
    final cutoutRRect = RRect.fromRectAndRadius(
      scanRect,
      const Radius.circular(20),
    );
    final cutoutPath = Path()..addRRect(cutoutRRect);
    final maskPath = Path.combine(
      PathOperation.difference,
      fullPath,
      cutoutPath,
    );

    canvas.drawPath(
      maskPath,
      Paint()..color = Colors.black.withValues(alpha: 0.36),
    );

    // Subtle hairline border around cutout
    canvas.drawRRect(
      cutoutRRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Crisp cyan corner brackets
    const cornerLen = 30.0;
    const radius = 16.0;
    final bracketPaint = Paint()
      ..color = AppColors.brandCyan
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.left, scanRect.top + cornerLen)
        ..lineTo(scanRect.left, scanRect.top + radius)
        ..quadraticBezierTo(
          scanRect.left,
          scanRect.top,
          scanRect.left + radius,
          scanRect.top,
        )
        ..lineTo(scanRect.left + cornerLen, scanRect.top),
      bracketPaint,
    );

    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.right - cornerLen, scanRect.top)
        ..lineTo(scanRect.right - radius, scanRect.top)
        ..quadraticBezierTo(
          scanRect.right,
          scanRect.top,
          scanRect.right,
          scanRect.top + radius,
        )
        ..lineTo(scanRect.right, scanRect.top + cornerLen),
      bracketPaint,
    );

    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.left, scanRect.bottom - cornerLen)
        ..lineTo(scanRect.left, scanRect.bottom - radius)
        ..quadraticBezierTo(
          scanRect.left,
          scanRect.bottom,
          scanRect.left + radius,
          scanRect.bottom,
        )
        ..lineTo(scanRect.left + cornerLen, scanRect.bottom),
      bracketPaint,
    );

    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(scanRect.right - cornerLen, scanRect.bottom)
        ..lineTo(scanRect.right - radius, scanRect.bottom)
        ..quadraticBezierTo(
          scanRect.right,
          scanRect.bottom,
          scanRect.right,
          scanRect.bottom - radius,
        )
        ..lineTo(scanRect.right, scanRect.bottom - cornerLen),
      bracketPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScannerCutoutPainter oldDelegate) =>
      oldDelegate.scanRect != scanRect;
}

class _LocationPermissionBadge extends StatelessWidget {
  const _LocationPermissionBadge({required this.state, required this.onTap});

  final LocationAccessState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppColors.isDark(context);
    final (label, background, foreground) = switch (state) {
      LocationAccessState.ready => (
        'Location access ready',
        isDark ? const Color(0xFF123328) : const Color(0xFFECFDF5),
        isDark ? const Color(0xFF34D399) : const Color(0xFF15803D),
      ),
      LocationAccessState.deniedForever => (
        'Location denied · scan still allowed',
        isDark ? const Color(0xFF362813) : const Color(0xFFFFFBEB),
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      ),
      LocationAccessState.serviceDisabled => (
        'Location off · tap to check',
        isDark ? const Color(0xFF362813) : const Color(0xFFFFFBEB),
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      ),
      LocationAccessState.unknown || LocationAccessState.denied => (
        'Location permission required',
        isDark ? const Color(0xFF172B44) : const Color(0xFFEFF6FF),
        AppColors.accentOf(context),
      ),
    };

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const ValueKey('qr-location-indicator'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/design/qr/map_pin.svg',
                width: 14,
                height: 14,
                colorFilter: ColorFilter.mode(foreground, BlendMode.srcIn),
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
