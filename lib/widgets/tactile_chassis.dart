import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import '../core/models/colorway.dart';

/// Studio-grade 3D beveled camera chassis housing with tilt-reactive rim
/// highlights, material-specific surface textures ([ChassisMaterial]),
/// corner Torx screw heads, engraved nameplate, and optional die-cut stickers.
class TactileChassis extends StatelessWidget {
  const TactileChassis({
    super.key,
    required this.colorway,
    required this.child,
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.stickers = const <CameraSticker>[],
    this.borderRadius = 26.0,
    this.padding = EdgeInsets.zero,
    this.showTopPlate = true,
    this.showCornerScrews = true,
    this.showNameplate = true,
    this.nameplateText = 'KINETIK-1',
    this.topPlateFraction = 0.14,
    this.onStickerTap,
  });

  final CameraColorway colorway;
  final Widget child;
  final double lightX;
  final double lightY;
  final List<CameraSticker> stickers;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool showTopPlate;
  final bool showCornerScrews;
  final bool showNameplate;
  final String nameplateText;
  final double topPlateFraction;
  final ValueChanged<CameraSticker>? onStickerTap;

  @override
  Widget build(BuildContext context) {
    final lx = lightX.clamp(-1.0, 1.0);
    final ly = lightY.clamp(-1.0, 1.0);
    final shadowOffset = Offset(-lx * 8.0, -ly * 10.0 + 4.0);
    final radius = BorderRadius.circular(borderRadius);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: const Color(0x99000000),
            blurRadius: 24,
            spreadRadius: 1,
            offset: shadowOffset,
          ),
          BoxShadow(
            color: const Color(0x40000000),
            blurRadius: 8,
            offset: Offset(-lx * 3.0, -ly * 3.0 + 1.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasRoomForBadges =
                constraints.maxWidth >= 140 && constraints.maxHeight >= 90;

            return Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _ChassisPainter(
                      colorway: colorway,
                      lightX: lx,
                      lightY: ly,
                      borderRadius: borderRadius,
                      showTopPlate: showTopPlate,
                      showCornerScrews: showCornerScrews,
                      topPlateFraction: topPlateFraction,
                    ),
                  ),
                ),
                Padding(
                  padding: padding,
                  child: child,
                ),
                if (showNameplate && hasRoomForBadges)
                  Positioned(
                    top: 6,
                    left: 34,
                    right: 34,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _EngravedNameplate(
                            label: nameplateText,
                            colorway: colorway,
                            lightY: ly,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (stickers.isNotEmpty && hasRoomForBadges)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 8,
                    child: IgnorePointer(
                      ignoring: onStickerTap == null,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.max(0.0, constraints.maxWidth - 32),
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            physics: const NeverScrollableScrollPhysics(),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < stickers.length; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: _StickerBadge(
                                      sticker: stickers[i],
                                      index: i,
                                      onTap: onStickerTap == null
                                          ? null
                                          : () => onStickerTap!(stickers[i]),
                                    ),
                                  ),
                              ],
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
      ),
    );
  }
}

class _EngravedNameplate extends StatelessWidget {
  const _EngravedNameplate({
    required this.label,
    required this.colorway,
    required this.lightY,
  });

  final String label;
  final CameraColorway colorway;
  final double lightY;

  @override
  Widget build(BuildContext context) {
    final isTopLight = colorway.topPlateColor.computeLuminance() > 0.45;
    final inkColor = isTopLight
        ? const Color(0x991C1D20)
        : const Color(0x99EAECEF);
    final highlightColor = isTopLight
        ? const Color(0x88FFFFFF)
        : const Color(0x33FFFFFF);
    final shadowColor = isTopLight
        ? const Color(0x33000000)
        : const Color(0xBB000000);
    final ySign = lightY <= 0 ? 1.0 : -1.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colorway.accentColor,
            boxShadow: [
              BoxShadow(
                color: colorway.accentColor.withValues(alpha: 0.55),
                blurRadius: 4,
              ),
            ],
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            inherit: false,
            color: inkColor,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 2.2,
            shadows: [
              Shadow(
                color: shadowColor,
                offset: Offset(0, -0.7 * ySign),
              ),
              Shadow(
                color: highlightColor,
                offset: Offset(0, 0.8 * ySign),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StickerBadge extends StatelessWidget {
  const _StickerBadge({
    required this.sticker,
    required this.index,
    this.onTap,
  });

  final CameraSticker sticker;
  final int index;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const tilts = [-0.07, 0.06, -0.04, 0.08, -0.05];
    final angle = tilts[index % tilts.length];
    final isWhiteTint = sticker.tint.computeLuminance() > 0.82;

    final badge = Transform.rotate(
      angle: angle,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
        decoration: BoxDecoration(
          color: isWhiteTint ? const Color(0xFF1A1B1E) : sticker.tint,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: const Color(0xFFF6F4EE),
            width: 1.2,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 4,
              offset: Offset(0.5, 1.5),
            ),
          ],
        ),
        child: Text(
          sticker.glyph,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            inherit: false,
            color: isWhiteTint
                ? const Color(0xFFF6F4EE)
                : (sticker.tint.computeLuminance() > 0.55
                    ? const Color(0xFF141517)
                    : const Color(0xFFFAF9F6)),
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );

    if (onTap == null) return badge;
    return GestureDetector(onTap: onTap, child: badge);
  }
}

class _ChassisPainter extends CustomPainter {
  const _ChassisPainter({
    required this.colorway,
    required this.lightX,
    required this.lightY,
    required this.borderRadius,
    required this.showTopPlate,
    required this.showCornerScrews,
    required this.topPlateFraction,
  });

  final CameraColorway colorway;
  final double lightX;
  final double lightY;
  final double borderRadius;
  final bool showTopPlate;
  final bool showCornerScrews;
  final double topPlateFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));
    canvas.save();
    canvas.clipRRect(rrect);

    // 1. Base chassis surface with directional tilt lighting
    final lightAlign = Alignment(lightX, lightY);
    final oppAlign = Alignment(-lightX, -lightY);
    final bodyBase = colorway.bodyColor;
    final bodyLit = Color.lerp(bodyBase, const Color(0xFFFFFFFF), 0.08)!;
    final bodyShade = Color.lerp(bodyBase, const Color(0xFF000000), 0.16)!;

    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: lightAlign,
        end: oppAlign,
        colors: [bodyLit, bodyBase, bodyShade],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, bodyPaint);

    // 2. Top plate machined deck (split rangefinder top deck)
    final double seamY;
    if (showTopPlate && size.height >= 72) {
      seamY = (size.height * topPlateFraction).clamp(24.0, 96.0);
      final topRect = Rect.fromLTWH(0, 0, size.width, seamY);
      final topBase = colorway.topPlateColor;
      final topLit = Color.lerp(topBase, const Color(0xFFFFFFFF), 0.12)!;
      final topShade = Color.lerp(topBase, const Color(0xFF000000), 0.12)!;
      canvas.drawRect(
        topRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(lightX, -1.0),
            end: Alignment(-lightX, 1.0),
            colors: [topLit, topBase, topShade],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(topRect),
      );
    } else {
      seamY = 0.0;
    }

    // 3. Material texture layer
    _paintMaterialTexture(canvas, size, seamY);

    // 4. Machined chamfer seam between top plate and grip body
    if (seamY > 0.0) {
      canvas.drawLine(
        Offset(0, seamY),
        Offset(size.width, seamY),
        Paint()
          ..color = const Color(0x70000000)
          ..strokeWidth = 1.1,
      );
      canvas.drawLine(
        Offset(0, seamY + 1.1),
        Offset(size.width, seamY + 1.1),
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, colorway.isLightBody ? 0.55 : 0.16)
          ..strokeWidth = 0.9,
      );
    }

    // 5. Tilt-reactive inner bevel & rim catchlights
    _paintBevelRim(canvas, rect, rrect);

    // 6. Corner Torx security screws
    if (showCornerScrews && size.shortestSide >= 90) {
      final inset = math.min(15.0, size.shortestSide * 0.08);
      final screwR = math.min(4.8, size.shortestSide * 0.025).clamp(3.2, 4.8);
      final corners = [
        Offset(inset, inset),
        Offset(size.width - inset, inset),
        Offset(inset, size.height - inset),
        Offset(size.width - inset, size.height - inset),
      ];
      for (final c in corners) {
        _paintTorxScrew(canvas, c, screwR);
      }
    }

    canvas.restore();
  }

  void _paintMaterialTexture(Canvas canvas, Size size, double seamY) {
    final rect = Offset.zero & size;
    switch (colorway.material) {
      case ChassisMaterial.matteAnodized:
        // Fine bead-blasted anodized micro-grain + soft satin radial bloom
        final glowCenter = Offset(
          size.width * (0.5 + lightX * 0.35),
          size.height * (0.5 + lightY * 0.35),
        );
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: Alignment(lightX * 0.65, lightY * 0.65),
              radius: 0.9,
              colors: const [Color(0x16FFFFFF), Color(0x00FFFFFF)],
            ).createShader(rect),
        );
        final dotLight = Paint()
          ..color = Color.fromRGBO(255, 255, 255, colorway.isLightBody ? 0.12 : 0.045);
        final dotDark = Paint()
          ..color = const Color(0x0B000000);
        const step = 7.0;
        final cols = (size.width / step).ceil();
        final rows = (size.height / step).ceil();
        // Deterministic spatial hash grain (bounded iteration for performance)
        final stride = (cols * rows > 3500) ? 2 : 1;
        for (var r = 0; r < rows; r += stride) {
          for (var c = 0; c < cols; c += stride) {
            final h = ((c * 73856093) ^ (r * 19349663)) & 0xFF;
            if (h < 52) {
              final dx = (c + (h & 7) / 8.0) * step;
              final dy = (r + ((h >> 3) & 7) / 8.0) * step;
              canvas.drawCircle(
                Offset(dx, dy),
                0.65,
                (h & 1) == 0 ? dotLight : dotDark,
              );
            }
          }
        }
        // Subtle glow near light source center
        canvas.drawCircle(
          glowCenter,
          size.shortestSide * 0.32,
          Paint()
            ..shader = RadialGradient(
              colors: const [Color(0x0CFFFFFF), Color(0x00FFFFFF)],
            ).createShader(
              Rect.fromCircle(center: glowCenter, radius: size.shortestSide * 0.32),
            ),
        );

      case ChassisMaterial.brushedMetal:
        // Directional horizontal machined hairline streaks + anisotropic sheen
        final bandPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment(lightX - 0.8, lightY - 0.4),
            end: Alignment(lightX + 0.8, lightY + 0.4),
            colors: const [
              Color(0x00FFFFFF),
              Color(0x28FFFFFF),
              Color(0x08FFFFFF),
              Color(0x1CFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: const [0.0, 0.32, 0.5, 0.68, 1.0],
          ).createShader(rect);
        canvas.drawRect(rect, bandPaint);

        final lineLight = Paint()
          ..color = const Color(0x0DFFFFFF)
          ..strokeWidth = 0.65;
        final lineDark = Paint()
          ..color = const Color(0x0C000000)
          ..strokeWidth = 0.65;
        for (var y = 2.0; y < size.height; y += 3.0) {
          final h = (y.toInt() * 2654435761) & 0xFF;
          if (h < 120) {
            final p = (h & 1) == 0 ? lineLight : lineDark;
            final xStart = ((h * 13) % 40).toDouble();
            canvas.drawLine(Offset(xStart, y), Offset(size.width, y), p);
          }
        }

      case ChassisMaterial.softCeramic:
        // Porcelain subsurface scatter sheen + silky clearcoat bloom
        canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: Alignment(lightX * 0.55, lightY * 0.55),
              radius: 1.05,
              colors: const [
                Color(0x2EFFFFFF),
                Color(0x0CFFFFFF),
                Color(0x12000000),
              ],
              stops: const [0.0, 0.55, 1.0],
            ).createShader(rect),
        );
        // Subtle ceramic edge specular band
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            rect.deflate(3.5),
            Radius.circular(math.max(4, borderRadius - 3.5)),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = const Color(0x22FFFFFF),
        );

      case ChassisMaterial.translucentPoly:
        // Smoked translucent polymer revealing faint internal structural ribs & traces
        final ribPaint = Paint()
          ..color = const Color(0x12FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;
        final tracePaint = Paint()
          ..color = colorway.accentColor.withValues(alpha: 0.08)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        final gridStep = 26.0;
        for (var x = gridStep; x < size.width; x += gridStep) {
          canvas.drawLine(
            Offset(x, seamY + 8),
            Offset(x, size.height - 12),
            Paint()
              ..color = const Color(0x0B000000)
              ..strokeWidth = 2.2,
          );
          canvas.drawLine(
            Offset(x + 1, seamY + 8),
            Offset(x + 1, size.height - 12),
            ribPaint,
          );
        }
        // Subtle internal PCB geometry
        final pcbRect = Rect.fromLTWH(
          size.width * 0.14,
          math.max(seamY + 14, size.height * 0.25),
          size.width * 0.72,
          size.height * 0.48,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(pcbRect, const Radius.circular(8)),
          ribPaint,
        );
        canvas.drawLine(
          Offset(pcbRect.left + 12, pcbRect.top + 14),
          Offset(pcbRect.center.dx, pcbRect.top + 14),
          tracePaint,
        );
        canvas.drawLine(
          Offset(pcbRect.center.dx, pcbRect.top + 14),
          Offset(pcbRect.center.dx + 16, pcbRect.top + 30),
          tracePaint,
        );
        // Glossy polymer specular diagonal sweep
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment(lightX - 0.5, lightY - 0.7),
              end: Alignment(-lightX + 0.5, -lightY + 0.7),
              colors: const [
                Color(0x26FFFFFF),
                Color(0x00FFFFFF),
                Color(0x1A000000),
              ],
            ).createShader(rect),
        );

      case ChassisMaterial.leatherette:
        // Tactile rangefinder vulcanite/leatherette pebble grain below top plate
        final startY = seamY > 0 ? seamY + 2.0 : 0.0;
        final gripRect = Rect.fromLTWH(0, startY, size.width, size.height - startY);
        canvas.save();
        canvas.clipRect(gripRect);
        const cell = 8.0;
        final cols = (size.width / cell).ceil() + 1;
        final rows = ((size.height - startY) / cell).ceil() + 1;
        final bumpDark = Paint()..color = const Color(0x28000000);
        final bumpLight = Paint()
          ..color = Color.fromRGBO(255, 255, 255, colorway.isLightBody ? 0.16 : 0.08);
        final hlOff = Offset(lightX * 0.9, lightY * 0.9);

        for (var r = 0; r < rows; r++) {
          final rowOffset = (r.isOdd) ? cell * 0.5 : 0.0;
          for (var c = 0; c < cols; c++) {
            final h = ((c * 374761393) ^ (r * 668265263)) & 0xFF;
            final jx = ((h & 0xF) - 7.5) * 0.15;
            final jy = (((h >> 4) & 0xF) - 7.5) * 0.15;
            final cx = c * cell + rowOffset + jx;
            final cy = startY + r * cell + jy;
            final rad = 2.1 + (h & 3) * 0.35;
            canvas.drawCircle(Offset(cx - hlOff.dx, cy - hlOff.dy), rad, bumpDark);
            canvas.drawCircle(Offset(cx + hlOff.dx * 0.6, cy + hlOff.dy * 0.6), rad * 0.85, bumpLight);
          }
        }
        canvas.restore();
    }
  }

  void _paintBevelRim(Canvas canvas, Rect rect, RRect rrect) {
    final rimStart = Alignment(lightX, lightY);
    final rimEnd = Alignment(-lightX, -lightY);

    // Outer bright chamfer highlight
    canvas.drawRRect(
      rrect.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..shader = LinearGradient(
          begin: rimStart,
          end: rimEnd,
          colors: [
            Color.fromRGBO(255, 255, 255, colorway.isLightBody ? 0.72 : 0.36),
            const Color(0x0EFFFFFF),
            const Color(0x66000000),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    // Secondary inner recessed chamfer step
    canvas.drawRRect(
      rrect.deflate(2.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..shader = LinearGradient(
          begin: rimStart,
          end: rimEnd,
          colors: const [
            Color(0x20000000),
            Color(0x00000000),
            Color(0x18FFFFFF),
          ],
        ).createShader(rect),
    );
  }

  void _paintTorxScrew(Canvas canvas, Offset center, double radius) {
    // Countersunk screw well
    canvas.drawCircle(
      center,
      radius + 1.2,
      Paint()..color = const Color(0x66000000),
    );

    // Brushed metallic screw cap
    final capRect = Rect.fromCircle(center: center, radius: radius);
    final metalBase = Color.lerp(colorway.dialColor, const Color(0xFF9EA4AE), 0.35)!;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(lightX, lightY),
          end: Alignment(-lightX, -lightY),
          colors: [
            Color.lerp(metalBase, const Color(0xFFFFFFFF), 0.45)!,
            metalBase,
            Color.lerp(metalBase, const Color(0xFF000000), 0.45)!,
          ],
        ).createShader(capRect),
    );

    // 6-lobed Torx star spline cavity
    final path = Path();
    const lobes = 6;
    for (var i = 0; i < lobes * 2; i++) {
      final angle = (i * math.pi) / lobes;
      final r = i.isEven ? radius * 0.56 : radius * 0.28;
      final pt = Offset(
        center.dx + math.cos(angle) * r,
        center.dy + math.sin(angle) * r,
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0xCC111215));

    // Specular rim catchlight on screw edge
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = const Color(0x44FFFFFF),
    );
  }

  @override
  bool shouldRepaint(covariant _ChassisPainter oldDelegate) {
    return oldDelegate.colorway.id != colorway.id ||
        oldDelegate.colorway.material != colorway.material ||
        oldDelegate.colorway.bodyColorValue != colorway.bodyColorValue ||
        oldDelegate.colorway.topPlateColorValue != colorway.topPlateColorValue ||
        oldDelegate.colorway.accentColorValue != colorway.accentColorValue ||
        oldDelegate.lightX != lightX ||
        oldDelegate.lightY != lightY ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.showTopPlate != showTopPlate ||
        oldDelegate.showCornerScrews != showCornerScrews ||
        oldDelegate.topPlateFraction != topPlateFraction;
  }
}
