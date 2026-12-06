import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../models/shooting_state.dart';

class SyntheticCaptureInput {
  const SyntheticCaptureInput({
    required this.width,
    required this.height,
    required this.zoomFactor,
    required this.focusNormalized,
    required this.evOffset,
    required this.kelvin,
    required this.lensRole,
    required this.macroEnabled,
  });

  final int width;
  final int height;
  final double zoomFactor;
  final double focusNormalized;
  final double evOffset;
  final int kelvin;
  final String lensRole;
  final bool macroEnabled;
}

/// Renders an interactive, physically-responsive procedural viewfinder scene
/// when running on Web, Desktop, or Emulators without a physical camera sensor.
class SyntheticSensor {
  static Future<ui.Image> renderPreviewFrame({
    required int width,
    required int height,
    required double timeSeconds,
    required double zoomFactor,
    required double focusNormalized,
    required bool macroEnabled,
    required String lensRole,
  }) async {
    final pixels = _generateSceneRgba(
      width: width,
      height: height,
      timeSeconds: timeSeconds,
      zoomFactor: zoomFactor,
      focusNormalized: focusNormalized,
      macroEnabled: macroEnabled,
      lensRole: lensRole,
    );
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  static Future<Uint8List> captureJpegAsync(SyntheticCaptureInput input) {
    return compute(_renderCaptureJpegSync, input);
  }

  static Uint8List _renderCaptureJpegSync(SyntheticCaptureInput input) {
    final rgba = _generateSceneRgba(
      width: input.width,
      height: input.height,
      timeSeconds: 1.5,
      zoomFactor: input.zoomFactor,
      focusNormalized: input.focusNormalized,
      macroEnabled: input.macroEnabled,
      lensRole: input.lensRole,
      evOffset: input.evOffset,
    );
    final image = img.Image.fromBytes(
      width: input.width,
      height: input.height,
      bytes: rgba.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    return Uint8List.fromList(img.encodeJpg(image, quality: 94));
  }

  static LiveHistogram computeHistogramFromRgba(Uint8List rgba, int width, int height) {
    final lumaBins = List<int>.filled(32, 0);
    final rBins = List<int>.filled(32, 0);
    final gBins = List<int>.filled(32, 0);
    final bBins = List<int>.filled(32, 0);
    var samples = 0;
    var hi = 0;
    var lo = 0;

    for (var i = 0; i < rgba.length; i += 16) {
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      final lum = ((r * 54 + g * 183 + b * 19) >> 8).clamp(0, 255);
      lumaBins[(lum * 31) ~/ 255]++;
      rBins[(r * 31) ~/ 255]++;
      gBins[(g * 31) ~/ 255]++;
      bBins[(b * 31) ~/ 255]++;
      if (lum >= 247) hi++;
      if (lum <= 8) lo++;
      samples++;
    }
    if (samples == 0) return LiveHistogram.empty;

    List<double> norm(List<int> bins) {
      final mx = bins.reduce(math.max).clamp(1, 1 << 30);
      return bins.map((v) => v / mx).toList();
    }

    return LiveHistogram(
      luma: norm(lumaBins),
      red: norm(rBins),
      green: norm(gBins),
      blue: norm(bBins),
      highlightClipPct: hi / samples,
      shadowClipPct: lo / samples,
    );
  }

  static Uint8List _generateSceneRgba({
    required int width,
    required int height,
    required double timeSeconds,
    required double zoomFactor,
    required double focusNormalized,
    required bool macroEnabled,
    required String lensRole,
    double evOffset = 0.0,
  }) {
    final out = Uint8List(width * height * 4);
    final zoomScale = (lensRole == 'ultraWide' ? 0.65 : (lensRole == 'telephoto' ? 2.1 : 1.0)) * zoomFactor;
    final expMult = math.pow(2.0, evOffset).toDouble();
    // Simulate plane of sharp focus: 0.65 is crispest on mid-ground lighthouse & palms, <0.3 is crisp on macro foreground
    final targetFocus = macroEnabled ? 0.16 : 0.68;
    final blurAmt = (focusNormalized - targetFocus).abs();

    var ptr = 0;
    for (var y = 0; y < height; y++) {
      final v = y / height;
      for (var x = 0; x < width; x++) {
        final u = x / width;
        // Apply lens zoom around center
        final zu = (u - 0.5) / math.max(0.45, zoomScale) + 0.5;
        final zv = (v - 0.5) / math.max(0.45, zoomScale) + 0.5;

        // Golden-hour coastal dusk gradient sky
        var r = 0.0;
        var g = 0.0;
        var b = 0.0;

        if (zv < 0.64) {
          final skyT = (zv / 0.64).clamp(0.0, 1.0);
          r = 0.12 + skyT * 0.78;
          g = 0.20 + skyT * 0.34;
          b = 0.44 + (1.0 - skyT) * 0.30 - skyT * 0.12;
        } else {
          // Ocean water with shimmering sun reflection
          final seaT = ((zv - 0.64) / 0.36).clamp(0.0, 1.0);
          final ripple = math.sin(zu * 48.0 + zv * 90.0 - timeSeconds * 2.2) * 0.5 + 0.5;
          r = 0.07 + seaT * 0.05 + ripple * 0.08;
          g = 0.16 + (1.0 - seaT) * 0.10 + ripple * 0.06;
          b = 0.25 + (1.0 - seaT) * 0.14;
        }

        // Glowing setting sun orb near (0.64, 0.50)
        final dxSun = (zu - 0.64) * 1.1;
        final dySun = (zv - 0.50) * (height / width);
        final sunDist = math.sqrt(dxSun * dxSun + dySun * dySun);
        final sunGlow = math.exp(-sunDist * 7.5);
        r += sunGlow * 0.92;
        g += sunGlow * 0.56;
        b += sunGlow * 0.22;
        if (sunDist < 0.095) {
          final core = (1.0 - sunDist / 0.095).clamp(0.0, 1.0);
          r += core * 0.65;
          g += core * 0.60;
          b += core * 0.45;
        }

        // Coastal mountain silhouettes
        final ridge1 = 0.56 + 0.055 * math.sin(zu * 5.2 + 0.8) + 0.025 * math.cos(zu * 13.0);
        if (zv >= ridge1 && zv < 0.64) {
          r = 0.14;
          g = 0.12;
          b = 0.20;
        }

        // Crisp architectural tower & windows on left-third (0.28) for Focus Peaking edge contrast!
        if (zv >= 0.32 && zv < 0.66 && (zu - 0.29).abs() < 0.055) {
          final edge = ((zu - 0.29).abs() / 0.055);
          // Slight bokeh softening when out of focus
          final wallShade = edge < 0.82 ? 0.88 - edge * 0.35 : 0.22;
          r = wallShade;
          g = wallShade * 0.94;
          b = wallShade * 0.88;
          // Dark vertical window slits for crisp focus peaking edges
          if ((zv > 0.38 && zv < 0.44 || zv > 0.48 && zv < 0.54) && (zu - 0.29).abs() < 0.015) {
            r = 0.12;
            g = 0.14;
            b = 0.20;
          }
        }
        // Beacon lamp on tower top
        final dBeacon = math.sqrt(math.pow(zu - 0.29, 2) + math.pow((zv - 0.31) * (height / width), 2));
        if (dBeacon < 0.025) {
          final glow = 1.0 - dBeacon / 0.025;
          r += glow * 1.2;
          g += glow * 0.55;
          b += glow * 0.20;
        }

        // Macro foreground botanical leaf cluster (sharp when focusNormalized < 0.25!)
        if (lensRole == 'front') {
          // Warm studio portrait silhouette in front camera mode
          final dHead = math.sqrt(math.pow(u - 0.5, 2) + math.pow((v - 0.42) * (height / width), 2));
          if (dHead < 0.18) {
            r = 0.85;
            g = 0.68;
            b = 0.58;
          }
        } else {
          final leafX = zu - 0.78;
          final leafY = zv - 0.78;
          if (leafX.abs() < 0.22 && leafY.abs() < 0.22) {
            final rib = math.sin((leafX + leafY) * 90.0).abs();
            final detail = (1.0 - blurAmt * 2.2).clamp(0.15, 1.0);
            if (leafX * leafX + leafY * leafY < 0.036) {
              r = 0.12 + rib * 0.16 * detail;
              g = 0.32 + rib * 0.30 * detail;
              b = 0.15 + rib * 0.10 * detail;
            }
          }
        }

        // Focus softening approximation when pulled away from subject
        if (blurAmt > 0.18) {
          final haze = ((blurAmt - 0.18) * 0.42).clamp(0.0, 0.38);
          r = r * (1.0 - haze) + 0.32 * haze;
          g = g * (1.0 - haze) + 0.28 * haze;
          b = b * (1.0 - haze) + 0.30 * haze;
        }

        out[ptr++] = ((r * expMult).clamp(0.0, 1.0) * 255.0).round();
        out[ptr++] = ((g * expMult).clamp(0.0, 1.0) * 255.0).round();
        out[ptr++] = ((b * expMult).clamp(0.0, 1.0) * 255.0).round();
        out[ptr++] = 255;
      }
    }
    return out;
  }
}
