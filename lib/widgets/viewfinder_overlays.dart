import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import '../core/models/camera_settings.dart';

/// Non-interactive viewfinder HUD drawing composition grids, dual-axis Horizon
/// Level (snapping emerald within ±1°), aspect-ratio letterbox matte, animated
/// tap-to-focus reticle, countdown timer, burst counter, and Video REC tally +
/// live audio level meter bar.
class ViewfinderOverlays extends StatefulWidget {
  const ViewfinderOverlays({
    super.key,
    this.gridType = GridOverlayType.none,
    this.showHorizonLevel = true,
    this.rollDegrees = 0.0,
    this.pitchDegrees = 0.0,
    this.aspectRatio = CaptureAspectRatio.ratio4x3,
    this.focusReticleNormalized,
    this.focusTriggerId = 0,
    this.focusLocked = false,
    this.countdownRemaining = 0,
    this.burstCount = 0,
    this.isRecording = false,
    this.recordingDurationMs = 0,
    this.audioPeakLevel = 0.0,
    this.recordAudio = true,
    this.accentColor = const Color(0xFFFF5A1F),
    this.showLetterboxMatte = true,
  });

  final GridOverlayType gridType;
  final bool showHorizonLevel;
  final double rollDegrees;
  final double pitchDegrees;
  final CaptureAspectRatio aspectRatio;
  final Offset? focusReticleNormalized;
  final int focusTriggerId;
  final bool focusLocked;
  final int countdownRemaining;
  final int burstCount;
  final bool isRecording;
  final int recordingDurationMs;
  final double audioPeakLevel;
  final bool recordAudio;
  final Color accentColor;
  final bool showLetterboxMatte;

  @override
  State<ViewfinderOverlays> createState() => _ViewfinderOverlaysState();
}

class _ViewfinderOverlaysState extends State<ViewfinderOverlays>
    with TickerProviderStateMixin {
  late final AnimationController _focusController;
  late final AnimationController _recPulseController;

  @override
  void initState() {
    super.initState();
    _focusController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _recPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.focusReticleNormalized != null) {
      _focusController.forward(from: 0.0);
    }
    if (widget.isRecording) {
      _recPulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant ViewfinderOverlays oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusReticleNormalized != null &&
        (widget.focusReticleNormalized != oldWidget.focusReticleNormalized ||
            widget.focusTriggerId != oldWidget.focusTriggerId)) {
      _focusController.forward(from: 0.0);
    }
    if (widget.isRecording != oldWidget.isRecording) {
      if (widget.isRecording) {
        _recPulseController.repeat(reverse: true);
      } else {
        _recPulseController.stop();
        _recPulseController.reset();
      }
    }
  }

  @override
  void dispose() {
    _focusController.dispose();
    _recPulseController.dispose();
    super.dispose();
  }

  String _formatDuration(int ms) {
    final totalSec = math.max(0, ms ~/ 1000);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.hasBoundedWidth ? constraints.maxWidth : 300.0;
          final h = constraints.hasBoundedHeight ? constraints.maxHeight : 400.0;

          return Stack(
            fit: StackFit.expand,
            children: [
              // Canvas overlays: letterbox matte, grid, horizon level, AF reticle
              AnimatedBuilder(
                animation: _focusController,
                builder: (context, _) {
                  return CustomPaint(
                    painter: _ViewfinderOverlayPainter(
                      gridType: widget.gridType,
                      showHorizonLevel: widget.showHorizonLevel,
                      rollDegrees: widget.rollDegrees,
                      pitchDegrees: widget.pitchDegrees,
                      aspectRatio: widget.aspectRatio,
                      showLetterboxMatte: widget.showLetterboxMatte,
                      focusReticleNormalized: widget.focusReticleNormalized,
                      focusAnimValue: _focusController.value,
                      focusLocked: widget.focusLocked,
                      accentColor: widget.accentColor,
                    ),
                  );
                },
              ),

              // Video REC tally + audio level meter bar
              if (widget.isRecording && w >= 120 && h >= 80)
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedBuilder(
                        animation: _recPulseController,
                        builder: (context, _) {
                          return _VideoRecTallyPill(
                            timecode: _formatDuration(widget.recordingDurationMs),
                            pulse: _recPulseController.value,
                            audioPeakLevel: widget.audioPeakLevel,
                            recordAudio: widget.recordAudio,
                          );
                        },
                      ),
                    ),
                  ),
                ),

              // Burst counter HUD pill
              if (widget.burstCount > 0 && w >= 100 && h >= 60)
                Positioned(
                  bottom: 16,
                  left: 16,
                  right: 16,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0D0E12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.accentColor,
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.accentColor,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'BURST ${widget.burstCount.toString().padLeft(2, '0')}',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              inherit: false,
                              color: widget.accentColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Countdown timer HUD
              if (widget.countdownRemaining > 0 && w >= 90 && h >= 90)
                Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      key: ValueKey<int>(widget.countdownRemaining),
                      width: math.min(92.0, math.min(w, h) * 0.34),
                      height: math.min(92.0, math.min(w, h) * 0.34),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0x990A0B0E),
                        border: Border.all(
                          color: widget.accentColor,
                          width: 2.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: widget.accentColor.withValues(alpha: 0.45),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              '${widget.countdownRemaining}',
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(
                                inherit: false,
                                color: Color(0xFFFFFFFF),
                                fontSize: 44,
                                fontWeight: FontWeight.w800,
                                fontFeatures: [ui.FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _VideoRecTallyPill extends StatelessWidget {
  const _VideoRecTallyPill({
    required this.timecode,
    required this.pulse,
    required this.audioPeakLevel,
    required this.recordAudio,
  });

  final String timecode;
  final double pulse;
  final double audioPeakLevel;
  final bool recordAudio;

  @override
  Widget build(BuildContext context) {
    const crimson = Color(0xFFFF2D3A);
    final level = audioPeakLevel.clamp(0.0, 1.0);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xCC0D0E12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: crimson.withValues(alpha: 0.65),
          width: 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x77000000),
            blurRadius: 8,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: crimson.withValues(alpha: 0.55 + 0.45 * pulse),
              boxShadow: [
                BoxShadow(
                  color: crimson.withValues(alpha: 0.4 + 0.45 * pulse),
                  blurRadius: 6,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Text(
            'REC',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              inherit: false,
              color: crimson,
              fontSize: 10.5,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            timecode,
            maxLines: 1,
            softWrap: false,
            style: const TextStyle(
              inherit: false,
              color: Color(0xFFF5F6F8),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          if (!recordAudio)
            const Text(
              'MUTE',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                inherit: false,
                color: Color(0x99A0A5AE),
                fontSize: 9.0,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            SizedBox(
              width: 44,
              height: 8,
              child: CustomPaint(
                painter: _AudioMeterPainter(level: level),
              ),
            ),
        ],
      ),
    );
  }
}

class _AudioMeterPainter extends CustomPainter {
  const _AudioMeterPainter({required this.level});

  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    const segments = 10;
    final segW = (size.width - (segments - 1) * 1.5) / segments;
    for (var i = 0; i < segments; i++) {
      final threshold = (i + 1) / segments;
      final active = level >= threshold - 0.04;
      final Color activeColor;
      if (i >= 8) {
        activeColor = const Color(0xFFFF3B30);
      } else if (i >= 6) {
        activeColor = const Color(0xFFFFCC00);
      } else {
        activeColor = const Color(0xFF34C759);
      }
      final x = i * (segW + 1.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 1, segW, size.height - 2),
          const Radius.circular(1),
        ),
        Paint()
          ..color = active ? activeColor : const Color(0x33FFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AudioMeterPainter oldDelegate) =>
      oldDelegate.level != level;
}

class _ViewfinderOverlayPainter extends CustomPainter {
  const _ViewfinderOverlayPainter({
    required this.gridType,
    required this.showHorizonLevel,
    required this.rollDegrees,
    required this.pitchDegrees,
    required this.aspectRatio,
    required this.showLetterboxMatte,
    required this.focusReticleNormalized,
    required this.focusAnimValue,
    required this.focusLocked,
    required this.accentColor,
  });

  final GridOverlayType gridType;
  final bool showHorizonLevel;
  final double rollDegrees;
  final double pitchDegrees;
  final CaptureAspectRatio aspectRatio;
  final bool showLetterboxMatte;
  final Offset? focusReticleNormalized;
  final double focusAnimValue;
  final bool focusLocked;
  final Color accentColor;

  Rect _computeActiveRect(Size size) {
    final isLandscape = size.width > size.height;
    final targetAspect = isLandscape
        ? aspectRatio.portraitNumeratorOverDenominator
        : aspectRatio.previewAspectPortrait;
    final containerAspect = size.width / math.max(1.0, size.height);

    if ((containerAspect - targetAspect).abs() < 0.015) {
      return Offset.zero & size;
    }

    if (containerAspect > targetAspect) {
      final activeW = size.height * targetAspect;
      return Rect.fromLTWH(
        (size.width - activeW) * 0.5,
        0,
        activeW,
        size.height,
      );
    } else {
      final activeH = size.width / targetAspect;
      return Rect.fromLTWH(
        0,
        (size.height - activeH) * 0.5,
        size.width,
        activeH,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final fullRect = Offset.zero & size;
    final activeRect = _computeActiveRect(size);

    // 1. Aspect Ratio Letterbox Matte
    if (showLetterboxMatte && activeRect != fullRect) {
      final mattePath = Path()
        ..addRect(fullRect)
        ..addRect(activeRect)
        ..fillType = PathFillType.evenOdd;
      canvas.drawPath(
        mattePath,
        Paint()..color = const Color(0xC807080A),
      );
      canvas.drawRect(
        activeRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = const Color(0x55FFFFFF),
      );
    }

    // 2. Composition Grid clipped to active frame
    if (gridType != GridOverlayType.none) {
      canvas.save();
      canvas.clipRect(activeRect);
      _paintGrid(canvas, activeRect);
      canvas.restore();
    }

    // 3. Dual-Axis Horizon Level
    if (showHorizonLevel && size.shortestSide >= 100) {
      _paintHorizonLevel(canvas, activeRect);
    }

    // 4. Animated Tap-to-Focus Reticle
    if (focusReticleNormalized != null &&
        (focusLocked || focusAnimValue < 0.999)) {
      _paintFocusReticle(canvas, size);
    }
  }

  void _paintGrid(Canvas canvas, Rect rect) {
    final shadowPaint = Paint()
      ..color = const Color(0x45000000)
      ..strokeWidth = 1.6;
    final linePaint = Paint()
      ..color = const Color(0x70FFFFFF)
      ..strokeWidth = 0.85;

    void drawDualLine(Offset a, Offset b) {
      canvas.drawLine(a, b, shadowPaint);
      canvas.drawLine(a, b, linePaint);
    }

    switch (gridType) {
      case GridOverlayType.none:
        break;
      case GridOverlayType.ruleOfThirds:
        for (final f in [1.0 / 3.0, 2.0 / 3.0]) {
          final x = rect.left + rect.width * f;
          final y = rect.top + rect.height * f;
          drawDualLine(Offset(x, rect.top), Offset(x, rect.bottom));
          drawDualLine(Offset(rect.left, y), Offset(rect.right, y));
        }
      case GridOverlayType.square:
        final side = math.min(rect.width, rect.height);
        final sq = Rect.fromCenter(
          center: rect.center,
          width: side,
          height: side,
        );
        canvas.drawRect(sq, shadowPaint..style = PaintingStyle.stroke);
        canvas.drawRect(sq, linePaint..style = PaintingStyle.stroke);
        // Subtle center reticle cross
        drawDualLine(
          rect.center - const Offset(8, 0),
          rect.center + const Offset(8, 0),
        );
        drawDualLine(
          rect.center - const Offset(0, 8),
          rect.center + const Offset(0, 8),
        );
      case GridOverlayType.goldenRatio:
        for (final f in [0.381966, 0.618034]) {
          final x = rect.left + rect.width * f;
          final y = rect.top + rect.height * f;
          drawDualLine(Offset(x, rect.top), Offset(x, rect.bottom));
          drawDualLine(Offset(rect.left, y), Offset(rect.right, y));
        }
      case GridOverlayType.diagonal:
        drawDualLine(rect.topLeft, rect.bottomRight);
        drawDualLine(rect.topRight, rect.bottomLeft);
        drawDualLine(
          rect.center - const Offset(8, 0),
          rect.center + const Offset(8, 0),
        );
        drawDualLine(
          rect.center - const Offset(0, 8),
          rect.center + const Offset(0, 8),
        );
    }
  }

  void _paintHorizonLevel(Canvas canvas, Rect rect) {
    final center = rect.center;
    final rollSnap = rollDegrees.abs() <= 1.0;
    final pitchSnap = pitchDegrees.abs() <= 1.0;
    final fullLevelSnap = rollSnap && pitchSnap;

    const emerald = Color(0xFF34C759);
    const neutral = Color(0xCCFFFFFF);

    final rollColor = fullLevelSnap || rollSnap ? emerald : neutral;
    final pitchColor = fullLevelSnap || pitchSnap ? emerald : neutral;

    // Stationary left/right reference wing ticks
    final refPaint = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(center.dx - 44, center.dy),
      Offset(center.dx - 34, center.dy),
      refPaint,
    );
    canvas.drawLine(
      Offset(center.dx + 34, center.dy),
      Offset(center.dx + 44, center.dy),
      refPaint,
    );

    // Rotating roll wings (snaps to exact 0° visually when within ±1°)
    final effectiveRollRad =
        (rollSnap ? 0.0 : -rollDegrees.clamp(-45.0, 45.0)) * math.pi / 180.0;
    final pitchOffsetPx =
        (pitchSnap ? 0.0 : pitchDegrees.clamp(-25.0, 25.0)) * 0.9;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(effectiveRollRad);

    final rollShadow = Paint()
      ..color = const Color(0x66000000)
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round;
    final rollPaint = Paint()
      ..color = rollColor
      ..strokeWidth = fullLevelSnap ? 2.0 : 1.5
      ..strokeCap = StrokeCap.round;

    // Left & right horizon wings
    canvas.drawLine(const Offset(-32, 0), const Offset(-12, 0), rollShadow);
    canvas.drawLine(const Offset(12, 0), const Offset(32, 0), rollShadow);
    canvas.drawLine(const Offset(-32, 0), const Offset(-12, 0), rollPaint);
    canvas.drawLine(const Offset(12, 0), const Offset(32, 0), rollPaint);

    // Pitch-offset inner crosshair dot / bar
    final pitchPaint = Paint()
      ..color = pitchColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-7, pitchOffsetPx),
      Offset(7, pitchOffsetPx),
      pitchPaint,
    );
    if (fullLevelSnap) {
      canvas.drawCircle(Offset.zero, 3.0, Paint()..color = emerald);
    } else {
      canvas.drawCircle(
        Offset.zero,
        2.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = const Color(0x99FFFFFF),
      );
    }

    canvas.restore();
  }

  void _paintFocusReticle(Canvas canvas, Size size) {
    final norm = focusReticleNormalized!;
    final center = Offset(
      norm.dx.clamp(0.05, 0.95) * size.width,
      norm.dy.clamp(0.05, 0.95) * size.height,
    );

    // Snap-in scale over first 12% of animation, hold, then fade out smoothly
    final enterT = (focusAnimValue / 0.12).clamp(0.0, 1.0);
    final scale = 1.38 - 0.38 * Curves.easeOutBack.transform(enterT);
    final opacity = focusLocked
        ? 0.95
        : (focusAnimValue < 0.72
            ? 0.95
            : (1.0 - (focusAnimValue - 0.72) / 0.28).clamp(0.0, 1.0));
    if (opacity <= 0.01) return;

    final half = 24.0 * scale;
    final corner = 9.0 * scale;
    final color = (focusLocked ? const Color(0xFFFFD60A) : accentColor)
        .withValues(alpha: opacity);

    final shadow = Paint()
      ..color = Color.fromRGBO(0, 0, 0, 0.55 * opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.square;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.square;

    final r = Rect.fromCenter(center: center, width: half * 2, height: half * 2);
    final corners = Path()
      ..moveTo(r.left, r.top + corner)
      ..lineTo(r.left, r.top)
      ..lineTo(r.left + corner, r.top)
      ..moveTo(r.right - corner, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right, r.top + corner)
      ..moveTo(r.left, r.bottom - corner)
      ..lineTo(r.left, r.bottom)
      ..lineTo(r.left + corner, r.bottom)
      ..moveTo(r.right - corner, r.bottom)
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.right, r.bottom - corner);

    canvas.drawPath(corners, shadow);
    canvas.drawPath(corners, stroke);

    // Inner AF cross
    canvas.drawLine(
      center - const Offset(4, 0),
      center + const Offset(4, 0),
      stroke,
    );
    canvas.drawLine(
      center - const Offset(0, 4),
      center + const Offset(0, 4),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ViewfinderOverlayPainter oldDelegate) {
    return oldDelegate.gridType != gridType ||
        oldDelegate.showHorizonLevel != showHorizonLevel ||
        oldDelegate.rollDegrees != rollDegrees ||
        oldDelegate.pitchDegrees != pitchDegrees ||
        oldDelegate.aspectRatio != aspectRatio ||
        oldDelegate.showLetterboxMatte != showLetterboxMatte ||
        oldDelegate.focusReticleNormalized != focusReticleNormalized ||
        oldDelegate.focusAnimValue != focusAnimValue ||
        oldDelegate.focusLocked != focusLocked ||
        oldDelegate.accentColor != accentColor;
  }
}
