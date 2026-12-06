import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';

/// Machined cylindrical knurled wheel supporting horizontal (Style Dial) and
/// vertical (Exposure / Action Dial) operation with perspective-foreshortened
/// ridges, tilt-reactive dynamic specular band, and quantized detent stepping.
class KnurledDial extends StatefulWidget {
  const KnurledDial({
    super.key,
    this.axis = Axis.horizontal,
    required this.onStep,
    this.colorway,
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.showTickIndicator = true,
    this.indicatorColor,
    this.label,
    this.valueLabel,
    this.stepPixels = 18.0,
    this.width,
    this.height,
    this.onDragStart,
    this.onDragEnd,
    this.semanticLabel,
  });

  final Axis axis;
  final ValueChanged<int> onStep;
  final CameraColorway? colorway;
  final double lightX;
  final double lightY;
  final bool showTickIndicator;
  final Color? indicatorColor;
  final String? label;
  final String? valueLabel;
  final double stepPixels;
  final double? width;
  final double? height;
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;
  final String? semanticLabel;

  @override
  State<KnurledDial> createState() => _KnurledDialState();
}

class _KnurledDialState extends State<KnurledDial>
    with SingleTickerProviderStateMixin {
  double _phase = 0.0;
  double _accumulatedDrag = 0.0;
  bool _isDragging = false;

  late final AnimationController _settleController;
  double _settleStartPhase = 0.0;
  double _settleTargetPhase = 0.0;

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    )..addListener(_onSettleTick);
  }

  void _onSettleTick() {
    final t = Curves.easeOutCubic.transform(_settleController.value);
    setState(() {
      _phase = _settleStartPhase + (_settleTargetPhase - _settleStartPhase) * t;
    });
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  void _handleDragStart() {
    _settleController.stop();
    setState(() {
      _isDragging = true;
    });
    widget.onDragStart?.call();
  }

  void _applyDelta(double deltaPx) {
    final stepSize = math.max(4.0, widget.stepPixels);
    _accumulatedDrag += deltaPx;
    final steps = (_accumulatedDrag / stepSize).truncate();
    if (steps != 0) {
      _accumulatedDrag -= steps * stepSize;
      widget.onStep(steps);
    }

    // Visual cylinder rotation phase in radians
    final dPhase = deltaPx * 0.022;
    setState(() {
      _phase = (_phase + dPhase) % (math.pi * 2);
    });
  }

  void _handleDragEnd() {
    // Snap visual phase to nearest ridge detent without triggering extra steps
    const dTheta = math.pi / 26.0;
    final snapped = (_phase / dTheta).round() * dTheta;
    _settleStartPhase = _phase;
    _settleTargetPhase = snapped;
    _accumulatedDrag = 0.0;
    setState(() {
      _isDragging = false;
    });
    _settleController.forward(from: 0.0);
    widget.onDragEnd?.call();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final raw = widget.axis == Axis.horizontal
          ? (event.scrollDelta.dx != 0
              ? event.scrollDelta.dx
              : event.scrollDelta.dy)
          : -event.scrollDelta.dy;
      if (raw.abs() > 0.5) {
        widget.onStep(raw > 0 ? 1 : -1);
        setState(() {
          _phase = (_phase + (raw > 0 ? 0.12 : -0.12)) % (math.pi * 2);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHorizontal = widget.axis == Axis.horizontal;
    final baseDialColor = widget.colorway?.dialColor ?? const Color(0xFF393D45);
    final bezelColor = widget.colorway?.bezelColor ?? const Color(0xFF101114);
    final accent = widget.indicatorColor ??
        widget.colorway?.accentColor ??
        const Color(0xFFFF5A1F);
    final textColor = widget.colorway?.textColor ?? const Color(0xFFF5F5F7);

    final widgetBody = LayoutBuilder(
      builder: (context, constraints) {
        final w = widget.width ??
            (isHorizontal
                ? (constraints.hasBoundedWidth ? constraints.maxWidth : 180.0)
                : 46.0);
        final h = widget.height ??
            (isHorizontal
                ? 44.0
                : (constraints.hasBoundedHeight
                    ? constraints.maxHeight
                    : 150.0));

        return SizedBox(
          width: w,
          height: h,
          child: Semantics(
            label: widget.semanticLabel ?? widget.label ?? 'Knurled Dial',
            value: widget.valueLabel,
            slider: true,
            child: Listener(
              onPointerSignal: _handlePointerSignal,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart:
                    isHorizontal ? (_) => _handleDragStart() : null,
                onHorizontalDragUpdate:
                    isHorizontal ? (d) => _applyDelta(d.delta.dx) : null,
                onHorizontalDragEnd: isHorizontal ? (_) => _handleDragEnd() : null,
                onHorizontalDragCancel: isHorizontal ? _handleDragEnd : null,
                onVerticalDragStart:
                    !isHorizontal ? (_) => _handleDragStart() : null,
                onVerticalDragUpdate:
                    !isHorizontal ? (d) => _applyDelta(-d.delta.dy) : null,
                onVerticalDragEnd: !isHorizontal ? (_) => _handleDragEnd() : null,
                onVerticalDragCancel: !isHorizontal ? _handleDragEnd : null,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: _KnurledDrumPainter(
                          axis: widget.axis,
                          phase: _phase,
                          dialColor: baseDialColor,
                          bezelColor: bezelColor,
                          accentColor: accent,
                          lightX: widget.lightX.clamp(-1.0, 1.0),
                          lightY: widget.lightY.clamp(-1.0, 1.0),
                          showTickIndicator: widget.showTickIndicator,
                          isDragging: _isDragging,
                        ),
                      ),
                      if (widget.label != null || widget.valueLabel != null)
                        IgnorePointer(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: isHorizontal
                                ? Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      if (widget.label != null)
                                        Flexible(
                                          child: _DialMicroTag(
                                            text: widget.label!,
                                            color: textColor,
                                          ),
                                        ),
                                      if (widget.valueLabel != null)
                                        Flexible(
                                          child: _DialMicroTag(
                                            text: widget.valueLabel!,
                                            color: accent,
                                            bold: true,
                                          ),
                                        ),
                                    ],
                                  )
                                : Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      if (widget.label != null)
                                        Flexible(
                                          child: _DialMicroTag(
                                            text: widget.label!,
                                            color: textColor,
                                          ),
                                        ),
                                      if (widget.valueLabel != null)
                                        Flexible(
                                          child: _DialMicroTag(
                                            text: widget.valueLabel!,
                                            color: accent,
                                            bold: true,
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    return widgetBody;
  }
}

class _DialMicroTag extends StatelessWidget {
  const _DialMicroTag({
    required this.text,
    required this.color,
    this.bold = false,
  });

  final String text;
  final Color color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xAA0C0D10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            inherit: false,
            color: color,
            fontSize: 9.0,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}

class _KnurledDrumPainter extends CustomPainter {
  const _KnurledDrumPainter({
    required this.axis,
    required this.phase,
    required this.dialColor,
    required this.bezelColor,
    required this.accentColor,
    required this.lightX,
    required this.lightY,
    required this.showTickIndicator,
    required this.isDragging,
  });

  final Axis axis;
  final double phase;
  final Color dialColor;
  final Color bezelColor;
  final Color accentColor;
  final double lightX;
  final double lightY;
  final bool showTickIndicator;
  final bool isDragging;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rect = Offset.zero & size;
    final isHorizontal = axis == Axis.horizontal;

    // 1. Recessed machined housing slot
    canvas.drawRect(rect, Paint()..color = bezelColor);

    final drumRect = isHorizontal
        ? Rect.fromLTWH(3, 4, math.max(4, size.width - 6), math.max(4, size.height - 8))
        : Rect.fromLTWH(4, 3, math.max(4, size.width - 8), math.max(4, size.height - 6));

    final drumRRect = RRect.fromRectAndRadius(drumRect, const Radius.circular(6));
    canvas.save();
    canvas.clipRRect(drumRRect);

    // 2. Cylindrical metallic gradient + dynamic tilt specular highlight band
    final specCenter = (isHorizontal ? lightX : -lightY).clamp(-0.68, 0.68);
    final darkEdge = Color.lerp(dialColor, const Color(0xFF000000), 0.65)!;
    final midTone = dialColor;
    final specPeak = Color.lerp(
      dialColor,
      const Color(0xFFFFFFFF),
      isDragging ? 0.56 : 0.44,
    )!;

    final s1 = ((specCenter + 1.0) * 0.5 - 0.18).clamp(0.05, 0.90);
    final s2 = ((specCenter + 1.0) * 0.5).clamp(s1 + 0.02, 0.94);
    final s3 = ((specCenter + 1.0) * 0.5 + 0.18).clamp(s2 + 0.02, 0.98);

    canvas.drawRect(
      drumRect,
      Paint()
        ..shader = LinearGradient(
          begin: isHorizontal ? Alignment.centerLeft : Alignment.topCenter,
          end: isHorizontal ? Alignment.centerRight : Alignment.bottomCenter,
          colors: [
            darkEdge,
            midTone,
            specPeak,
            midTone,
            darkEdge,
          ],
          stops: [0.0, s1, s2, s3, 1.0],
        ).createShader(drumRect),
    );

    // Cross-axis bevel shading (makes wheel look rounded across thickness too)
    canvas.drawRect(
      drumRect,
      Paint()
        ..shader = LinearGradient(
          begin: isHorizontal ? Alignment.topCenter : Alignment.centerLeft,
          end: isHorizontal ? Alignment.bottomCenter : Alignment.centerRight,
          colors: const [
            Color(0x36FFFFFF),
            Color(0x00FFFFFF),
            Color(0x55000000),
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(drumRect),
    );

    // 3. Perspective-foreshortened knurled ridges along cylinder curvature
    const ridgeCount = 28;
    const dTheta = math.pi / ridgeCount;
    // Normalize phase modulo dTheta so ridges seamlessly scroll around cylinder
    final wrappedPhase = phase % dTheta;
    final halfSpan = (isHorizontal ? drumRect.width : drumRect.height) * 0.5;
    final centerCoord = isHorizontal ? drumRect.center.dx : drumRect.center.dy;

    for (var i = -ridgeCount; i <= ridgeCount; i++) {
      final theta = i * dTheta + wrappedPhase;
      if (theta < -math.pi * 0.49 || theta > math.pi * 0.49) continue;

      final u = math.sin(theta); // perspective projection [-1, 1]
      final foreshorten = math.cos(theta); // 1.0 at center, -> 0.0 at horizon
      final pos = centerCoord + u * halfSpan;

      // Ridge normal lighting against light direction
      final normalLit =
          ((u * (isHorizontal ? lightX : lightY) + foreshorten * 0.72))
              .clamp(-1.0, 1.0);
      final grooveAlpha = (0.30 + 0.35 * (1.0 - foreshorten)).clamp(0.0, 0.75);
      final edgeAlpha = (0.14 + 0.34 * math.max(0.0, normalLit) * foreshorten)
          .clamp(0.0, 0.55);

      final grooveWidth = math.max(0.7, 1.5 * foreshorten);
      final groovePaint = Paint()
        ..color = Color.fromRGBO(0, 0, 0, grooveAlpha)
        ..strokeWidth = grooveWidth;
      final ridgeHighlightPaint = Paint()
        ..color = Color.fromRGBO(255, 255, 255, edgeAlpha)
        ..strokeWidth = math.max(0.5, 1.0 * foreshorten);

      if (isHorizontal) {
        canvas.drawLine(
          Offset(pos, drumRect.top + 1.5),
          Offset(pos, drumRect.bottom - 1.5),
          groovePaint,
        );
        canvas.drawLine(
          Offset(pos + grooveWidth * 0.8, drumRect.top + 2.0),
          Offset(pos + grooveWidth * 0.8, drumRect.bottom - 2.0),
          ridgeHighlightPaint,
        );
      } else {
        canvas.drawLine(
          Offset(drumRect.left + 1.5, pos),
          Offset(drumRect.right - 1.5, pos),
          groovePaint,
        );
        canvas.drawLine(
          Offset(drumRect.left + 2.0, pos + grooveWidth * 0.8),
          Offset(drumRect.right - 2.0, pos + grooveWidth * 0.8),
          ridgeHighlightPaint,
        );
      }
    }

    canvas.restore();

    // 4. Inner bezel shadow rim around drum opening
    canvas.drawRRect(
      drumRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0x99000000),
    );

    // 5. Optional stationary lubber tick mark indicator & bezel calibration pips
    if (showTickIndicator) {
      final tickPaint = Paint()
        ..color = const Color(0x55FFFFFF)
        ..strokeWidth = 1.0;

      if (isHorizontal) {
        final cx = rect.center.dx;
        for (var k = -2; k <= 2; k++) {
          if (k == 0) continue;
          final tx = cx + k * 14.0;
          if (tx > rect.left + 6 && tx < rect.right - 6) {
            canvas.drawLine(Offset(tx, 1), Offset(tx, 3.5), tickPaint);
          }
        }
        final tri = Path()
          ..moveTo(cx - 4.5, 0.5)
          ..lineTo(cx + 4.5, 0.5)
          ..lineTo(cx, 6.0)
          ..close();
        canvas.drawPath(tri, Paint()..color = accentColor);
        canvas.drawLine(
          Offset(cx, drumRect.top),
          Offset(cx, drumRect.bottom),
          Paint()
            ..color = accentColor.withValues(alpha: 0.42)
            ..strokeWidth = 1.2,
        );
      } else {
        final cy = rect.center.dy;
        for (var k = -2; k <= 2; k++) {
          if (k == 0) continue;
          final ty = cy + k * 14.0;
          if (ty > rect.top + 6 && ty < rect.bottom - 6) {
            canvas.drawLine(Offset(1, ty), Offset(3.5, ty), tickPaint);
          }
        }
        final tri = Path()
          ..moveTo(0.5, cy - 4.5)
          ..lineTo(0.5, cy + 4.5)
          ..lineTo(6.0, cy)
          ..close();
        canvas.drawPath(tri, Paint()..color = accentColor);
        canvas.drawLine(
          Offset(drumRect.left, cy),
          Offset(drumRect.right, cy),
          Paint()
            ..color = accentColor.withValues(alpha: 0.42)
            ..strokeWidth = 1.2,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _KnurledDrumPainter oldDelegate) {
    return oldDelegate.axis != axis ||
        oldDelegate.phase != phase ||
        oldDelegate.dialColor != dialColor ||
        oldDelegate.bezelColor != bezelColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.lightX != lightX ||
        oldDelegate.lightY != lightY ||
        oldDelegate.showTickIndicator != showTickIndicator ||
        oldDelegate.isDragging != isDragging;
  }
}
