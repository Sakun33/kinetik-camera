import 'dart:math' as math;
import 'dart:typed_data';
import 'cube_lut.dart';

typedef _ColorTransform = (double, double, double) Function(double r, double g, double b);

class BuiltinLuts {
  static final Map<String, CubeLut> _cache = {};

  static CubeLut getByKey(String key) {
    return _cache.putIfAbsent(key, () => _buildLut(key));
  }

  static CubeLut _buildLut(String key) {
    return switch (key) {
      'zero' => CubeLut.identity(title: 'Zero'),
      'kinetik_cine' => _generate('Kinetik Cine', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final shadowMix = (1.0 - _smoothstep(0.05, 0.55, l));
          final hiMix = _smoothstep(0.45, 0.95, l);
          var nr = _sCurve(r, 0.18) - 0.045 * shadowMix + 0.075 * hiMix;
          var ng = _sCurve(g, 0.15) + 0.015 * shadowMix + 0.025 * hiMix;
          var nb = _sCurve(b, 0.16) + 0.075 * shadowMix - 0.065 * hiMix;
          // Lifted cinematic blacks + subtle golden warmth
          nr = nr * 0.94 + 0.032;
          ng = ng * 0.94 + 0.030;
          nb = nb * 0.94 + 0.038;
          return _sat(nr, ng, nb, 1.06);
        }),
      'portra_400' => _generate('Portra 400', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final warm = _smoothstep(0.20, 0.85, l);
          var nr = math.pow(r.clamp(0.0, 1.0), 0.94).toDouble() + 0.032 * warm + 0.015;
          var ng = math.pow(g.clamp(0.0, 1.0), 0.96).toDouble() + 0.014 * warm + 0.014;
          var nb = math.pow(b.clamp(0.0, 1.0), 1.02).toDouble() - 0.024 * warm + 0.022;
          // Creamy highlight rolloff
          nr = nr * 0.94 + 0.024;
          ng = ng * 0.95 + 0.020;
          nb = nb * 0.94 + 0.024;
          return _sat(nr, ng, nb, 0.92);
        }),
      'kodachrome_64' => _generate('Koda 64', (r, g, b) {
          var nr = _sCurve(r, 0.32);
          var ng = _sCurve(g, 0.28);
          var nb = _sCurve(b, 0.30);
          // Rich crimson reds & warm yellow-amber bias
          final redBoost = math.max(0.0, r - math.max(g, b));
          nr += redBoost * 0.12 + 0.022;
          ng += 0.008;
          nb -= 0.025;
          return _sat(nr * 0.97, ng * 0.97, nb * 0.96, 1.14);
        }),
      'classic_chrome' => _generate('Chrome', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final shadow = 1.0 - _smoothstep(0.0, 0.45, l);
          var nr = _sCurve(r, 0.24) - 0.018 * shadow;
          var ng = _sCurve(g, 0.22) + 0.008 * shadow;
          var nb = _sCurve(b, 0.22) + 0.026 * shadow;
          // Muted documentary palette with crisp blues
          final (sr, sg, sb) = _sat(nr, ng, nb, 0.78);
          return (sr * 0.96 + 0.016, sg * 0.97 + 0.016, sb * 0.98 + 0.022);
        }),
      'tokyo_mono' => _generate('Tokyo Mono', (r, g, b) {
          // Red/orange filter panchromatic weighting for dramatic skies & crisp skin
          final mono = 0.34 * r + 0.56 * g + 0.10 * b;
          final cr = _sCurve(mono, 0.44);
          return (cr * 0.98 + 0.008, cr * 0.98 + 0.008, cr * 0.99 + 0.012);
        }),
      'agbr_expired' => _generate('AgBr Expired', (r, g, b) {
          final mono = 0.26 * r + 0.60 * g + 0.14 * b;
          final soft = _sCurve(mono, 0.18);
          // Selenium-aged warm silver tint with deep matte blacks
          final base = soft * 0.86 + 0.055;
          return (base + 0.014, base + 0.006, base - 0.012);
        }),
      'cinestill_800t' => _generate('800T Night', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final shadow = 1.0 - _smoothstep(0.05, 0.60, l);
          final hi = _smoothstep(0.60, 1.0, l);
          // Cool tungsten balance with cyan-teal midtones & glowing highlights
          var nr = _sCurve(r, 0.20) - 0.075 * shadow + 0.080 * hi;
          var ng = _sCurve(g, 0.18) + 0.025 * shadow + 0.015 * hi;
          var nb = _sCurve(b, 0.18) + 0.105 * shadow - 0.030 * hi;
          return _sat(nr * 0.95 + 0.02, ng * 0.96 + 0.02, nb * 0.98 + 0.035, 1.05);
        }),
      'deakins' => _generate('Deakins', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          final mid = 1.0 - (2.0 * l - 1.0).abs();
          var nr = _sCurve(r, 0.20) + 0.038 * mid + 0.015;
          var ng = _sCurve(g, 0.20) + 0.018 * mid + 0.012;
          var nb = _sCurve(b, 0.20) - 0.030 * mid + 0.018;
          return _sat(nr * 0.94 + 0.02, ng * 0.94 + 0.02, nb * 0.94 + 0.02, 0.84);
        }),
      'altman_70s' => _generate('Altman 70s', (r, g, b) {
          final l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
          // Lifted faded Kodak 5247 shadow floor & warm ochre highlights
          var nr = r * 0.86 + 0.068 + 0.045 * l;
          var ng = g * 0.85 + 0.055 + 0.022 * l;
          var nb = b * 0.80 + 0.048 - 0.032 * l;
          return _sat(nr, ng, nb, 0.86);
        }),
      'velvia_50' => _generate('Velvia 50', (r, g, b) {
          var nr = _sCurve(r, 0.34);
          var ng = _sCurve(g, 0.36);
          var nb = _sCurve(b, 0.34);
          return _sat(nr, ng + 0.012, nb + 0.010, 1.28);
        }),
      'lomo_cross' => _generate('Cross XPro', (r, g, b) {
          final nr = _sCurve(r, 0.26) * 0.92 + 0.025 + 0.045 * b;
          final ng = _sCurve(g, 0.32) * 0.95 + 0.025;
          final nb = math.pow(b.clamp(0.0, 1.0), 0.85).toDouble() * 0.86 + 0.065;
          return _sat(nr, ng, nb, 1.12);
        }),
      _ => CubeLut.identity(title: key),
    };
  }

  static CubeLut _generate(String title, _ColorTransform fn) {
    const size = 33;
    const denom = 32.0;
    final data = Float32List(size * size * size * 3);
    var idx = 0;
    for (var b = 0; b < size; b++) {
      final fb = b / denom;
      for (var g = 0; g < size; g++) {
        final fg = g / denom;
        for (var r = 0; r < size; r++) {
          final fr = r / denom;
          final (or, og, ob) = fn(fr, fg, fb);
          data[idx++] = or.clamp(0.0, 1.0);
          data[idx++] = og.clamp(0.0, 1.0);
          data[idx++] = ob.clamp(0.0, 1.0);
        }
      }
    }
    return CubeLut(title: title, size: size, data: data);
  }

  static double _smoothstep(double edge0, double edge1, double x) {
    final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _sCurve(double x, double strength) {
    final cx = x.clamp(0.0, 1.0);
    final smooth = cx * cx * (3.0 - 2.0 * cx);
    return cx + (smooth - cx) * strength;
  }

  static (double, double, double) _sat(double r, double g, double b, double s) {
    final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return (
      (y + (r - y) * s).clamp(0.0, 1.0),
      (y + (g - y) * s).clamp(0.0, 1.0),
      (y + (b - y) * s).clamp(0.0, 1.0),
    );
  }
}
