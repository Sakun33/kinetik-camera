import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';

/// 3D recessed mechanical toggle / rocker switch supporting 2..4 discrete stops
/// (e.g., Flash `OFF/AUTO/ON/TORCH`, Exposure `A/M/Tv/Sv`, `PHOTO/VIDEO`)
/// with sliding machined carriage, tilt-reactive highlights, and optional tally LED.
class TactileToggleSwitch extends StatelessWidget {
  const TactileToggleSwitch({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.colorway,
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.showTallyLed = false,
    this.tallyLedActive = false,
    this.tallyLedColor,
    this.compact = false,
    this.height,
    this.activeLabelColor,
  }) : assert(labels.length >= 2 && labels.length <= 4,
            'TactileToggleSwitch supports 2 to 4 stops');

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final CameraColorway? colorway;
  final double lightX;
  final double lightY;
  final bool showTallyLed;
  final bool tallyLedActive;
  final Color? tallyLedColor;
  final bool compact;
  final double? height;
  final Color? activeLabelColor;

  @override
  Widget build(BuildContext context) {
    final count = labels.length.clamp(2, 4);
    final safeIndex = selectedIndex.clamp(0, count - 1);
    final lx = lightX.clamp(-1.0, 1.0);
    final ly = lightY.clamp(-1.0, 1.0);

    final bezel = colorway?.bezelColor ?? const Color(0xFF101114);
    final dial = colorway?.dialColor ?? const Color(0xFF393D45);
    final accent = colorway?.accentColor ?? const Color(0xFFFF5A1F);
    final activeText = activeLabelColor ??
        (dial.computeLuminance() > 0.55
            ? const Color(0xFF121316)
            : const Color(0xFFFAF9F7));
    final inactiveText = const Color(0x99C7CBD1);
    final ledColor = tallyLedColor ?? const Color(0xFFFF3B30);

    final trackHeight = height ?? (compact ? 30.0 : 36.0);

    return SizedBox(
      height: trackHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final ledReserve = showTallyLed ? 18.0 : 0.0;
          final totalW = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : (count * (compact ? 42.0 : 54.0) + ledReserve);
          final switchW = math.max(48.0, totalW - ledReserve);
          final cellW = (switchW - 6.0) / count;
          final alignX =
              count == 1 ? 0.0 : -1.0 + (2.0 * safeIndex / (count - 1));

          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: switchW,
                height: trackHeight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (details) {
                    final localX = details.localPosition.dx - 3.0;
                    final idx = (localX / cellW).floor().clamp(0, count - 1);
                    if (idx != safeIndex) {
                      onChanged(idx);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: bezel,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0x28FFFFFF),
                        width: 0.8,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0xAA000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        // Subtle recessed detent dividers
                        Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: Center(
                                  child: Container(
                                    width: 3,
                                    height: 3,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: i == safeIndex
                                          ? const Color(0x00000000)
                                          : const Color(0x33FFFFFF),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        // Sliding machined rocker carriage
                        AnimatedAlign(
                          duration: const Duration(milliseconds: 165),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(alignX, 0),
                          child: FractionallySizedBox(
                            widthFactor: 1.0 / count,
                            heightFactor: 1.0,
                            child: CustomPaint(
                              painter: _RockerCarriagePainter(
                                baseColor: dial,
                                accentColor: accent,
                                lightX: lx,
                                lightY: ly,
                              ),
                            ),
                          ),
                        ),
                        // Interactive stop labels
                        Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => onChanged(i),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    child: Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          labels[i],
                                          maxLines: 1,
                                          softWrap: false,
                                          style: TextStyle(
                                            inherit: false,
                                            color: i == safeIndex
                                                ? activeText
                                                : inactiveText,
                                            fontSize: compact ? 9.5 : 10.5,
                                            fontWeight: i == safeIndex
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            letterSpacing: 0.7,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (showTallyLed) ...[
                const SizedBox(width: 6),
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF0A0B0D),
                    border: Border.all(
                      color: const Color(0x33FFFFFF),
                      width: 0.8,
                    ),
                  ),
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 6.5,
                      height: 6.5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tallyLedActive
                            ? ledColor
                            : Color.lerp(ledColor, const Color(0xFF141517), 0.78),
                        boxShadow: tallyLedActive
                            ? [
                                BoxShadow(
                                  color: ledColor.withValues(alpha: 0.85),
                                  blurRadius: 7,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RockerCarriagePainter extends CustomPainter {
  const _RockerCarriagePainter({
    required this.baseColor,
    required this.accentColor,
    required this.lightX,
    required this.lightY,
  });

  final Color baseColor;
  final Color accentColor;
  final double lightX;
  final double lightY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(7));

    final lit = Color.lerp(baseColor, const Color(0xFFFFFFFF), 0.22)!;
    final dark = Color.lerp(baseColor, const Color(0xFF000000), 0.24)!;

    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(lightX, lightY - 0.5),
          end: Alignment(-lightX, -lightY + 0.5),
          colors: [lit, baseColor, dark],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(rect),
    );

    // Subtle machined grip grooves on sides of the carriage
    final groovePaint = Paint()
      ..color = const Color(0x28000000)
      ..strokeWidth = 0.8;
    for (final dx in [4.0, 6.2]) {
      if (size.width > 24) {
        canvas.drawLine(
          Offset(dx, 5),
          Offset(dx, size.height - 5),
          groovePaint,
        );
        canvas.drawLine(
          Offset(size.width - dx, 5),
          Offset(size.width - dx, size.height - 5),
          groovePaint,
        );
      }
    }

    // Top accent micro-pip
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(size.width * 0.5, 2.5),
          width: math.min(12.0, size.width * 0.28),
          height: 2.0,
        ),
        const Radius.circular(1),
      ),
      Paint()..color = accentColor,
    );

    // Specular rim catchlight
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0x40FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _RockerCarriagePainter oldDelegate) {
    return oldDelegate.baseColor != baseColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.lightX != lightX ||
        oldDelegate.lightY != lightY;
  }
}

/// Tactile cylindrical mechanical lens counter window displaying lens labels
/// (`0.5x`, `1x`, `3x`, `FRONT`) with tap-to-cycle and vertical drum drag.
class LensCounterDial extends StatefulWidget {
  const LensCounterDial({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.subtitles,
    this.colorway,
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.width = 66.0,
    this.height = 42.0,
  }) : assert(labels.length > 0);

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<String>? subtitles;
  final CameraColorway? colorway;
  final double lightX;
  final double lightY;
  final double width;
  final double height;

  @override
  State<LensCounterDial> createState() => _LensCounterDialState();
}

class _LensCounterDialState extends State<LensCounterDial> {
  double _dragAccum = 0.0;

  void _cycleNext() {
    final len = widget.labels.length;
    if (len <= 1) return;
    final next = (widget.selectedIndex + 1) % len;
    widget.onSelected(next);
  }

  void _stepBy(int delta) {
    final len = widget.labels.length;
    if (len <= 1 || delta == 0) return;
    final next = ((widget.selectedIndex + delta) % len + len) % len;
    widget.onSelected(next);
  }

  @override
  Widget build(BuildContext context) {
    final len = widget.labels.length;
    final idx = widget.selectedIndex.clamp(0, len - 1);
    final prevIdx = ((idx - 1) % len + len) % len;
    final nextIdx = (idx + 1) % len;

    final bezel = widget.colorway?.bezelColor ?? const Color(0xFF101114);
    final accent = widget.colorway?.accentColor ?? const Color(0xFFFF5A1F);
    final lx = widget.lightX.clamp(-1.0, 1.0);
    final ly = widget.lightY.clamp(-1.0, 1.0);

    final currentLabel = widget.labels[idx];
    final currentSub = (widget.subtitles != null && idx < widget.subtitles!.length)
        ? widget.subtitles![idx]
        : null;

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _cycleNext,
        onVerticalDragStart: (_) => _dragAccum = 0.0,
        onVerticalDragUpdate: (details) {
          _dragAccum += details.delta.dy;
          const stepPx = 14.0;
          if (_dragAccum.abs() >= stepPx) {
            final steps = (_dragAccum / stepPx).truncate();
            _dragAccum -= steps * stepPx;
            // Dragging upward (-dy) advances to next lens (+1)
            _stepBy(-steps);
          }
        },
        child: Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            color: bezel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0x38FFFFFF),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0x99000000),
                blurRadius: 6,
                offset: Offset(-lx * 1.5, -ly * 1.5 + 1.0),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7.5),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Cylindrical drum shading background
                CustomPaint(
                  painter: _CounterDrumPainter(
                    accentColor: accent,
                    lightX: lx,
                    lightY: ly,
                  ),
                ),
                // Ghosted adjacent mechanical turret labels + active center readout
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (len > 1)
                      Flexible(
                        flex: 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.labels[prevIdx],
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              inherit: false,
                              color: Color(0x45D0D4DC),
                              fontSize: 7.0,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    Flexible(
                      flex: 5,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 140),
                        switchInCurve: Curves.easeOutCubic,
                        child: FittedBox(
                          key: ValueKey<String>(currentLabel),
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  currentLabel,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    inherit: false,
                                    color: Color(0xFFF8F8FA),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                if (currentSub != null) ...[
                                  const SizedBox(width: 2),
                                  Text(
                                    currentSub,
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      inherit: false,
                                      color: accent,
                                      fontSize: 7.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (len > 1)
                      Flexible(
                        flex: 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.labels[nextIdx],
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              inherit: false,
                              color: Color(0x45D0D4DC),
                              fontSize: 7.0,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                // Left accent indicator triangle
                Positioned(
                  left: 1.5,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: Container(
                      width: 3,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CounterDrumPainter extends CustomPainter {
  const _CounterDrumPainter({
    required this.accentColor,
    required this.lightX,
    required this.lightY,
  });

  final Color accentColor;
  final double lightX;
  final double lightY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;

    // Drum curvature vertical gradient
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF060708),
            Color(0xFF1D2025),
            Color(0xFF272B32),
            Color(0xFF1D2025),
            Color(0xFF060708),
          ],
          stops: [0.0, 0.25, 0.50, 0.75, 1.0],
        ).createShader(rect),
    );

    // Subtle glass window reflection streak reactive to lightX/lightY
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(lightX - 0.6, lightY - 0.6),
          end: Alignment(-lightX + 0.6, -lightY + 0.6),
          colors: const [
            Color(0x1EFFFFFF),
            Color(0x00FFFFFF),
            Color(0x0DFFFFFF),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    // Subtle top/bottom aperture shadow
    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0x88000000),
    );
  }

  @override
  bool shouldRepaint(covariant _CounterDrumPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor ||
        oldDelegate.lightX != lightX ||
        oldDelegate.lightY != lightY;
  }
}
