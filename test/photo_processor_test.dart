import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kinetik_camera/core/engine/photo_processor.dart';
import 'package:kinetik_camera/core/lut/builtin_luts.dart';
import 'package:kinetik_camera/core/models/photo_entry.dart';

Uint8List _createSyntheticJpeg({int width = 64, int height = 48}) {
  final image = img.Image(width: width, height: height, numChannels: 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      // Rich midtone colors across quadrants (red, green, blue, warm gradient)
      final u = x / (width - 1);
      final v = y / (height - 1);
      int r;
      int g;
      int b;
      if (x < width ~/ 2 && y < height ~/ 2) {
        r = 185;
        g = 65;
        b = 55;
      } else if (x >= width ~/ 2 && y < height ~/ 2) {
        r = 55;
        g = 175;
        b = 70;
      } else if (x < width ~/ 2 && y >= height ~/ 2) {
        r = 50;
        g = 80;
        b = 185;
      } else {
        r = (60 + u * 130).round().clamp(0, 255);
        g = (70 + v * 110).round().clamp(0, 255);
        b = (90 + (1.0 - u) * 80).round().clamp(0, 255);
      }
      image.setPixelRgb(x, y, r, g, b);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 96));
}

double _meanLuma(img.Image image) {
  var sum = 0.0;
  final count = image.width * image.height;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final px = image.getPixel(x, y);
      sum += 0.2126 * px.r + 0.7152 * px.g + 0.0722 * px.b;
    }
  }
  return sum / count;
}

void main() {
  late Uint8List sourceJpeg;

  setUpAll(() {
    sourceJpeg = _createSyntheticJpeg(width: 64, height: 48);
  });

  group('PhotoProcessor.processSync', () {
    test('zero LUT + neutral recipe preserves 64x48 dimensions', () {
      final zeroLut = BuiltinLuts.getByKey('zero');
      const recipe = PhotoEditRecipe(
        styleId: 'zero',
        styleName: 'Zero',
        lutIntensity: 1.0,
        grainAmount: 0.0,
        vignette: 0.0,
      );

      final result = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
          embedExifRecipe: false,
        ),
      );

      expect(result.width, 64);
      expect(result.height, 48);
      expect(result.jpegBytes, isNotEmpty);

      final decoded = img.decodeJpg(result.jpegBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 64);
      expect(decoded.height, 48);
    });

    test('tokyo_mono monochrome LUT produces nearly equal RGB grayscale channels', () {
      final sourceDecoded = img.decodeJpg(sourceJpeg)!;
      var sourceMaxSpread = 0;
      for (var y = 0; y < sourceDecoded.height; y++) {
        for (var x = 0; x < sourceDecoded.width; x++) {
          final p = sourceDecoded.getPixel(x, y);
          final r = p.r.toInt();
          final g = p.g.toInt();
          final b = p.b.toInt();
          final spread = math.max<int>(r, math.max<int>(g, b)) -
              math.min<int>(r, math.min<int>(g, b));
          if (spread > sourceMaxSpread) sourceMaxSpread = spread;
        }
      }
      expect(sourceMaxSpread, greaterThan(100));

      final monoLut = BuiltinLuts.getByKey('tokyo_mono');
      const recipe = PhotoEditRecipe(
        styleId: 'tokyo_mono',
        styleName: 'Tokyo Mono',
        lutIntensity: 1.0,
        grainAmount: 0.0,
        vignette: 0.0,
      );

      final result = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: monoLut.size,
          lutData: monoLut.data,
        ),
      );

      final decoded = img.decodeJpg(result.jpegBytes)!;
      var sumSpread = 0.0;
      var maxSpread = 0;
      final totalPixels = decoded.width * decoded.height;

      for (var y = 0; y < decoded.height; y++) {
        for (var x = 0; x < decoded.width; x++) {
          final p = decoded.getPixel(x, y);
          final r = p.r.toInt();
          final g = p.g.toInt();
          final b = p.b.toInt();
          final spread = math.max<int>(r, math.max<int>(g, b)) -
              math.min<int>(r, math.min<int>(g, b));
          sumSpread += spread;
          if (spread > maxSpread) maxSpread = spread;
        }
      }

      final meanSpread = sumSpread / totalPixels;
      expect(meanSpread, lessThan(4.0));
      expect(maxSpread, lessThan(12));
    });

    test('+1.0 EV exposure produces brighter mean luma and -1.0 EV produces darker mean luma', () {
      final zeroLut = BuiltinLuts.getByKey('zero');
      const baseRecipe = PhotoEditRecipe(
        styleId: 'zero',
        styleName: 'Zero',
        lutIntensity: 1.0,
        grainAmount: 0.0,
        vignette: 0.0,
      );

      final neutralRes = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: baseRecipe,
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
        ),
      );
      final plusOneRes = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: baseRecipe.copyWith(exposure: 1.0),
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
        ),
      );
      final minusOneRes = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: baseRecipe.copyWith(exposure: -1.0),
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
        ),
      );

      final neutralLuma = _meanLuma(img.decodeJpg(neutralRes.jpegBytes)!);
      final plusOneLuma = _meanLuma(img.decodeJpg(plusOneRes.jpegBytes)!);
      final minusOneLuma = _meanLuma(img.decodeJpg(minusOneRes.jpegBytes)!);

      expect(plusOneLuma, greaterThan(neutralLuma + 25.0));
      expect(minusOneLuma, lessThan(neutralLuma - 25.0));
      expect(plusOneLuma, greaterThan(minusOneLuma));
    });

    test('quarterTurns = 1 swaps width and height to 48x64', () {
      final zeroLut = BuiltinLuts.getByKey('zero');
      const recipe = PhotoEditRecipe(
        styleId: 'zero',
        styleName: 'Zero',
        quarterTurns: 1,
        grainAmount: 0.0,
        vignette: 0.0,
      );

      final result = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
        ),
      );

      expect(result.width, 48);
      expect(result.height, 64);

      final decoded = img.decodeJpg(result.jpegBytes)!;
      expect(decoded.width, 48);
      expect(decoded.height, 64);
    });

    test('cropAspectLabel = "1:1" produces square 48x48 output', () {
      final zeroLut = BuiltinLuts.getByKey('zero');
      const recipe = PhotoEditRecipe(
        styleId: 'zero',
        styleName: 'Zero',
        cropAspectLabel: '1:1',
        grainAmount: 0.0,
        vignette: 0.0,
      );

      final result = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: zeroLut.size,
          lutData: zeroLut.data,
        ),
      );

      expect(result.width, 48);
      expect(result.height, 48);

      final decoded = img.decodeJpg(result.jpegBytes)!;
      expect(decoded.width, 48);
      expect(decoded.height, 48);
    });

    test('embedExifRecipe = true embeds KINETIK|style= in exif.exifIfd.userComment', () {
      final cineLut = BuiltinLuts.getByKey('kinetik_cine');
      const recipe = PhotoEditRecipe(
        styleId: 'kinetik_cine',
        styleName: 'Kinetik Cine',
        lutIntensity: 0.90,
        exposure: 0.50,
        grainAmount: 0.16,
      );

      final withExif = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: cineLut.size,
          lutData: cineLut.data,
          embedExifRecipe: true,
        ),
      );

      final decodedWithExif = img.decodeJpg(withExif.jpegBytes)!;
      expect(decodedWithExif.exif.exifIfd.hasUserComment, isTrue);
      final userComment = decodedWithExif.exif.exifIfd.userComment ?? '';
      expect(userComment, contains('KINETIK|style='));
      expect(userComment, contains('Kinetik Cine'));
      expect(
        decodedWithExif.exif.imageIfd.imageDescription,
        contains('Kinetik Cine'),
      );

      // Verify embedExifRecipe = false omits the KINETIK tag
      final withoutExif = PhotoProcessor.processSync(
        PhotoProcessRequest(
          sourceBytes: sourceJpeg,
          recipe: recipe,
          lutSize: cineLut.size,
          lutData: cineLut.data,
          embedExifRecipe: false,
        ),
      );
      final decodedWithoutExif = img.decodeJpg(withoutExif.jpegBytes)!;
      expect(decodedWithoutExif.exif.exifIfd.userComment ?? '', isNot(contains('KINETIK|style=')));
    });

    test('throws StateError when sourceBytes cannot be decoded', () {
      final zeroLut = BuiltinLuts.getByKey('zero');
      const recipe = PhotoEditRecipe(styleId: 'zero', styleName: 'Zero');

      expect(
        () => PhotoProcessor.processSync(
          PhotoProcessRequest(
            sourceBytes: Uint8List.fromList([1, 2, 3, 4, 5]),
            recipe: recipe,
            lutSize: zeroLut.size,
            lutData: zeroLut.data,
          ),
        ),
        throwsStateError,
      );
    });
  });
}
