import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinetik_camera/core/lut/builtin_luts.dart';
import 'package:kinetik_camera/core/lut/cube_lut.dart';
import 'package:kinetik_camera/core/lut/cube_lut_parser.dart';

void main() {
  group('CubeLut', () {
    test('identity returns exact identity (r, g, b) across sample points', () {
      final lut = CubeLut.identity();
      expect(lut.title, 'Identity');
      expect(lut.size, 33);
      expect(lut.data.length, 33 * 33 * 33 * 3);

      const samples = [
        (0.0, 0.0, 0.0),
        (1.0, 1.0, 1.0),
        (1.0, 0.0, 0.0),
        (0.0, 1.0, 0.0),
        (0.0, 0.0, 1.0),
        (0.5, 0.5, 0.5),
        (0.123, 0.456, 0.789),
        (0.875, 0.25, 0.625),
        (0.05, 0.92, 0.37),
      ];

      for (final (r, g, b) in samples) {
        final (or, og, ob) = lut.sample(r, g, b);
        expect(or, closeTo(r, 1e-6));
        expect(og, closeTo(g, 1e-6));
        expect(ob, closeTo(b, 1e-6));
      }

      // Clamping behavior for out-of-range coordinates
      final (cr, cg, cb) = lut.sample(-0.25, 1.5, 0.4);
      expect(cr, closeTo(0.0, 1e-6));
      expect(cg, closeTo(1.0, 1e-6));
      expect(cb, closeTo(0.4, 1e-6));
    });

    test('trilinear interpolation accuracy on a synthetic 2^3 LUT', () {
      // 8 corners ordered as ((b * 2 + g) * 2 + r) * 3
      final corners = <(double, double, double)>[
        (0.05, 0.10, 0.15), // (0,0,0)
        (0.85, 0.20, 0.10), // (1,0,0)
        (0.10, 0.90, 0.25), // (0,1,0)
        (0.75, 0.80, 0.30), // (1,1,0)
        (0.20, 0.15, 0.95), // (0,0,1)
        (0.90, 0.35, 0.70), // (1,0,1)
        (0.15, 0.85, 0.80), // (0,1,1)
        (0.95, 0.90, 0.85), // (1,1,1)
      ];
      final data = Float32List(2 * 2 * 2 * 3);
      for (var i = 0; i < corners.length; i++) {
        data[i * 3] = corners[i].$1;
        data[i * 3 + 1] = corners[i].$2;
        data[i * 3 + 2] = corners[i].$3;
      }

      final lut = CubeLut(title: 'Synthetic 2x2x2', size: 2, data: data);

      // Exact corner retrieval
      for (var bi = 0; bi <= 1; bi++) {
        for (var gi = 0; gi <= 1; gi++) {
          for (var ri = 0; ri <= 1; ri++) {
            final idx = (bi * 2 + gi) * 2 + ri;
            final (or, og, ob) = lut.sample(ri.toDouble(), gi.toDouble(), bi.toDouble());
            expect(or, closeTo(corners[idx].$1, 1e-6));
            expect(og, closeTo(corners[idx].$2, 1e-6));
            expect(ob, closeTo(corners[idx].$3, 1e-6));
          }
        }
      }

      // Analytical trilinear check at interior points
      (double, double, double) expectedTrilinear(double r, double g, double b) {
        var er = 0.0;
        var eg = 0.0;
        var eb = 0.0;
        for (var bi = 0; bi <= 1; bi++) {
          final wb = bi == 0 ? (1.0 - b) : b;
          for (var gi = 0; gi <= 1; gi++) {
            final wg = gi == 0 ? (1.0 - g) : g;
            for (var ri = 0; ri <= 1; ri++) {
              final wr = ri == 0 ? (1.0 - r) : r;
              final w = wr * wg * wb;
              final idx = (bi * 2 + gi) * 2 + ri;
              er += w * corners[idx].$1;
              eg += w * corners[idx].$2;
              eb += w * corners[idx].$3;
            }
          }
        }
        return (er, eg, eb);
      }

      for (final (r, g, b) in const [
        (0.5, 0.5, 0.5),
        (0.25, 0.5, 0.75),
        (0.8, 0.1, 0.3),
        (0.15, 0.85, 0.6),
      ]) {
        final (ar, ag, ab) = lut.sample(r, g, b);
        final (er, eg, eb) = expectedTrilinear(r, g, b);
        expect(ar, closeTo(er, 1e-6));
        expect(ag, closeTo(eg, 1e-6));
        expect(ab, closeTo(eb, 1e-6));
      }
    });

    test('trilinear interpolation accuracy on a synthetic 17^3 affine LUT', () {
      const size = 17;
      final data = Float32List(size * size * size * 3);
      (double, double, double) affine(double r, double g, double b) => (
            0.08 + 0.65 * r + 0.12 * g + 0.05 * b,
            0.10 + 0.08 * r + 0.60 * g + 0.10 * b,
            0.05 + 0.06 * r + 0.10 * g + 0.72 * b,
          );

      var idx = 0;
      for (var b = 0; b < size; b++) {
        final fb = b / (size - 1);
        for (var g = 0; g < size; g++) {
          final fg = g / (size - 1);
          for (var r = 0; r < size; r++) {
            final fr = r / (size - 1);
            final (or, og, ob) = affine(fr, fg, fb);
            data[idx++] = or;
            data[idx++] = og;
            data[idx++] = ob;
          }
        }
      }

      final lut = CubeLut(title: 'Affine 17', size: size, data: data);
      for (final (r, g, b) in const [
        (0.0, 0.0, 0.0),
        (0.17, 0.43, 0.79),
        (0.5, 0.5, 0.5),
        (0.91, 0.24, 0.66),
        (1.0, 1.0, 1.0),
      ]) {
        final (ar, ag, ab) = lut.sample(r, g, b);
        final (er, eg, eb) = affine(r, g, b);
        expect(ar, closeTo(er, 1e-5));
        expect(ag, closeTo(eg, 1e-5));
        expect(ab, closeTo(eb, 1e-5));
      }
    });

    test('toCubeString round-trip preserves values within 1e-5', () {
      final original = BuiltinLuts.getByKey('kinetik_cine');
      final cubeText = original.toCubeString();
      expect(cubeText, contains('TITLE "Kinetik Cine"'));
      expect(cubeText, contains('LUT_3D_SIZE 33'));

      final parsed = CubeLutParser.parse(cubeText, resampleTo33: false);
      expect(parsed.title, original.title);
      expect(parsed.size, original.size);
      expect(parsed.data.length, original.data.length);

      var maxDiff = 0.0;
      for (var i = 0; i < original.data.length; i++) {
        final diff = (parsed.data[i] - original.data[i]).abs();
        if (diff > maxDiff) maxDiff = diff;
      }
      expect(maxDiff, lessThan(1e-5));
    });

    test('toStripRgba8 produces 1089 * 33 * 4 bytes with alpha 255', () {
      final lut = BuiltinLuts.getByKey('portra_400');
      final bytes = lut.toStripRgba8();

      expect(bytes.length, 1089 * 33 * 4);
      for (var i = 3; i < bytes.length; i += 4) {
        expect(bytes[i], 255);
      }

      // Verify layout: px = b * size + r, py = g
      const width = 33 * 33;
      for (final (r, g, b) in const [
        (0, 0, 0),
        (32, 32, 32),
        (10, 20, 5),
        (16, 16, 16),
      ]) {
        final srcIdx = ((b * 33 + g) * 33 + r) * 3;
        final px = b * 33 + r;
        final py = g;
        final dstIdx = (py * width + px) * 4;
        expect(bytes[dstIdx], (lut.data[srcIdx].clamp(0.0, 1.0) * 255.0).round());
        expect(bytes[dstIdx + 1], (lut.data[srcIdx + 1].clamp(0.0, 1.0) * 255.0).round());
        expect(bytes[dstIdx + 2], (lut.data[srcIdx + 2].clamp(0.0, 1.0) * 255.0).round());
        expect(bytes[dstIdx + 3], 255);
      }
    });
  });

  group('CubeLutParser', () {
    String buildCubeString({
      required int size,
      String title = 'Test Cube',
      List<double> domainMin = const [0.0, 0.0, 0.0],
      List<double> domainMax = const [1.0, 1.0, 1.0],
      bool includeMetadata = true,
      (double, double, double) Function(double r, double g, double b)? transform,
    }) {
      final fn = transform ?? (r, g, b) => (r, g, b);
      final buf = StringBuffer();
      if (includeMetadata) {
        buf
          ..writeln('# Header comment')
          ..writeln('')
          ..writeln('TITLE "$title" # inline comment')
          ..writeln('')
          ..writeln('# Size declaration')
          ..writeln('LUT_3D_SIZE $size')
          ..writeln('DOMAIN_MIN ${domainMin[0]} ${domainMin[1]} ${domainMin[2]}')
          ..writeln('DOMAIN_MAX ${domainMax[0]} ${domainMax[1]} ${domainMax[2]}')
          ..writeln('');
      }
      final denom = (size - 1).toDouble();
      for (var b = 0; b < size; b++) {
        final fb = b / denom;
        for (var g = 0; g < size; g++) {
          final fg = g / denom;
          for (var r = 0; r < size; r++) {
            final fr = r / denom;
            final (nr, ng, nb) = fn(fr, fg, fb);
            final vr = domainMin[0] + nr * (domainMax[0] - domainMin[0]);
            final vg = domainMin[1] + ng * (domainMax[1] - domainMin[1]);
            final vb = domainMin[2] + nb * (domainMax[2] - domainMin[2]);
            if (r == 0 && g == 0 && b == 0) {
              buf.writeln('${vr.toStringAsFixed(6)} ${vg.toStringAsFixed(6)} ${vb.toStringAsFixed(6)} # origin');
            } else {
              buf.writeln('${vr.toStringAsFixed(6)} ${vg.toStringAsFixed(6)} ${vb.toStringAsFixed(6)}');
            }
          }
          if (g % 8 == 0) buf.writeln(''); // extra blank lines inside data
        }
      }
      return buf.toString();
    }

    test('parses valid 17-point .cube with comments, DOMAIN_MIN/MAX, blank lines and resamples 17^3 -> 33^3 accurately', () {
      (double, double, double) customTransform(double r, double g, double b) => (
            (0.05 + 0.70 * r + 0.15 * g).clamp(0.0, 1.0),
            (0.10 + 0.65 * g + 0.10 * b).clamp(0.0, 1.0),
            (0.08 + 0.75 * b + 0.05 * r).clamp(0.0, 1.0),
          );

      final raw17 = buildCubeString(
        size: 17,
        title: 'Warm Cinema 17',
        domainMin: const [0.1, 0.2, 0.05],
        domainMax: const [0.9, 0.8, 0.95],
        transform: customTransform,
      );

      final lut17 = CubeLutParser.parse(raw17, resampleTo33: false);
      expect(lut17.title, 'Warm Cinema 17');
      expect(lut17.size, 17);

      final lut33 = CubeLutParser.parse(raw17);
      expect(lut33.title, 'Warm Cinema 17');
      expect(lut33.size, 33);
      expect(lut33.data.length, 33 * 33 * 33 * 3);

      for (final (r, g, b) in const [
        (0.0, 0.0, 0.0),
        (0.25, 0.5, 0.75),
        (0.5, 0.5, 0.5),
        (0.83, 0.19, 0.61),
        (1.0, 1.0, 1.0),
      ]) {
        final (r17, g17, b17) = lut17.sample(r, g, b);
        final (r33, g33, b33) = lut33.sample(r, g, b);
        final (er, eg, eb) = customTransform(r, g, b);

        expect(r33, closeTo(r17, 1e-3));
        expect(g33, closeTo(g17, 1e-3));
        expect(b33, closeTo(b17, 1e-3));

        expect(r33, closeTo(er, 1e-3));
        expect(g33, closeTo(eg, 1e-3));
        expect(b33, closeTo(eb, 1e-3));
      }
    });

    test('parses valid 33-point .cube string with CRLF, comments, DOMAIN_MIN/MAX, and blank lines', () {
      (double, double, double) curve(double r, double g, double b) => (
            math.pow(r, 0.9).toDouble(),
            g * 0.95 + 0.02,
            math.pow(b, 1.1).toDouble(),
          );

      final raw33 = buildCubeString(
        size: 33,
        title: 'Studio 33',
        domainMin: const [-0.1, 0.0, 0.05],
        domainMax: const [1.1, 1.0, 0.95],
        transform: curve,
      ).replaceAll('\n', '\r\n');

      final lut = CubeLutParser.parse(raw33);
      expect(lut.title, 'Studio 33');
      expect(lut.size, 33);
      expect(lut.data.length, 33 * 33 * 33 * 3);

      for (final (r, g, b) in const [
        (0.0, 0.0, 0.0),
        (0.5, 0.5, 0.5),
        (0.25, 0.75, 0.4),
        (1.0, 1.0, 1.0),
      ]) {
        final (ar, ag, ab) = lut.sample(r, g, b);
        final (er, eg, eb) = curve(r, g, b);
        expect(ar, closeTo(er, 1e-3));
        expect(ag, closeTo(eg, 1e-3));
        expect(ab, closeTo(eb, 1e-3));
      }
    });

    test('infers 17^3 size when LUT_3D_SIZE header is omitted', () {
      final raw = buildCubeString(size: 17, includeMetadata: false);
      final lut = CubeLutParser.parse(raw, fallbackTitle: 'Inferred LUT');
      expect(lut.title, 'Inferred LUT');
      expect(lut.size, 33);
      final (r, g, b) = lut.sample(0.4, 0.6, 0.8);
      expect(r, closeTo(0.4, 1e-4));
      expect(g, closeTo(0.6, 1e-4));
      expect(b, closeTo(0.8, 1e-4));
    });

    test('throws CubeLutParseException on 1D and malformed .cube inputs', () {
      const oneDLut = '''
TITLE "1D Curve"
LUT_1D_SIZE 17
0.0 0.0 0.0
1.0 1.0 1.0
''';
      expect(() => CubeLutParser.parse(oneDLut), throwsA(isA<CubeLutParseException>()));

      const missingSizeArg = '''
TITLE "Broken"
LUT_3D_SIZE
0.0 0.0 0.0
''';
      expect(() => CubeLutParser.parse(missingSizeArg), throwsA(isA<CubeLutParseException>()));

      const invalidSizeLow = '''
LUT_3D_SIZE 1
0.0 0.0 0.0
''';
      expect(() => CubeLutParser.parse(invalidSizeLow), throwsA(isA<CubeLutParseException>()));

      const invalidSizeHigh = '''
LUT_3D_SIZE 256
0.0 0.0 0.0
''';
      expect(() => CubeLutParser.parse(invalidSizeHigh), throwsA(isA<CubeLutParseException>()));

      const truncatedData = '''
TITLE "Truncated"
LUT_3D_SIZE 17
0.0 0.0 0.0
0.5 0.5 0.5
1.0 1.0 1.0
''';
      expect(() => CubeLutParser.parse(truncatedData), throwsA(isA<CubeLutParseException>()));

      const garbage = '''
# Just comments and invalid rows
not valid float triplets
1.0 2.0
''';
      expect(() => CubeLutParser.parse(garbage), throwsA(isA<CubeLutParseException>()));
      expect(() => CubeLutParser.parse(''), throwsA(isA<CubeLutParseException>()));
    });
  });

  group('BuiltinLuts', () {
    const all12Keys = [
      'zero',
      'kinetik_cine',
      'portra_400',
      'kodachrome_64',
      'classic_chrome',
      'tokyo_mono',
      'agbr_expired',
      'cinestill_800t',
      'deakins',
      'altman_70s',
      'velvia_50',
      'lomo_cross',
    ];

    test('all 12 BuiltinLuts keys produce valid [0,1] RGB values', () {
      expect(all12Keys.length, 12);

      for (final key in all12Keys) {
        final lut = BuiltinLuts.getByKey(key);
        expect(lut.size, 33, reason: 'LUT $key should have size 33');
        expect(lut.data.length, 33 * 33 * 33 * 3);

        for (var i = 0; i < lut.data.length; i++) {
          final v = lut.data[i];
          expect(v.isFinite, isTrue, reason: 'LUT $key has non-finite value at $i');
          expect(v, inInclusiveRange(0.0, 1.0), reason: 'LUT $key out of [0,1] at $i');
        }

        for (final (r, g, b) in const [
          (0.0, 0.0, 0.0),
          (0.25, 0.5, 0.75),
          (0.5, 0.4, 0.3),
          (0.9, 0.8, 0.7),
          (1.0, 1.0, 1.0),
        ]) {
          final (or, og, ob) = lut.sample(r, g, b);
          expect(or, inInclusiveRange(0.0, 1.0));
          expect(og, inInclusiveRange(0.0, 1.0));
          expect(ob, inInclusiveRange(0.0, 1.0));
        }
      }
    });

    test('non-zero LUTs noticeably transform midtone colors differently from zero', () {
      final zero = BuiltinLuts.getByKey('zero');
      const midtoneSamples = [
        (0.25, 0.30, 0.35),
        (0.50, 0.40, 0.30),
        (0.35, 0.55, 0.65),
        (0.65, 0.50, 0.42),
        (0.72, 0.58, 0.45),
      ];

      // Zero LUT returns exact midtones
      for (final (r, g, b) in midtoneSamples) {
        final (zr, zg, zb) = zero.sample(r, g, b);
        expect(zr, closeTo(r, 1e-6));
        expect(zg, closeTo(g, 1e-6));
        expect(zb, closeTo(b, 1e-6));
      }

      for (final key in all12Keys.where((k) => k != 'zero')) {
        final lut = BuiltinLuts.getByKey(key);
        var maxDelta = 0.0;
        for (final (r, g, b) in midtoneSamples) {
          final (zr, zg, zb) = zero.sample(r, g, b);
          final (lr, lg, lb) = lut.sample(r, g, b);
          final dist = math.sqrt(
            (lr - zr) * (lr - zr) +
                (lg - zg) * (lg - zg) +
                (lb - zb) * (lb - zb),
          );
          if (dist > maxDelta) maxDelta = dist;
        }
        expect(
          maxDelta,
          greaterThan(0.02),
          reason: 'LUT $key should noticeably transform midtone colors compared to zero',
        );
      }
    });
  });
}
