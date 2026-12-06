import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import '../engine/photo_processor.dart';
import '../models/film_style.dart';
import '../models/photo_entry.dart';
import 'lut_texture_cache.dart';

/// Generates and caches 160x160 LUT-graded JPEG preview thumbnails for
/// [FilmStyle] presets using the bundled sample photo (or a rich procedural
/// editorial test scene in headless/test environments).
class FilterThumbnailCache {
  FilterThumbnailCache._();
  static final FilterThumbnailCache instance = FilterThumbnailCache._();

  static const String sampleAssetPath = 'assets/images/filter_sample.jpg';
  static const int _thumbSize = 160;

  final Map<String, Uint8List> _cache = <String, Uint8List>{};
  final Map<String, Future<Uint8List>> _inFlight = <String, Future<Uint8List>>{};

  Future<void> _queue = Future<void>.value();
  Uint8List? _baseBytes;
  Future<Uint8List>? _baseBytesFuture;
  int _epoch = 0;

  String _cacheKey(FilmStyle style) =>
      '${style.id}|${style.builtInLutKey}|${style.customLutFilePath ?? ''}|'
      '${style.defaultIntensity}|${style.contrast}|${style.temperature}|'
      '${style.tint}|${style.saturation}|${style.grainAmount}|'
      '${style.halation}|${style.vignette}';

  /// Returns synchronously cached JPEG bytes for [style], or `null` if not yet generated.
  Uint8List? getCached(FilmStyle style) => _cache[_cacheKey(style)];

  /// Generates (or returns cached) 160x160 LUT-graded JPEG bytes for [style].
  Future<Uint8List> getThumbnail(FilmStyle style) {
    final key = _cacheKey(style);
    final cached = _cache[key];
    if (cached != null) {
      return Future<Uint8List>.value(cached);
    }

    return _inFlight.putIfAbsent(key, () {
      final requestEpoch = _epoch;
      final future = _enqueue<Uint8List>(() async {
        // Re-check cache in case an earlier queued task populated this key.
        final ready = _cache[key];
        if (ready != null && requestEpoch == _epoch) {
          return ready;
        }

        final baseBytes = await _loadBaseBytes();
        final lut = await LutTextureCache.instance.getLut(style);
        final recipe = PhotoEditRecipe(
          styleId: style.id,
          styleName: style.name,
          lutIntensity: style.defaultIntensity,
          exposure: 0.0,
          contrast: style.contrast,
          highlights: 0.0,
          shadows: 0.0,
          temperature: style.temperature,
          tint: style.tint,
          saturation: style.saturation,
          vibrance: 0.0,
          grainAmount: style.grainAmount,
          grainSize: style.grainSize,
          halation: style.halation,
          vignette: style.vignette,
        );

        final processed = PhotoProcessor.processSync(
          PhotoProcessRequest(
            sourceBytes: baseBytes,
            recipe: recipe,
            lutSize: lut.size,
            lutData: lut.data,
            embedExifRecipe: false,
          ),
        );

        if (requestEpoch == _epoch) {
          _cache[key] = processed.jpegBytes;
        }
        return processed.jpegBytes;
      });

      future.whenComplete(() {
        if (identical(_inFlight[key], future)) {
          _inFlight.remove(key);
        }
      });
      return future;
    });
  }

  /// Queues thumbnail generation for all uncached [styles] sequentially at idle frames.
  void prewarm(Iterable<FilmStyle> styles) {
    for (final style in styles) {
      if (getCached(style) == null) {
        getThumbnail(style).then<void>((_) {}, onError: (_) {});
      }
    }
  }

  /// Clears all cached thumbnails, pending lookups, and the decoded base sample.
  void clear() {
    _epoch++;
    _cache.clear();
    _inFlight.clear();
    _baseBytes = null;
    _baseBytesFuture = null;
  }

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final next = _queue.then((_) async {
      await Future<void>.delayed(Duration.zero);
      return task();
    });
    _queue = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  Future<Uint8List> _loadBaseBytes() {
    final existing = _baseBytes;
    if (existing != null) {
      return Future<Uint8List>.value(existing);
    }
    return _baseBytesFuture ??= _loadOrSynthesizeBaseBytes().then((bytes) {
      _baseBytes = bytes;
      return bytes;
    }).whenComplete(() {
      _baseBytesFuture = null;
    });
  }

  Future<Uint8List> _loadOrSynthesizeBaseBytes() async {
    try {
      final data = await rootBundle.load(sampleAssetPath);
      final raw = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final decoded = img.decodeImage(raw);
      if (decoded != null) {
        final oriented = img.bakeOrientation(decoded);
        final resized = img.copyResizeCropSquare(oriented, size: _thumbSize);
        return Uint8List.fromList(img.encodeJpg(resized, quality: 92));
      }
    } catch (_) {
      // Headless tests without bundled assets fall back to procedural sample below.
    }
    return _buildProceduralSampleBytes();
  }

  Uint8List _buildProceduralSampleBytes() {
    final canvas = img.Image(
      width: _thumbSize,
      height: _thumbSize,
      numChannels: 3,
    );
    const w = _thumbSize;
    const h = _thumbSize;
    const horizonY = 90;

    for (var y = 0; y < h; y++) {
      final v = y / (h - 1);
      for (var x = 0; x < w; x++) {
        final u = x / (w - 1);
        double r;
        double g;
        double b;

        if (y < horizonY) {
          // Azure top sky -> warm golden horizon gradient
          final skyT = (y / horizonY).clamp(0.0, 1.0);
          final curve = math.pow(skyT, 1.35).toDouble();
          r = 38 + (248 - 38) * curve;
          g = 118 + (188 - 118) * curve;
          b = 224 + (108 - 224) * curve;

          // Sunlit golden glow near upper-left sky
          final dxSun = x - 36.0;
          final dySun = y - 42.0;
          final sunDist = math.sqrt(dxSun * dxSun + dySun * dySun);
          final glow = math.exp(-sunDist / 26.0);
          r += glow * 58;
          g += glow * 44;
          b += glow * 16;
          if (sunDist < 11.0) {
            final disc = 1.0 - (sunDist / 11.0);
            r += disc * 35;
            g += disc * 35;
            b += disc * 28;
          }
        } else {
          // Emerald foliage band with sunlit highlights & deep shadow corner
          final groundT = ((y - horizonY) / (h - horizonY)).clamp(0.0, 1.0);
          final dapple = 0.5 + 0.5 * math.sin(x * 0.14 + y * 0.09);
          r = 26 + dapple * 34 + (1.0 - groundT) * 28;
          g = 96 + dapple * 68 + (1.0 - groundT) * 32;
          b = 48 + dapple * 18;

          // Deep shadow pocket in lower-left for shadow & grain response
          final shadowX = (1.0 - (x / 68.0)).clamp(0.0, 1.0);
          final shadowY = ((y - 108.0) / 52.0).clamp(0.0, 1.0);
          final shadowMask = shadowX * shadowY;
          r = r * (1.0 - shadowMask * 0.78) + 14 * shadowMask;
          g = g * (1.0 - shadowMask * 0.78) + 16 * shadowMask;
          b = b * (1.0 - shadowMask * 0.72) + 22 * shadowMask;
        }

        // Sunlit skin-tone portrait silhouette (head + shoulders)
        final headDx = x - 100.0;
        final headDy = y - 76.0;
        final headDist = math.sqrt(headDx * headDx + headDy * headDy);
        final inShoulders = y > 96 &&
            ((x - 100.0) / 36.0) * ((x - 100.0) / 36.0) +
                    ((y - 134.0) / 34.0) * ((y - 134.0) / 34.0) <
                1.0;

        if (headDist <= 22.0) {
          final lightDir = ((-headDx * 0.6 - headDy * 0.4) / 22.0).clamp(-1.0, 1.0);
          final shade = 0.78 + 0.24 * lightDir;
          r = 232 * shade;
          g = 176 * shade;
          b = 142 * shade;
          // Warm rim highlight on sun-facing edge
          if (headDist > 17.5 && headDx < 0) {
            r += 24;
            g += 18;
            b += 10;
          }
        } else if (inShoulders) {
          // Warm ivory/ochre linen garment contrasting with foliage & sky
          final fold = 0.85 + 0.15 * math.sin((x - 70) * 0.18);
          r = 216 * fold;
          g = 196 * fold;
          b = 172 * fold;
        }

        // Crimson blossom highlights in foreground
        for (final blossom in const <(double, double, double)>[
          (48, 114, 7.5),
          (62, 126, 6.0),
          (134, 118, 7.0),
          (145, 132, 5.5),
          (26, 98, 5.5),
        ]) {
          final bx = x - blossom.$1;
          final by = y - blossom.$2;
          final bd = math.sqrt(bx * bx + by * by);
          if (bd < blossom.$3) {
            final petal = 1.0 - (bd / blossom.$3) * 0.35;
            r = 224 * petal + u * 12;
            g = 42 * petal + v * 12;
            b = 68 * petal;
          }
        }

        canvas.setPixelRgb(
          x,
          y,
          r.round().clamp(0, 255),
          g.round().clamp(0, 255),
          b.round().clamp(0, 255),
        );
      }
    }

    return Uint8List.fromList(img.encodeJpg(canvas, quality: 92));
  }
}
