import 'dart:async';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import '../engine/file_store.dart';
import '../models/film_style.dart';
import 'builtin_luts.dart';
import 'cube_lut.dart';
import 'cube_lut_parser.dart';

class LutTextureCache {
  LutTextureCache._();
  static final LutTextureCache instance = LutTextureCache._();

  final Map<String, CubeLut> _lutObjects = {};
  final Map<String, ui.Image> _gpuTextures = {};
  final Map<String, Future<ui.Image>> _inFlight = {};

  Future<CubeLut> getLut(FilmStyle style) async {
    final cacheKey = _cacheKey(style);
    final existing = _lutObjects[cacheKey];
    if (existing != null) return existing;

    CubeLut lut;
    if (style.customLutFilePath != null && style.customLutFilePath!.isNotEmpty) {
      final raw = await FileStore.instance.readText(style.customLutFilePath!);
      if (raw != null && raw.isNotEmpty) {
        try {
          lut = CubeLutParser.parse(raw, fallbackTitle: style.name);
        } catch (_) {
          lut = BuiltinLuts.getByKey(style.builtInLutKey);
        }
      } else {
        lut = BuiltinLuts.getByKey(style.builtInLutKey);
      }
    } else {
      lut = BuiltinLuts.getByKey(style.builtInLutKey);
    }

    _lutObjects[cacheKey] = lut;
    return lut;
  }

  Future<ui.Image> getTexture(FilmStyle style) {
    final cacheKey = _cacheKey(style);
    final cached = _gpuTextures[cacheKey];
    if (cached != null && !cached.debugDisposed) {
      return Future.value(cached);
    }
    return _inFlight.putIfAbsent(cacheKey, () async {
      try {
        final lut = await getLut(style);
        final resampled = lut.size == 33 ? lut : lut.resample(33);
        final rgba = resampled.toStripRgba8();
        final completer = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          rgba,
          resampled.size * resampled.size,
          resampled.size,
          ui.PixelFormat.rgba8888,
          completer.complete,
        );
        final img = await completer.future;
        _gpuTextures[cacheKey] = img;
        return img;
      } finally {
        _inFlight.remove(cacheKey);
      }
    });
  }

  void invalidate(String styleId) {
    _lutObjects.removeWhere((k, _) => k.startsWith('$styleId|'));
    final old = _gpuTextures.entries.where((e) => e.key.startsWith('$styleId|')).toList();
    for (final e in old) {
      _gpuTextures.remove(e.key);
    }
  }

  /// Approximate ColorFilter matrix fallback for non-Impeller platforms/widget tests.
  ColorFilter fallbackColorFilter(FilmStyle style, double intensity) {
    if (intensity <= 0.001 || style.builtInLutKey == 'zero') {
      return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
    }
    final t = intensity.clamp(0.0, 1.0);
    if (style.category == StyleCategory.monochrome) {
      final rw = 0.30;
      final gw = 0.58;
      final bw = 0.12;
      final inv = 1.0 - t;
      return ColorFilter.matrix([
        inv + t * rw, t * gw, t * bw, 0, 0,
        t * rw, inv + t * gw, t * bw, 0, 0,
        t * rw, t * gw, inv + t * bw, 0, 0,
        0, 0, 0, 1, 0,
      ]);
    }
    final tint = style.pipColor;
    final rBias = ((tint.r - 0.5) * 18.0 * t);
    final gBias = ((tint.g - 0.5) * 14.0 * t);
    final bBias = ((tint.b - 0.5) * 18.0 * t);
    final c = 1.0 + (style.contrast - 1.0) * t;
    final offset = (1.0 - c) * 128.0;
    return ColorFilter.matrix([
      c, 0, 0, 0, offset + rBias,
      0, c, 0, 0, offset + gBias,
      0, 0, c, 0, offset + bBias,
      0, 0, 0, 1, 0,
    ]);
  }

  String _cacheKey(FilmStyle style) =>
      '${style.id}|${style.builtInLutKey}|${style.customLutFilePath ?? ""}';
}
