import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../lut/cube_lut.dart';
import '../models/photo_entry.dart';

class PhotoProcessRequest {
  const PhotoProcessRequest({
    required this.sourceBytes,
    required this.recipe,
    required this.lutSize,
    required this.lutData,
    this.embedExifRecipe = true,
    this.maxOutputDimension,
  });

  final Uint8List sourceBytes;
  final PhotoEditRecipe recipe;
  final int lutSize;
  final Float32List lutData;
  final bool embedExifRecipe;
  final int? maxOutputDimension;
}

class PhotoProcessResult {
  const PhotoProcessResult({
    required this.jpegBytes,
    required this.width,
    required this.height,
  });

  final Uint8List jpegBytes;
  final int width;
  final int height;
}

class PhotoProcessor {
  static Future<PhotoProcessResult> processAsync(PhotoProcessRequest request) {
    return compute(_processSync, request);
  }

  static PhotoProcessResult processSync(PhotoProcessRequest request) => _processSync(request);

  static PhotoProcessResult _processSync(PhotoProcessRequest req) {
    var decoded = img.decodeImage(req.sourceBytes);
    if (decoded == null) {
      throw StateError('Failed to decode source image (${req.sourceBytes.length} bytes)');
    }

    // Orient according to EXIF orientation before geometric transforms
    decoded = img.bakeOrientation(decoded);

    if (req.maxOutputDimension != null) {
      final maxSide = math.max(decoded.width, decoded.height);
      if (maxSide > req.maxOutputDimension!) {
        if (decoded.width >= decoded.height) {
          decoded = img.copyResize(decoded, width: req.maxOutputDimension!);
        } else {
          decoded = img.copyResize(decoded, height: req.maxOutputDimension!);
        }
      }
    }

    final recipe = req.recipe;

    // 1. Geometric transforms (quarterTurns, flip, straighten, aspect crop)
    if (recipe.quarterTurns % 4 != 0) {
      decoded = img.copyRotate(decoded, angle: (recipe.quarterTurns % 4) * 90);
    }
    if (recipe.flipHorizontal) {
      decoded = img.flipHorizontal(decoded);
    }
    if (recipe.straightenDegrees.abs() > 0.1) {
      final rad = recipe.straightenDegrees.abs() * math.pi / 180.0;
      decoded = img.copyRotate(decoded, angle: recipe.straightenDegrees);
      // Center-crop slightly to eliminate rotated corner triangles
      final shrink = (1.0 / (math.cos(rad) + math.sin(rad))).clamp(0.75, 1.0);
      final cw = (decoded.width * shrink).round().clamp(1, decoded.width);
      final ch = (decoded.height * shrink).round().clamp(1, decoded.height);
      final cx = (decoded.width - cw) ~/ 2;
      final cy = (decoded.height - ch) ~/ 2;
      decoded = img.copyCrop(decoded, x: cx, y: cy, width: cw, height: ch);
    }

    final targetRatio = _aspectRatioValue(recipe.cropAspectLabel, decoded.width, decoded.height);
    if (targetRatio != null) {
      final currentRatio = decoded.width / decoded.height;
      int cw = decoded.width;
      int ch = decoded.height;
      if (currentRatio > targetRatio) {
        cw = (decoded.height * targetRatio).round().clamp(1, decoded.width);
      } else {
        ch = (decoded.width / targetRatio).round().clamp(1, decoded.height);
      }
      if (cw != decoded.width || ch != decoded.height) {
        decoded = img.copyCrop(
          decoded,
          x: (decoded.width - cw) ~/ 2,
          y: (decoded.height - ch) ~/ 2,
          width: cw,
          height: ch,
        );
      }
    }

    // 2. Pixel-by-pixel color science & 3D LUT trilinear pipeline (matches GLSL shaders!)
    final lut = CubeLut(title: recipe.styleName, size: req.lutSize, data: req.lutData);
    final expMult = math.pow(2.0, recipe.exposure).toDouble();
    final rolledDiv = 1.0 - math.exp(-1.35);

    final w = decoded.width;
    final h = decoded.height;
    final hasHalation = recipe.halation > 0.001;
    Float32List? lumaBuffer;
    if (hasHalation) {
      lumaBuffer = Float32List(w * h);
      var i = 0;
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final p = decoded.getPixel(x, y);
          lumaBuffer[i++] = (0.2126 * p.r + 0.7152 * p.g + 0.0722 * p.b) / 255.0;
        }
      }
    }

    final rng = math.Random(42);
    final grainStep = math.max(1, recipe.grainSize.round());

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = decoded.getPixel(x, y);
        var r = (px.r / 255.0) * expMult;
        var g = (px.g / 255.0) * expMult;
        var b = (px.b / 255.0) * expMult;

        final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        if (recipe.highlights < 0.0) {
          final hm = _smoothstep(0.45, 1.15, lum);
          final mult = 1.0 + (recipe.highlights * 0.48) * hm;
          r *= mult;
          g *= mult;
          b *= mult;
        } else if (recipe.highlights > 0.0) {
          final hm = _smoothstep(0.50, 1.0, lum);
          final boost = recipe.highlights * 0.35 * hm;
          r += r * boost;
          g += g * boost;
          b += b * boost;
        }
        if (recipe.shadows != 0.0) {
          final sm = 1.0 - _smoothstep(0.0, 0.50, lum);
          final lift = recipe.shadows * 0.18 * sm;
          r += lift;
          g += lift;
          b += lift;
        }

        // Soft filmic highlight knee
        r = _rollChannel(r, rolledDiv);
        g = _rollChannel(g, rolledDiv);
        b = _rollChannel(b, rolledDiv);

        // White balance temperature & tint
        r = (r * (1.0 + recipe.temperature * 0.16 + recipe.tint * 0.08)).clamp(0.0, 1.0);
        g = (g * (1.0 - recipe.tint * 0.10)).clamp(0.0, 1.0);
        b = (b * (1.0 - recipe.temperature * 0.16 + recipe.tint * 0.08)).clamp(0.0, 1.0);

        // Contrast S-curve
        r = ((r - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);
        g = ((g - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);
        b = ((b - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);

        // Saturation
        final lumSat = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        r = (lumSat + (r - lumSat) * recipe.saturation).clamp(0.0, 1.0);
        g = (lumSat + (g - lumSat) * recipe.saturation).clamp(0.0, 1.0);
        b = (lumSat + (b - lumSat) * recipe.saturation).clamp(0.0, 1.0);

        // Vibrance
        if (recipe.vibrance.abs() > 0.001) {
          final mx = math.max(r, math.max(g, b));
          final mn = math.min(r, math.min(g, b));
          final vibAmt = 1.0 + recipe.vibrance * (1.0 - (mx - mn));
          final lumV = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          r = (lumV + (r - lumV) * vibAmt).clamp(0.0, 1.0);
          g = (lumV + (g - lumV) * vibAmt).clamp(0.0, 1.0);
          b = (lumV + (b - lumV) * vibAmt).clamp(0.0, 1.0);
        }

        // 3D LUT trilinear lookup + intensity mix
        if (recipe.lutIntensity > 0.001) {
          final (lr, lg, lb) = lut.sample(r, g, b);
          final li = recipe.lutIntensity;
          r = r + (lr - r) * li;
          g = g + (lg - g) * li;
          b = b + (lb - b) * li;
        }

        // Halation warm red bloom
        if (lumaBuffer != null) {
          final dx = math.max(1, (w * 0.004).round());
          final dy = math.max(1, (h * 0.004).round());
          final l1 = lumaBuffer[y * w + math.min(w - 1, x + dx)];
          final l2 = lumaBuffer[y * w + math.max(0, x - dx)];
          final l3 = lumaBuffer[math.min(h - 1, y + dy) * w + x];
          final l4 = lumaBuffer[math.max(0, y - dy) * w + x];
          final hal = (math.max(0.0, l1 - 0.72) +
                  math.max(0.0, l2 - 0.72) +
                  math.max(0.0, l3 - 0.72) +
                  math.max(0.0, l4 - 0.72)) *
              0.25 *
              recipe.halation *
              1.45;
          r = (r + hal).clamp(0.0, 1.0);
          g = (g + hal * 0.26).clamp(0.0, 1.0);
          b = (b + hal * 0.08).clamp(0.0, 1.0);
        }

        // Film Grain
        if (recipe.grainAmount > 0.001) {
          final gx = x ~/ grainStep;
          final gy = y ~/ grainStep;
          final n = _deterministicGrain(gx, gy, rng);
          final lumG = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final midWeight = 1.0 - math.pow((lumG * 2.0 - 1.0).abs(), 1.4) * 0.45;
          final delta = n * recipe.grainAmount * 0.14 * midWeight;
          r = (r + delta).clamp(0.0, 1.0);
          g = (g + delta).clamp(0.0, 1.0);
          b = (b + delta).clamp(0.0, 1.0);
        }

        // Optical Vignette
        if (recipe.vignette > 0.001) {
          final u = (x / w) - 0.5;
          final v = (y / h) - 0.5;
          final dist = u * u + v * v;
          final vig = 1.0 - _smoothstep(0.14, 0.62, dist) * (recipe.vignette * 0.65);
          r *= vig;
          g *= vig;
          b *= vig;
        }

        decoded.setPixelRgb(
          x,
          y,
          (r.clamp(0.0, 1.0) * 255.0).round(),
          (g.clamp(0.0, 1.0) * 255.0).round(),
          (b.clamp(0.0, 1.0) * 255.0).round(),
        );
      }
    }

    if (req.embedExifRecipe) {
      decoded.exif.exifIfd.userComment = recipe.toExifTag();
      decoded.exif.imageIfd.imageDescription = 'Shot on Kinetik Camera (${recipe.styleName})';
    }

    final encoded = Uint8List.fromList(img.encodeJpg(decoded, quality: 95));
    return PhotoProcessResult(
      jpegBytes: encoded,
      width: decoded.width,
      height: decoded.height,
    );
  }

  static double _rollChannel(double c, double rolledDiv) {
    final clamped = c.clamp(0.0, 4.0);
    final rolled = (1.0 - math.exp(-clamped * 1.35)) / rolledDiv;
    final t = _smoothstep(0.65, 1.4, clamped);
    final base = clamped.clamp(0.0, 1.0);
    return (base + (rolled - base) * t).clamp(0.0, 1.0);
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _deterministicGrain(int gx, int gy, math.Random _) {
    var h = (gx * 374761393 + gy * 668265263) ^ 0x5bf03635;
    h = (h ^ (h >> 13)) * 1274126177;
    final u1 = ((h & 0xFFFF) / 65535.0);
    final u2 = (((h >> 16) & 0xFFFF) / 65535.0);
    return (u1 + u2 - 1.0);
  }

  static double? _aspectRatioValue(String label, int curW, int curH) {
    final isLandscape = curW >= curH;
    double orient(double r) => isLandscape ? r : 1.0 / r;
    return switch (label) {
      '4:3' => orient(4.0 / 3.0),
      '3:2' => orient(3.0 / 2.0),
      '16:9' => orient(16.0 / 9.0),
      '1:1' => 1.0,
      '65:24' => orient(65.0 / 24.0),
      _ => null,
    };
  }
}
