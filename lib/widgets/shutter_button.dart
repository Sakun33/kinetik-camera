import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';

/// Coin-sized machined 3D shutter release button with concentric lathe rings,
/// physical press travel animation, long-press burst progress halo, and smooth
/// morph into a glowing crimson Video REC stop square when recording.
class TactileShutterButton extends StatefulWidget {
  const TactileShutterButton({
    super.key,
    required this.onPressed,
    this.onLongPressStart,
    this.onLongPressEnd,
    this.isVideoMode = false,
    this.isRecording = false,
    this.isCapturing = false,
    this.burstCount = 0,
    this.burstProgress,
    this.colorway,
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.size = 76.0,
  });

  final VoidCallback onPressed;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;
  final bool isVideoMode;
  final bool isRecording;
  final bool isCapturing;
  final int burstCount;
  final double? burstProgress;
  final CameraColorway? colorway;
  final double lightX;
  final double lightY;
  final double size;

  @override
  State<TactileShutterButton> createState() => _TactileShutterButtonState();
}

class _TactileShutterButtonState extends State<TactileShutterButton>
    with TickerProviderStateMixin {
  late final AnimationController _pressController;
  late final AnimationController _recMorphController;
  late final AnimationController _burstHaloController;
  bool _isBursting = false;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 70),
      reverseDuration: const Duration(milliseconds: 145),
    );
    _recMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: widget.isRecording ? 1.0 : 0.0,
    );
    _burstHaloController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void didUpdateWidget(covariant TactileShutterButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRecording != oldWidget.isRecording) {
      if (widget.isRecording) {
        _recMorphController.forward();
      } else {
        _recMorphController.reverse();
      }
    }
  }

  @override
  void dispose() {
    _pressController.dispose();
    _recMorphController.dispose();
    _burstHaloController.dispose();
    super.dispose();
  }

  void _pressDown() {
    _pressController.forward();
  }

  void _pressRelease() {
    _pressController.reverse();
  }

  void _startBurst() {
    if (widget.isVideoMode || widget.isRecording) return;
    setState(() {
      _isBursting = true;
    });
    _burstHaloController.repeat();
    widget.onLongPressStart?.call();
  }

  void _endBurst() {
    if (_isBursting) {
      _burstHaloController.stop();
      _burstHaloController.reset();
      setState(() {
        _isBursting = false;
      });
      widget.onLongPressEnd?.call();
    }
    _pressRelease();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.colorway?.accentColor ?? const Color(0xFFFF5A1F);
    final dial = widget.colorway?.dialColor ?? const Color(0xFF393D45);
    final bezel = widget.colorway?.bezelColor ?? const Color(0xFF101114);
    final lx = widget.lightX.clamp(-1.0, 1.0);
    final ly = widget.lightY.clamp(-1.0, 1.0);
    final btnSize = widget.size;

    return Semantics(
      button: true,
      label: widget.isVideoMode
          ? (widget.isRecording ? 'Stop Video Recording' : 'Start Video Recording')
          : 'Shutter Release',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _pressDown(),
        onTapUp: (_) => _pressRelease(),
        onTapCancel: _pressRelease,
        onTap: widget.onPressed,
        onLongPressStart: (_) {
          _pressDown();
          _startBurst();
        },
        onLongPressEnd: (_) => _endBurst(),
        onLongPressCancel: _endBurst,
        child: SizedBox(
          width: btnSize,
          height: btnSize,
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _pressController,
              _recMorphController,
              _burstHaloController,
            ]),
            builder: (context, _) {
              final press = Curves.easeOutCubic.transform(_pressController.value);
              final recMorph =
                  Curves.easeInOutCubic.transform(_recMorphController.value);
              final haloSweep = _isBursting
                  ? (widget.burstProgress ?? _burstHaloController.value)
                  : (widget.burstProgress ?? 0.0);

              return CustomPaint(
                painter: _ShutterPainter(
                  press: press,
                  recMorph: recMorph,
                  isVideoMode: widget.isVideoMode,
                  isRecording: widget.isRecording,
                  isCapturing: widget.isCapturing,
                  isBursting: _isBursting || (widget.burstProgress ?? 0.0) > 0,
                  burstSweep: haloSweep,
                  accentColor: accent,
                  dialColor: dial,
                  bezelColor: bezel,
                  lightX: lx,
                  lightY: ly,
                ),
                child: widget.burstCount > 0
                    ? Align(
                        alignment: Alignment.topRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(6),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x88000000),
                                blurRadius: 3,
                              ),
                            ],
                          ),
                          child: Text(
                            '${widget.burstCount}',
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              inherit: false,
                              color: Color(0xFF101114),
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      )
                    : null,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ShutterPainter extends CustomPainter {
  const _ShutterPainter({
    required this.press,
    required this.recMorph,
    required this.isVideoMode,
    required this.isRecording,
    required this.isCapturing,
    required this.isBursting,
    required this.burstSweep,
    required this.accentColor,
    required this.dialColor,
    required this.bezelColor,
    required this.lightX,
    required this.lightY,
  });

  final double press;
  final double recMorph;
  final bool isVideoMode;
  final bool isRecording;
  final bool isCapturing;
  final bool isBursting;
  final double burstSweep;
  final Color accentColor;
  final Color dialColor;
  final Color bezelColor;
  final double lightX;
  final double lightY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final center = Offset(size.width * 0.5, size.height * 0.5);
    final outerR = size.shortestSide * 0.47;

    // 1. Outer recessed collar well
    canvas.drawCircle(
      center + Offset(-lightX * 1.5, -lightY * 2.0 + 2.0),
      outerR,
      Paint()
        ..color = const Color(0xAA000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    final collarRect = Rect.fromCircle(center: center, radius: outerR);
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(lightX, lightY),
          end: Alignment(-lightX, -lightY),
          colors: [
            Color.lerp(bezelColor, const Color(0xFFFFFFFF), 0.20)!,
            bezelColor,
            const Color(0xFF060708),
          ],
        ).createShader(collarRect),
    );

    // 2. Machined outer threaded ring
    final ringR = outerR * 0.90;
    canvas.drawCircle(
      center,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..shader = SweepGradient(
          colors: [
            Color.lerp(dialColor, const Color(0xFFFFFFFF), 0.35)!,
            Color.lerp(dialColor, const Color(0xFF000000), 0.40)!,
            Color.lerp(dialColor, const Color(0xFFFFFFFF), 0.30)!,
            Color.lerp(dialColor, const Color(0xFF000000), 0.45)!,
            Color.lerp(dialColor, const Color(0xFFFFFFFF), 0.35)!,
          ],
        ).createShader(collarRect),
    );

    // 3. Long-press burst progress halo OR Video REC crimson halo
    if (isBursting) {
      final haloRect = Rect.fromCircle(center: center, radius: outerR * 0.94);
      canvas.drawArc(
        haloRect,
        -math.pi * 0.5,
        math.pi * 2.0 * burstSweep.clamp(0.08, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2
          ..strokeCap = StrokeCap.round
          ..color = accentColor,
      );
      canvas.drawArc(
        haloRect,
        -math.pi * 0.5,
        math.pi * 2.0 * burstSweep.clamp(0.08, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6.0
          ..strokeCap = StrokeCap.round
          ..color = accentColor.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    if (recMorph > 0.01) {
      const crimson = Color(0xFFFF2D3A);
      canvas.drawCircle(
        center,
        outerR * 0.94,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..color = crimson.withValues(alpha: 0.75 * recMorph)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // 4. Inner coin-sized shutter plunger with press travel animation
    final travelY = press * 2.4;
    final plungerScale = 1.0 - press * 0.07;
    final plungerR = outerR * 0.76 * plungerScale;
    final plungerCenter = center + Offset(0, travelY);
    final plungerRect = Rect.fromCircle(center: plungerCenter, radius: plungerR);

    // Plunger drop shadow inside collar
    canvas.drawCircle(
      plungerCenter + Offset(0, (1.0 - press) * 2.5),
      plungerR,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, 0.65 - press * 0.25)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4.0 - press * 1.8),
    );

    // Brushed metallic coin base with anisotropic sweep gradient
    final metalLight = Color.lerp(dialColor, const Color(0xFFFFFFFF), 0.42)!;
    final metalMid = Color.lerp(dialColor, const Color(0xFFE4E6EA), 0.25)!;
    final metalDark = Color.lerp(dialColor, const Color(0xFF000000), 0.35)!;

    canvas.drawCircle(
      plungerCenter,
      plungerR,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(math.atan2(lightY, lightX)),
          colors: [
            metalLight,
            metalMid,
            metalDark,
            metalLight,
            metalDark,
            metalLight,
          ],
        ).createShader(plungerRect),
    );

    // Concentric lathe-turned micro grooves
    for (var f = 0.92; f >= 0.48; f -= 0.09) {
      final isBright = ((f * 100).round() % 2) == 0;
      canvas.drawCircle(
        plungerCenter,
        plungerR * f,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.75
          ..color = isBright
              ? const Color(0x28FFFFFF)
              : const Color(0x36000000),
      );
    }

    // Plunger chamfer bevel rim
    canvas.drawCircle(
      plungerCenter,
      plungerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment(lightX, lightY),
          end: Alignment(-lightX, -lightY),
          colors: const [Color(0x77FFFFFF), Color(0x44000000)],
        ).createShader(plungerRect),
    );

    // 5. Soft-release jewel / Video REC stop square morph
    const recCrimson = Color(0xFFFF2D3A);
    final baseJewelColor = isVideoMode || recMorph > 0.01
        ? Color.lerp(accentColor, recCrimson, isVideoMode ? 1.0 : recMorph)!
        : (isCapturing
            ? Color.lerp(accentColor, const Color(0xFFFFFFFF), 0.4)!
            : accentColor);

    final jewelHalfSize = plungerR * (0.56 - 0.14 * recMorph);
    final jewelRadius = jewelHalfSize * (1.0 - recMorph) + 5.5 * recMorph;
    final jewelRect = Rect.fromCenter(
      center: plungerCenter,
      width: jewelHalfSize * 2,
      height: jewelHalfSize * 2,
    );
    final jewelRRect = RRect.fromRectAndRadius(
      jewelRect,
      Radius.circular(jewelRadius),
    );

    if (isVideoMode || recMorph > 0.01) {
      // Glowing crimson tally bloom
      canvas.drawRRect(
        jewelRRect,
        Paint()
          ..color = recCrimson.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    canvas.drawRRect(
      jewelRRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(lightX, lightY),
          end: Alignment(-lightX, -lightY),
          colors: [
            Color.lerp(baseJewelColor, const Color(0xFFFFFFFF), 0.25)!,
            baseJewelColor,
            Color.lerp(baseJewelColor, const Color(0xFF000000), 0.28)!,
          ],
        ).createShader(jewelRect),
    );

    // Concave dimple specular highlight inside jewel
    canvas.drawRRect(
      jewelRRect.deflate(1.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0x48FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _ShutterPainter oldDelegate) {
    return oldDelegate.press != press ||
        oldDelegate.recMorph != recMorph ||
        oldDelegate.isVideoMode != isVideoMode ||
        oldDelegate.isRecording != isRecording ||
        oldDelegate.isCapturing != isCapturing ||
        oldDelegate.isBursting != isBursting ||
        oldDelegate.burstSweep != burstSweep ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.dialColor != dialColor ||
        oldDelegate.bezelColor != bezelColor ||
        oldDelegate.lightX != lightX ||
        oldDelegate.lightY != lightY;
  }
}
