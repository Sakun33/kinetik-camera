import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';
import '../core/models/shooting_state.dart';

/// Drag-to-summon radial machined focus ring overlay with calibrated distance
/// ticks (`8cm .. 0.3m .. 1m .. 3m .. ∞`), active lens min-focus stop marker,
/// Macro badge, live distance badge, and optional circular 2.5× magnifier loupe.
class PrecisionFocusRingOverlay extends StatefulWidget {
  const PrecisionFocusRingOverlay({
    super.key,
    required this.focusNormalized,
    required this.onFocusChanged,
    this.onFocusEnd,
    this.onToggleMacro,
    this.onResetAutoFocus,
    this.focusAuto = true,
    this.macroEnabled = false,
    this.activeLens,
    this.minFocusDistance,
    this.focusPointNormalized = const Offset(0.5, 0.5),
    this.showMagnifierLoupe = true,
    this.loupeImage,
    this.colorway,
    this.accentColor,
    this.isVisible,
    this.enableDragToSummon = true,
    this.child,
  });

  final double focusNormalized;
  final ValueChanged<double> onFocusChanged;
  final VoidCallback? onFocusEnd;
  final VoidCallback? onToggleMacro;
  final VoidCallback? onResetAutoFocus;
  final bool focusAuto;
  final bool macroEnabled;
  final CameraLensInfo? activeLens;
  final double? minFocusDistance;
  final Offset focusPointNormalized;
  final bool showMagnifierLoupe;
  final ui.Image? loupeImage;
  final CameraColorway? colorway;
  final Color? accentColor;
  final bool? isVisible;
  final bool enableDragToSummon;
  final Widget? child;

  @override
  State<PrecisionFocusRingOverlay> createState() =>
      _PrecisionFocusRingOverlayState();
}

class _PrecisionFocusRingOverlayState extends State<PrecisionFocusRingOverlay> {
  bool _dragSummoned = false;
  Timer? _dismissTimer;

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    if (!widget.enableDragToSummon) return;
    _dismissTimer?.cancel();
    setState(() {
      _dragSummoned = true;
    });
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    if (!widget.enableDragToSummon) return;
    final span = math.max(180.0, width * 0.72);
    final next = (widget.focusNormalized + details.delta.dx / span)
        .clamp(0.0, 1.0);
    widget.onFocusChanged(next);
  }

  void _onDragEnd() {
    if (!widget.enableDragToSummon) return;
    widget.onFocusEnd?.call();
    _dismissTimer?.cancel();
    _dismissTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() {
          _dragSummoned = false;
        });
      }
    });
  }

  /// Exact inverse of ShootingState.focusDistanceLabel's exponential curve:
  /// `meters = 0.08 * (1 + 120 * t^2)`
  static double _normalizedForMeters(double meters) {
    final ratio = ((meters / 0.08) - 1.0) / 120.0;
    if (ratio <= 0.0) return 0.0;
    return math.sqrt(ratio).clamp(0.0, 1.0);
  }

  double get _minFocusNormalized {
    final diopters =
        widget.activeLens?.minFocusDistance ?? widget.minFocusDistance ?? 9.0;
    if (diopters <= 0.01) return 0.0;
    final minMeters = (1.0 / diopters).clamp(0.08, 2.0);
    return _normalizedForMeters(minMeters).clamp(0.0, 0.94);
  }

  String get _distanceText {
    if (widget.focusAuto && !widget.macroEnabled && !_dragSummoned && widget.isVisible != true) {
      return 'AF';
    }
    final t = widget.focusNormalized.clamp(0.0, 1.0);
    if (t >= 0.96) return '∞';
    final meters = 0.08 * (1.0 + t * t * 120.0);
    if (meters < 1.0) return '${(meters * 100).round()}cm';
    return '${meters.toStringAsFixed(1)}m';
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.isVisible ?? _dragSummoned;
    final accent = widget.accentColor ??
        (widget.colorway != null &&
                widget.colorway!.accentColor.computeLuminance() > 0.22
            ? widget.colorway!.accentColor
            : const Color(0xFFFFD60A));
    final isMacroZone = widget.macroEnabled || widget.focusNormalized < 0.22;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.hasBoundedWidth ? constraints.maxWidth : 340.0;
        final h = constraints.hasBoundedHeight ? constraints.maxHeight : 420.0;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart:
              widget.enableDragToSummon ? _onDragStart : null,
          onHorizontalDragUpdate: widget.enableDragToSummon
              ? (d) => _onDragUpdate(d, w)
              : null,
          onHorizontalDragEnd:
              widget.enableDragToSummon ? (_) => _onDragEnd() : null,
          onHorizontalDragCancel:
              widget.enableDragToSummon ? _onDragEnd : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (widget.child != null) widget.child!,
              IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  opacity: visible ? 1.0 : 0.0,
                  child: w < 120 || h < 120
                      ? const SizedBox.shrink()
                      : _buildHudLayer(
                          w: w,
                          h: h,
                          accent: accent,
                          isMacroZone: isMacroZone,
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHudLayer({
    required double w,
    required double h,
    required Color accent,
    required bool isMacroZone,
  }) {
    final loupeRadius = math.min(48.0, math.min(w, h) * 0.16).clamp(26.0, 48.0);
    final fpX = (widget.focusPointNormalized.dx.clamp(0.0, 1.0) * w)
        .clamp(loupeRadius + 10, math.max(loupeRadius + 10, w - loupeRadius - 10));
    final fpY = (widget.focusPointNormalized.dy.clamp(0.0, 1.0) * h)
        .clamp(loupeRadius + 10, math.max(loupeRadius + 10, h - loupeRadius - 120));

    final ringSize = math.min(w * 0.84, 290.0).clamp(150.0, 290.0);
    final ringHeight = math.min(h * 0.44, 150.0).clamp(96.0, 150.0);

    return Stack(
      children: [
        // Optional circular 2.5x magnifier loupe centered near focus point
        if (widget.showMagnifierLoupe && h >= 210)
          Positioned(
            left: fpX - loupeRadius,
            top: fpY - loupeRadius,
            width: loupeRadius * 2,
            height: loupeRadius * 2,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _MagnifierLoupePainter(
                  loupeImage: widget.loupeImage,
                  focusPointNormalized: widget.focusPointNormalized,
                  accentColor: accent,
                ),
              ),
            ),
          ),

        // Radial calibrated machined focus ring + HUD badges at lower center
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          child: Center(
            child: SizedBox(
              width: ringSize,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Badges row: Macro + Live Distance + AF reset
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      GestureDetector(
                        onTap: widget.onToggleMacro,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: isMacroZone
                                ? accent
                                : const Color(0xCC111216),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isMacroZone
                                  ? accent
                                  : const Color(0x44FFFFFF),
                              width: 0.9,
                            ),
                          ),
                          child: Text(
                            'MACRO',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              inherit: false,
                              color: isMacroZone
                                  ? const Color(0xFF101114)
                                  : const Color(0xFFD4D7DD),
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xDD0C0D10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: accent, width: 1.0),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x88000000),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                        child: Text(
                          _distanceText,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            inherit: false,
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [ui.FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (!widget.focusAuto && widget.onResetAutoFocus != null)
                        GestureDetector(
                          onTap: widget.onResetAutoFocus,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xCC1A1D22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0x55FFFFFF),
                                width: 0.9,
                              ),
                            ),
                            child: const Text(
                              'AF',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                inherit: false,
                                color: Color(0xFFF5F5F7),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // Calibrated radial focus drum arc
                  SizedBox(
                    width: ringSize,
                    height: ringHeight,
                    child: CustomPaint(
                      painter: _RadialFocusScalePainter(
                        focusNormalized: widget.focusNormalized.clamp(0.0, 1.0),
                        minFocusNormalized: _minFocusNormalized,
                        accentColor: accent,
                        lensLabel: widget.activeLens?.label ?? '1x',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RadialFocusScalePainter extends CustomPainter {
  const _RadialFocusScalePainter({
    required this.focusNormalized,
    required this.minFocusNormalized,
    required this.accentColor,
    required this.lensLabel,
  });

  final double focusNormalized;
  final double minFocusNormalized;
  final Color accentColor;
  final String lensLabel;

  static const _stops = <(double t, String label)>[
    (0.00, '8cm'),
    (0.151, '0.3m'),
    (0.310, '1m'),
    (0.551, '3m'),
    (0.98, '∞'),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final cx = size.width * 0.5;
    final radius = math.max(size.width * 0.72, 170.0);
    final cy = size.height + radius - size.height * 0.58;
    final center = Offset(cx, cy);

    // Total angular span for normalized [0, 1] along the wheel
    const totalSpanRad = 1.10; // ~63 degrees visible barrel arc
    const topAngle = -math.pi * 0.5;

    // 1. Machined dark barrel arc backing
    final arcRect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      arcRect,
      topAngle - 0.55,
      1.10,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 42
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xD90E1014),
    );
    // Crisp top/bottom machined bevel rims on the ring
    for (final rOff in [-20.5, 20.5]) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius + rOff),
        topAngle - 0.55,
        1.10,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = const Color(0x44FFFFFF),
      );
    }

    // 2. Fine rotating calibration ticks across [0..1]
    const tickCount = 40;
    for (var i = 0; i <= tickCount; i++) {
      final t = i / tickCount;
      final angle = topAngle + (t - focusNormalized) * totalSpanRad;
      if ((angle - topAngle).abs() > 0.52) continue;

      final isMajor = i % 5 == 0;
      final inDeadZone = t < minFocusNormalized - 0.01;
      final fade = (1.0 - ((angle - topAngle).abs() / 0.52)).clamp(0.0, 1.0);
      final rIn = radius - (isMajor ? 14.0 : 9.0);
      final rOut = radius + (isMajor ? 2.0 : 0.0);

      final p1 = Offset(
        center.dx + math.cos(angle) * rIn,
        center.dy + math.sin(angle) * rIn,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * rOut,
        center.dy + math.sin(angle) * rOut,
      );

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = (inDeadZone
                  ? const Color(0xFFFF453A)
                  : accentColor)
              .withValues(alpha: fade * (isMajor ? 0.92 : 0.48))
          ..strokeWidth = isMajor ? 1.6 : 0.9,
      );
    }

    // 3. Active lens min-focus mechanical stop marker
    final minAngle =
        topAngle + (minFocusNormalized - focusNormalized) * totalSpanRad;
    if ((minAngle - topAngle).abs() <= 0.50) {
      final p1 = Offset(
        center.dx + math.cos(minAngle) * (radius - 19),
        center.dy + math.sin(minAngle) * (radius - 19),
      );
      final p2 = Offset(
        center.dx + math.cos(minAngle) * (radius + 6),
        center.dy + math.sin(minAngle) * (radius + 6),
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = const Color(0xFFFF453A)
          ..strokeWidth = 2.2,
      );
      _drawAngledLabel(
        canvas,
        center,
        radius + 13,
        minAngle,
        'MIN',
        const Color(0xFFFF453A),
        8.0,
      );
    }

    // 4. Calibrated distance tick labels (8cm, 0.3m, 1m, 3m, ∞)
    for (final (t, label) in _stops) {
      final angle = topAngle + (t - focusNormalized) * totalSpanRad;
      if ((angle - topAngle).abs() > 0.48) continue;
      final fade = (1.0 - ((angle - topAngle).abs() / 0.48)).clamp(0.2, 1.0);
      _drawAngledLabel(
        canvas,
        center,
        radius + 11,
        angle,
        label,
        accentColor.withValues(alpha: fade),
        label == '∞' ? 12.5 : 9.5,
      );
    }

    // 5. Center fixed lubber index needle
    final lubberTop = Offset(cx, center.dy - radius - 22);
    final lubberBot = Offset(cx, center.dy - radius - 10);
    canvas.drawLine(
      lubberTop,
      lubberBot,
      Paint()
        ..color = const Color(0xFFFF3B30)
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    final tri = Path()
      ..moveTo(cx - 4.5, lubberTop.dy - 4)
      ..lineTo(cx + 4.5, lubberTop.dy - 4)
      ..lineTo(cx, lubberTop.dy + 2)
      ..close();
    canvas.drawPath(tri, Paint()..color = const Color(0xFFFF3B30));
  }

  void _drawAngledLabel(
    Canvas canvas,
    Offset center,
    double r,
    double angle,
    String text,
    Color color,
    double fontSize,
  ) {
    final pos = Offset(
      center.dx + math.cos(angle) * r,
      center.dy + math.sin(angle) * r,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          inherit: false,
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(angle + math.pi * 0.5);
    tp.paint(canvas, Offset(-tp.width * 0.5, -tp.height * 0.5));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RadialFocusScalePainter oldDelegate) {
    return oldDelegate.focusNormalized != focusNormalized ||
        oldDelegate.minFocusNormalized != minFocusNormalized ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.lensLabel != lensLabel;
  }
}

class _MagnifierLoupePainter extends CustomPainter {
  const _MagnifierLoupePainter({
    required this.loupeImage,
    required this.focusPointNormalized,
    required this.accentColor,
  });

  final ui.Image? loupeImage;
  final Offset focusPointNormalized;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final center = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.48;
    final circleRect = Rect.fromCircle(center: center, radius: r);

    // Outer optical shadow
    canvas.drawCircle(
      center + const Offset(0, 2),
      r + 2,
      Paint()
        ..color = const Color(0xAA000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    canvas.save();
    canvas.clipPath(Path()..addOval(circleRect));

    canvas.drawRect(circleRect, Paint()..color = const Color(0xFF121418));

    final img = loupeImage;
    if (img != null && !img.debugDisposed) {
      // 2.5x optical zoom centered on focusPointNormalized
      final iw = img.width.toDouble();
      final ih = img.height.toDouble();
      final cropW = iw / 2.5;
      final cropH = ih / 2.5;
      final cx = (focusPointNormalized.dx.clamp(0.0, 1.0) * iw)
          .clamp(cropW * 0.5, iw - cropW * 0.5);
      final cy = (focusPointNormalized.dy.clamp(0.0, 1.0) * ih)
          .clamp(cropH * 0.5, ih - cropH * 0.5);
      final src = Rect.fromCenter(
        center: Offset(cx, cy),
        width: cropW,
        height: cropH,
      );
      canvas.drawImageRect(
        img,
        src,
        circleRect,
        Paint()..filterQuality = FilterQuality.low,
      );
    } else {
      // Crisp optical reticule pattern fallback when native texture is used
      final gridPaint = Paint()
        ..color = const Color(0x28FFFFFF)
        ..strokeWidth = 0.7;
      for (var d = -2; d <= 2; d++) {
        final off = d * (r * 0.32);
        canvas.drawLine(
          Offset(center.dx + off, circleRect.top),
          Offset(center.dx + off, circleRect.bottom),
          gridPaint,
        );
        canvas.drawLine(
          Offset(circleRect.left, center.dy + off),
          Offset(circleRect.right, center.dy + off),
          gridPaint,
        );
      }
    }

    // Center focus crosshair inside loupe
    final crossPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.90)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(center.dx - 10, center.dy),
      Offset(center.dx - 3, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx + 3, center.dy),
      Offset(center.dx + 10, center.dy),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 10),
      Offset(center.dx, center.dy - 3),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + 3),
      Offset(center.dx, center.dy + 10),
      crossPaint,
    );

    // Subtle glass lens sheen
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.4, -0.5),
          radius: 0.95,
          colors: [
            Color(0x22FFFFFF),
            Color(0x00FFFFFF),
            Color(0x55000000),
          ],
          stops: [0.0, 0.55, 1.0],
        ).createShader(circleRect),
    );

    // 2.5x optical tag
    final tp = TextPainter(
      text: TextSpan(
        text: '2.5×',
        style: TextStyle(
          inherit: false,
          color: accentColor,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width * 0.5, circleRect.bottom - tp.height - 5));

    canvas.restore();

    // Machined metallic loupe bezel ring
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = accentColor,
    );
    canvas.drawCircle(
      center,
      r + 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0x99000000),
    );
  }

  @override
  bool shouldRepaint(covariant _MagnifierLoupePainter oldDelegate) {
    return oldDelegate.loupeImage != loupeImage ||
        oldDelegate.focusPointNormalized != focusPointNormalized ||
        oldDelegate.accentColor != accentColor;
  }
}
