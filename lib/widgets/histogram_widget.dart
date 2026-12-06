import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';
import '../core/models/shooting_state.dart';

/// Recessed OLED mini-display rendering smooth 32-bin RGB + Luminance area
/// curves along with shadow/highlight clipping warning LEDs.
class HistogramWidget extends StatelessWidget {
  const HistogramWidget({
    super.key,
    required this.histogram,
    this.width = 128.0,
    this.height = 50.0,
    this.colorway,
    this.highlightClipThreshold = 0.015,
    this.shadowClipThreshold = 0.025,
    this.showClipLeds = true,
    this.onTap,
  });

  final LiveHistogram histogram;
  final double width;
  final double height;
  final CameraColorway? colorway;
  final double highlightClipThreshold;
  final double shadowClipThreshold;
  final bool showClipLeds;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bezel = colorway?.bezelColor ?? const Color(0xFF0E1014);
    final shadowClipped = histogram.shadowClipPct > shadowClipThreshold;
    final highlightClipped = histogram.highlightClipPct > highlightClipThreshold;

    final body = SizedBox(
      width: width,
      height: height,
      child: Container(
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: bezel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0x30FFFFFF),
            width: 0.9,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 5,
              offset: Offset(0, 1.5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _HistogramPainter(histogram: histogram),
              ),
              if (showClipLeds) ...[
                // Shadow crush warning LED (top-left)
                Positioned(
                  top: 3,
                  left: 3.5,
                  child: _ClipLed(
                    active: shadowClipped,
                    activeColor: const Color(0xFF38BDF8),
                    dimColor: const Color(0xFF17222D),
                  ),
                ),
                // Highlight blowout warning LED (top-right)
                Positioned(
                  top: 3,
                  right: 3.5,
                  child: _ClipLed(
                    active: highlightClipped,
                    activeColor: const Color(0xFFFF3B30),
                    dimColor: const Color(0xFF2B1618),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return body;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: body,
    );
  }
}

class _ClipLed extends StatelessWidget {
  const _ClipLed({
    required this.active,
    required this.activeColor,
    required this.dimColor,
  });

  final bool active;
  final Color activeColor;
  final Color dimColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5.5,
      height: 5.5,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? activeColor : dimColor,
        border: Border.all(
          color: const Color(0x44FFFFFF),
          width: 0.5,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: activeColor.withValues(alpha: 0.9),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  const _HistogramPainter({required this.histogram});

  final LiveHistogram histogram;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rect = Offset.zero & size;

    // 1. Deep OLED glass background
    canvas.drawRect(rect, Paint()..color = const Color(0xFF06070A));

    // 2. Subtle exposure zone vertical grid lines (25%, 50%, 75%)
    final gridPaint = Paint()
      ..color = const Color(0x18FFFFFF)
      ..strokeWidth = 0.6;
    for (final f in const [0.25, 0.50, 0.75]) {
      final x = size.width * f;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      gridPaint,
    );

    final inner = Rect.fromLTWH(2, 4, math.max(1, size.width - 4), math.max(1, size.height - 6));

    // 3. Smooth RGB channel curves
    _drawChannelCurve(
      canvas,
      inner,
      histogram.red,
      fillColor: const Color(0x45FF453A),
      strokeColor: const Color(0xC8FF453A),
      strokeWidth: 0.9,
    );
    _drawChannelCurve(
      canvas,
      inner,
      histogram.green,
      fillColor: const Color(0x4532D74B),
      strokeColor: const Color(0xC832D74B),
      strokeWidth: 0.9,
    );
    _drawChannelCurve(
      canvas,
      inner,
      histogram.blue,
      fillColor: const Color(0x450A84FF),
      strokeColor: const Color(0xC80A84FF),
      strokeWidth: 0.9,
    );

    // 4. Master Luminance curve on top
    _drawChannelCurve(
      canvas,
      inner,
      histogram.luma,
      fillColor: const Color(0x2EFFFFFF),
      strokeColor: const Color(0xEEFFFFFF),
      strokeWidth: 1.3,
    );

    // 5. Subtle OLED glass sheen across top-left corner
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x1CFFFFFF), Color(0x00FFFFFF)],
          stops: [0.0, 0.45],
        ).createShader(rect),
    );
  }

  void _drawChannelCurve(
    Canvas canvas,
    Rect bounds,
    List<double> bins, {
    required Color fillColor,
    required Color strokeColor,
    required double strokeWidth,
  }) {
    if (bins.isEmpty) return;
    if (bins.length == 1) {
      final v = bins[0].clamp(0.0, 1.0);
      final y = bounds.bottom - v * bounds.height;
      canvas.drawRect(
        Rect.fromLTRB(bounds.left, y, bounds.right, bounds.bottom),
        Paint()..color = fillColor,
      );
      return;
    }

    final pts = <Offset>[];
    final last = bins.length - 1;
    for (var i = 0; i < bins.length; i++) {
      final t = i / last;
      final v = bins[i].clamp(0.0, 1.0);
      pts.add(
        Offset(
          bounds.left + t * bounds.width,
          bounds.bottom - v * bounds.height,
        ),
      );
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final mid = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
      if (i == 0) {
        linePath.lineTo(mid.dx, mid.dy);
      } else {
        linePath.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
      }
    }
    linePath.lineTo(pts.last.dx, pts.last.dy);

    final fillPath = Path.from(linePath)
      ..lineTo(bounds.right, bounds.bottom)
      ..lineTo(bounds.left, bounds.bottom)
      ..close();

    canvas.drawPath(fillPath, Paint()..color = fillColor);
    canvas.drawPath(
      linePath,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter oldDelegate) {
    return oldDelegate.histogram != histogram;
  }
}
