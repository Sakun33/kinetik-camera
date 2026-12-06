import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/shooting_state.dart';

class CameraInitResult {
  const CameraInitResult({
    required this.textureId,
    required this.previewWidth,
    required this.previewHeight,
    required this.activeLensId,
    required this.lenses,
    required this.isoMin,
    required this.isoMax,
    required this.exposureMinNs,
    required this.exposureMaxNs,
    required this.minFocusDistance,
    required this.maxZoom,
    required this.supportsRaw,
  });

  final int textureId;
  final int previewWidth;
  final int previewHeight;
  final String activeLensId;
  final List<CameraLensInfo> lenses;
  final int isoMin;
  final int isoMax;
  final int exposureMinNs;
  final int exposureMaxNs;
  final double minFocusDistance;
  final double maxZoom;
  final bool supportsRaw;

  factory CameraInitResult.fromMap(Map<dynamic, dynamic> map) {
    final rawLenses = map['lenses'] as List<dynamic>? ?? const [];
    final parsedLenses = rawLenses
        .whereType<Map<dynamic, dynamic>>()
        .map((m) => CameraLensInfo.fromMap(Map<String, dynamic>.from(m)))
        .toList();

    return CameraInitResult(
      textureId: (map['textureId'] as num?)?.toInt() ?? -1,
      previewWidth: (map['previewWidth'] as num?)?.toInt() ?? 1080,
      previewHeight: (map['previewHeight'] as num?)?.toInt() ?? 1440,
      activeLensId: (map['activeLensId'] as String?) ?? '',
      lenses: parsedLenses,
      isoMin: (map['isoMin'] as num?)?.toInt() ?? 50,
      isoMax: (map['isoMax'] as num?)?.toInt() ?? 3200,
      exposureMinNs: (map['exposureMinNs'] as num?)?.toInt() ?? 100000,
      exposureMaxNs: (map['exposureMaxNs'] as num?)?.toInt() ?? 1000000000,
      minFocusDistance: (map['minFocusDistance'] as num?)?.toDouble() ?? 10.0,
      maxZoom: (map['maxZoom'] as num?)?.toDouble() ?? 8.0,
      supportsRaw: (map['supportsRaw'] as bool?) ?? false,
    );
  }
}

class NativePhotoCaptureResult {
  const NativePhotoCaptureResult({
    required this.paths,
    required this.rawPaths,
    required this.iso,
    required this.shutterNs,
    required this.kelvin,
    required this.focalLengthMm,
    required this.aperture,
  });

  final List<String> paths;
  final List<String> rawPaths;
  final int iso;
  final int shutterNs;
  final int kelvin;
  final double focalLengthMm;
  final double aperture;

  factory NativePhotoCaptureResult.fromMap(Map<dynamic, dynamic> map) {
    final meta = map['metadata'] as Map<dynamic, dynamic>? ?? const {};
    return NativePhotoCaptureResult(
      paths: (map['paths'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      rawPaths: (map['rawPaths'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const [],
      iso: (meta['iso'] as num?)?.toInt() ?? 100,
      shutterNs: (meta['shutterNs'] as num?)?.toInt() ?? 8333333,
      kelvin: (meta['kelvin'] as num?)?.toInt() ?? 5500,
      focalLengthMm: (meta['focalLengthMm'] as num?)?.toDouble() ?? 4.2,
      aperture: (meta['aperture'] as num?)?.toDouble() ?? 1.8,
    );
  }
}

class NativeVideoCaptureResult {
  const NativeVideoCaptureResult({
    required this.path,
    required this.durationMs,
  });

  final String path;
  final int durationMs;

  factory NativeVideoCaptureResult.fromMap(Map<dynamic, dynamic> map) {
    return NativeVideoCaptureResult(
      path: (map['path'] as String?) ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
    );
  }
}

sealed class CameraTelemetryEvent {
  const CameraTelemetryEvent();
}

class TelemetryFrameEvent extends CameraTelemetryEvent {
  const TelemetryFrameEvent({
    required this.histogram,
    required this.iso,
    required this.shutterNs,
    required this.focusDistance,
  });

  final LiveHistogram histogram;
  final int iso;
  final int shutterNs;
  final double focusDistance;
}

class AudioPeakEvent extends CameraTelemetryEvent {
  const AudioPeakEvent({
    required this.level,
    required this.durationMs,
  });

  final double level;
  final int durationMs;
}

class VolumeShutterEvent extends CameraTelemetryEvent {
  const VolumeShutterEvent();
}

/// Typed wrapper over `com.kinetik.camera/engine` and `com.kinetik.camera/telemetry`.
class CameraPlatform {
  CameraPlatform({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    bool? allowInTestEnvironment,
  })  : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
        _eventChannel = eventChannel ?? const EventChannel(eventChannelName),
        _allowInTestEnvironment = allowInTestEnvironment ?? (methodChannel != null || eventChannel != null);

  static final CameraPlatform instance = CameraPlatform();

  static const String methodChannelName = 'com.kinetik.camera/engine';
  static const String eventChannelName = 'com.kinetik.camera/telemetry';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final bool _allowInTestEnvironment;
  Stream<CameraTelemetryEvent>? _telemetryStream;

  bool get isPlatformSupported {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    if (_allowInTestEnvironment) return true;
    return !_isRunningInTestEnvironment();
  }

  bool _isRunningInTestEnvironment() {
    try {
      final messengerType =
          ServicesBinding.instance.defaultBinaryMessenger.runtimeType.toString();
      return messengerType.contains('Test');
    } catch (_) {
      return true;
    }
  }

  Stream<CameraTelemetryEvent> get telemetryStream {
    if (!isPlatformSupported) {
      return const Stream<CameraTelemetryEvent>.empty();
    }
    _telemetryStream ??= _createSafeTelemetryStream();
    return _telemetryStream!;
  }

  Stream<CameraTelemetryEvent> _createSafeTelemetryStream() {
    try {
      return _eventChannel
          .receiveBroadcastStream()
          .handleError((Object _, StackTrace _) {})
          .map(_parseTelemetryEvent)
          .where((e) => e != null)
          .cast<CameraTelemetryEvent>();
    } catch (_) {
      return const Stream<CameraTelemetryEvent>.empty();
    }
  }

  CameraTelemetryEvent? _parseTelemetryEvent(dynamic raw) {
    if (raw is! Map) return null;
    final type = raw['type'] as String?;
    switch (type) {
      case 'telemetry':
        List<double> bins(String key, List<double> fallback) {
          final list = raw[key] as List<dynamic>?;
          if (list == null || list.isEmpty) return fallback;
          return list.map((e) => (e as num).toDouble().clamp(0.0, 1.0)).toList();
        }

        final empty = LiveHistogram.empty;
        return TelemetryFrameEvent(
          histogram: LiveHistogram(
            luma: bins('luma', empty.luma),
            red: bins('r', empty.red),
            green: bins('g', empty.green),
            blue: bins('b', empty.blue),
            highlightClipPct: (raw['highlightClipPct'] as num?)?.toDouble() ?? 0.0,
            shadowClipPct: (raw['shadowClipPct'] as num?)?.toDouble() ?? 0.0,
          ),
          iso: (raw['iso'] as num?)?.toInt() ?? 100,
          shutterNs: (raw['shutterNs'] as num?)?.toInt() ?? 8333333,
          focusDistance: (raw['focusDistance'] as num?)?.toDouble() ?? 0.75,
        );
      case 'audioPeak':
        return AudioPeakEvent(
          level: (raw['level'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.0,
          durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
        );
      case 'volumeShutter':
        return const VolumeShutterEvent();
      default:
        return null;
    }
  }

  Future<T?> _invoke<T>(String method, [Map<String, dynamic>? arguments]) async {
    if (!isPlatformSupported) return null;
    try {
      return await _methodChannel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<CameraInitResult?> initialize({String? lensId}) async {
    final res = await _invoke<Map<dynamic, dynamic>>(
      'initialize',
      lensId != null ? <String, dynamic>{'lensId': lensId} : <String, dynamic>{},
    );
    if (res == null) return null;
    return CameraInitResult.fromMap(res);
  }

  Future<void> dispose() async {
    await _invoke<void>('dispose');
  }

  Future<CameraInitResult?> switchLens(String lensId) async {
    final res = await _invoke<Map<dynamic, dynamic>>(
      'switchLens',
      <String, dynamic>{'lensId': lensId},
    );
    if (res == null) return null;
    return CameraInitResult.fromMap(res);
  }

  Future<void> setExposureMode({
    required ExposureMode mode,
    double? ev,
    int? iso,
    int? shutterNs,
  }) async {
    await _invoke<void>('setExposureMode', <String, dynamic>{
      'mode': mode.name,
      'ev': ?ev,
      'iso': ?iso,
      'shutterNs': ?shutterNs,
    });
  }

  Future<void> setWhiteBalance({
    required bool auto,
    int? kelvin,
    double? tint,
  }) async {
    await _invoke<void>('setWhiteBalance', <String, dynamic>{
      'auto': auto,
      'kelvin': ?kelvin,
      'tint': ?tint,
    });
  }

  Future<void> setFocus({
    required bool auto,
    double? distanceNormalized,
    double? tapX,
    double? tapY,
  }) async {
    await _invoke<void>('setFocus', <String, dynamic>{
      'auto': auto,
      'distanceNormalized': ?distanceNormalized,
      'tapX': ?tapX,
      'tapY': ?tapY,
    });
  }

  Future<void> setFlashMode(FlashMode mode) async {
    await _invoke<void>('setFlashMode', <String, dynamic>{
      'mode': mode.name,
    });
  }

  Future<void> setZoom(double zoom) async {
    await _invoke<void>('setZoom', <String, dynamic>{
      'zoom': zoom,
    });
  }

  Future<NativePhotoCaptureResult?> capturePhoto({
    bool saveDng = false,
    bool maxResolution = true,
    List<double> bracketEvOffsets = const [0.0],
  }) async {
    final res = await _invoke<Map<dynamic, dynamic>>('capturePhoto', <String, dynamic>{
      'saveDng': saveDng,
      'maxResolution': maxResolution,
      'bracketEvOffsets': bracketEvOffsets,
    });
    if (res == null) return null;
    return NativePhotoCaptureResult.fromMap(res);
  }

  Future<bool> startVideoRecording({
    required int fps,
    required int width,
    required int height,
    required bool recordAudio,
  }) async {
    if (!isPlatformSupported) return false;
    try {
      await _methodChannel.invokeMethod<void>('startVideoRecording', <String, dynamic>{
        'fps': fps,
        'width': width,
        'height': height,
        'recordAudio': recordAudio,
      });
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<NativeVideoCaptureResult?> stopVideoRecording() async {
    final res = await _invoke<Map<dynamic, dynamic>>('stopVideoRecording');
    if (res == null) return null;
    return NativeVideoCaptureResult.fromMap(res);
  }

  Future<void> playSound({
    required String category,
    bool respectMute = true,
    double volume = 0.85,
  }) async {
    await _invoke<void>('playSound', <String, dynamic>{
      'category': category,
      'respectMute': respectMute,
      'volume': volume,
    });
  }

  Future<void> setVolumeShutterEnabled(bool enabled) async {
    await _invoke<void>('setVolumeShutterEnabled', <String, dynamic>{
      'enabled': enabled,
    });
  }

  Future<void> setKeepScreenAwake(bool enabled) async {
    await _invoke<void>('setKeepScreenAwake', <String, dynamic>{
      'enabled': enabled,
    });
  }

  Future<bool> setLiveLook({
    required String lutKey,
    required int lutSize,
    Uint8List? lutRgbaBytes,
    required double intensity,
    required double contrast,
    required double saturation,
    required double temperature,
    required double tint,
    required double vignette,
    required double highlights,
    required double shadows,
  }) async {
    final ok = await _invoke<bool>('setLiveLook', {
      'lutKey': lutKey,
      'lutSize': lutSize,
      'lutRgba': ?lutRgbaBytes,
      'intensity': intensity,
      'contrast': contrast,
      'saturation': saturation,
      'temperature': temperature,
      'tint': tint,
      'vignette': vignette,
      'highlights': highlights,
      'shadows': shadows,
    });
    return ok ?? false;
  }

  Future<void> setTelemetryEnabled(bool enabled) async {
    await _invoke<void>('setTelemetryEnabled', {'enabled': enabled});
  }

  Future<Map<String, int>?> gradeStillImage({
    required String sourcePath,
    required String targetPath,
    required String lutKey,
    required int lutSize,
    Uint8List? lutRgbaBytes,
    required double intensity,
    required double contrast,
    required double saturation,
    required double temperature,
    required double tint,
    required double vignette,
    required double highlights,
    required double shadows,
    required double exposure,
  }) async {
    final res = await _invoke<Map<dynamic, dynamic>>('gradeStillImage', <String, dynamic>{
      'sourcePath': sourcePath,
      'targetPath': targetPath,
      'lutKey': lutKey,
      'lutSize': lutSize,
      'lutRgba': ?lutRgbaBytes,
      'intensity': intensity,
      'contrast': contrast,
      'saturation': saturation,
      'temperature': temperature,
      'tint': tint,
      'vignette': vignette,
      'highlights': highlights,
      'shadows': shadows,
      'exposure': exposure,
    });
    if (res == null) return null;
    final w = (res['width'] as num?)?.toInt();
    final h = (res['height'] as num?)?.toInt();
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return <String, int>{'width': w, 'height': h};
  }
}
