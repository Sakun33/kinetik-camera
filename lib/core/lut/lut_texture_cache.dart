import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../engine/file_store.dart';
import '../models/film_style.dart';
import 'builtin_luts.dart';
import 'cube_lut.dart';
import 'cube_lut_parser.dart';

CubeLut _computeBuiltinLutInIsolate(String key) => BuiltinLuts.getByKey(key);

CubeLut _parseCubeLutInIsolate(({String raw, String fallbackTitle}) args) =>
    CubeLutParser.parse(args.raw, fallbackTitle: args.fallbackTitle);

Float32List _buildCubeRgbaFloat32InIsolate(CubeLut lut) {
  final resampled = lut.size == 33 ? lut : lut.resample(33);
  final src = resampled.data;
  const count = 33 * 33 * 33;
  final out = Float32List(count * 4);
  for (var i = 0; i < count; i++) {
    final s = i * 3;
    final d = i * 4;
    out[d] = src[s];
    out[d + 1] = src[s + 1];
    out[d + 2] = src[s + 2];
    out[d + 3] = 1.0;
  }
  return out;
}

class LutTextureCache {
  LutTextureCache._();
  static final LutTextureCache instance = LutTextureCache._();

  final Map<String, CubeLut> _lutObjects = {};
  final Map<String, Future<CubeLut>> _lutInFlight = {};
  final Map<String, Float32List> _cubeRgbaCache = {};
  final Map<String, Future<Float32List>> _cubeRgbaInFlight = {};
  final Map<String, ui.Image> _gpuTextures = {};
  final Map<String, Future<ui.Image>> _inFlight = {};

  bool get _useIsolates {
    if (kIsWeb) return false;
    try {
      return !WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  Future<CubeLut> getLut(FilmStyle style) {
    final cacheKey = _cacheKey(style);
    final existing = _lutObjects[cacheKey];
    if (existing != null) return Future<CubeLut>.value(existing);

    return _lutInFlight.putIfAbsent(cacheKey, () async {
      try {
        final lut = await _loadLutUncached(style);
        _lutObjects[cacheKey] = lut;
        return lut;
      } finally {
        _lutInFlight.remove(cacheKey);
      }
    });
  }

  Future<CubeLut> _loadLutUncached(FilmStyle style) async {
    if (style.customLutFilePath != null && style.customLutFilePath!.isNotEmpty) {
      final raw = await FileStore.instance.readText(style.customLutFilePath!);
      if (raw != null && raw.isNotEmpty) {
        try {
          return _useIsolates
              ? await compute(
                  _parseCubeLutInIsolate,
                  (raw: raw, fallbackTitle: style.name),
                )
              : CubeLutParser.parse(raw, fallbackTitle: style.name);
        } catch (_) {
          // Fall back to built-in LUT if custom .cube parsing fails.
        }
      }
    }
    return _useIsolates
        ? compute(_computeBuiltinLutInIsolate, style.builtInLutKey)
        : BuiltinLuts.getByKey(style.builtInLutKey);
  }

  /// Returns a 33x33x33 RGBA Float32 cube (R fastest, G, B, A = 1.0) matching
  /// CoreImage `CIColorCube` memory layout.
  Future<Float32List> getCubeRgbaFloat32(FilmStyle style) {
    final cacheKey = _cacheKey(style);
    final cached = _cubeRgbaCache[cacheKey];
    if (cached != null) {
      return Future<Float32List>.value(cached);
    }
    return _cubeRgbaInFlight.putIfAbsent(cacheKey, () async {
      try {
        final lut = await getLut(style);
        final rgba = _useIsolates
            ? await compute(_buildCubeRgbaFloat32InIsolate, lut)
            : _buildCubeRgbaFloat32InIsolate(lut);
        _cubeRgbaCache[cacheKey] = rgba;
        return rgba;
      } finally {
        _cubeRgbaInFlight.remove(cacheKey);
      }
    });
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
    _cubeRgbaCache.removeWhere((k, _) => k.startsWith('$styleId|'));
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
