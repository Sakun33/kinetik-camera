import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../lut/cube_lut.dart';
import '../lut/cube_lut_parser.dart';
import '../lut/lut_texture_cache.dart';
import '../models/camera_settings.dart';
import '../models/colorway.dart';
import '../models/film_style.dart';
import '../models/photo_entry.dart';
import '../models/shooting_state.dart';
import 'camera_platform.dart';
import 'file_store.dart';
import 'haptic_sound_engine.dart';
import 'photo_processor.dart';
import 'storage_service.dart';
import 'synthetic_sensor.dart';
import 'tilt_lighting.dart';

typedef GalleryExportFn = Future<void> Function(
  String path, {
  String? album,
  required bool isVideo,
});

class LiveTelemetrySnapshot {
  const LiveTelemetrySnapshot({
    this._histogram,
    this.liveIso = 100,
    this.liveShutterNs = 8333333,
  });

  final LiveHistogram? _histogram;
  LiveHistogram get histogram => _histogram ?? LiveHistogram.empty;
  final int liveIso;
  final int liveShutterNs;

  static const LiveTelemetrySnapshot initial = LiveTelemetrySnapshot();
}

/// Central state & lifecycle controller for Kinetik Camera:
/// - Persisted settings, film styles, custom colorways, film roll, and streak heatmap
/// - Native Camera2/AVFoundation hardware pipeline with automatic SyntheticSensor fallback
/// - Live tilt lighting, mechanical acoustics & haptics, 1:1 capture processing & Photo Lab
class KinetikCameraController extends ChangeNotifier {
  KinetikCameraController({
    CameraPlatform? platform,
    StorageService? storage,
    TiltLightingController? tiltLighting,
    HapticSoundEngine? audioHaptics,
    this.galleryExporter,
  })  : _platform = platform ?? CameraPlatform.instance,
        _storage = storage ?? StorageService.instance,
        _tiltLighting = tiltLighting ?? TiltLightingController(),
        _audioHaptics = audioHaptics ?? HapticSoundEngine();

  static const List<int> _shutterStopsNs = [
    1000000000, // 1s
    500000000, // 1/2
    250000000, // 1/4
    125000000, // 1/8
    66666667, // 1/15
    33333333, // 1/30
    16666667, // 1/60
    8333333, // 1/120
    4000000, // 1/250
    2000000, // 1/500
    1000000, // 1/1000
    500000, // 1/2000
    250000, // 1/4000
    125000, // 1/8000
    62500, // 1/16000
    31250, // 1/32000
    15625, // 1/64000
  ];

  static const List<int> _isoStops = [
    50,
    64,
    80,
    100,
    125,
    160,
    200,
    250,
    320,
    400,
    500,
    640,
    800,
    1000,
    1250,
    1600,
    2000,
    2500,
    3200,
    4000,
    5000,
    6400,
    8000,
    10000,
    12800,
  ];

  final CameraPlatform _platform;
  final StorageService _storage;
  final TiltLightingController _tiltLighting;
  final HapticSoundEngine _audioHaptics;
  final GalleryExportFn? galleryExporter;

  CameraSettings _settings = const CameraSettings();
  ShootingState _state = const ShootingState();
  List<FilmStyle> _styles = List<FilmStyle>.from(FilmStyle.defaults);
  List<CameraColorway> _customColorways = [];
  List<CameraLensInfo> _lenses = List<CameraLensInfo>.from(CameraLensInfo.syntheticDefaults);
  String _activeLensId = CameraLensInfo.syntheticDefaults[1].id;
  List<PhotoEntry> _filmRoll = [];
  Map<String, int> _activityCounts = {};
  LiveHistogram _histogram = LiveHistogram.empty;

  int? _nativeTextureId;
  int _photoPreviewWidth = 1080;
  int _photoPreviewHeight = 1440;
  int _previewWidth = 1080;
  int _previewHeight = 1440;
  ui.Image? _syntheticFrame;
  ui.Image? _pendingDisposeFrame;
  bool _isSyntheticMode = true;
  PhotoEntry? _lastCapturedForReview;
  PhotoEditRecipe? _copiedLabRecipe;
  String? _lastGalleryExportError;
  bool _lastGalleryExportSucceeded = true;
  bool _isInitialized = false;
  Future<void>? _initializingFuture;

  double _maxZoom = 8.0;
  bool _supportsRaw = false;
  Offset? _focusPointNormalized;
  int _focusPulseId = 0;
  double _lastHapticFocusValue = 0.78;
  double _syntheticClockSec = 0.0;
  int _syntheticTickCount = 0;
  bool _isRenderingSynthetic = false;
  bool _isBurstActive = false;
  bool _disposed = false;
  bool _usesNativeLiveLook = false;
  final Set<String> _uploadedNativeLutKeys = <String>{};
  int _liveLookSeq = 0;

  final ValueNotifier<LiveTelemetrySnapshot> telemetryNotifier =
      ValueNotifier<LiveTelemetrySnapshot>(LiveTelemetrySnapshot.initial);

  StreamSubscription<CameraTelemetryEvent>? _telemetrySub;
  Timer? _syntheticTimer;
  Timer? _reviewTimer;
  Timer? _countdownTimer;
  Timer? _burstTimer;
  Timer? _syntheticVideoTimer;

  CameraSettings get settings => _settings;
  ShootingState get state => _state;
  List<FilmStyle> get styles => List<FilmStyle>.unmodifiable(_styles);

  List<FilmStyle> get dialStyles {
    final visible = _styles.where((s) => s.visibleOnDial).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return List<FilmStyle>.unmodifiable(visible);
  }

  FilmStyle get activeStyle {
    for (final s in _styles) {
      if (s.id == _settings.activeStyleId) return s;
    }
    return _styles.isNotEmpty ? _styles.first : FilmStyle.defaults.first;
  }

  List<CameraColorway> get customColorways => List<CameraColorway>.unmodifiable(_customColorways);

  CameraColorway get activeColorway =>
      CameraColorway.byId(_settings.activeColorwayId, _customColorways);

  List<CameraColorway> get allColorways =>
      List<CameraColorway>.unmodifiable([...CameraColorway.presets, ..._customColorways]);

  List<CameraLensInfo> get lenses => List<CameraLensInfo>.unmodifiable(_lenses);

  CameraLensInfo get activeLens {
    for (final l in _lenses) {
      if (l.id == _activeLensId) return l;
    }
    return _lenses.isNotEmpty ? _lenses.first : CameraLensInfo.syntheticDefaults[1];
  }

  List<PhotoEntry> get filmRoll => List<PhotoEntry>.unmodifiable(_filmRoll);
  Map<String, int> get activityCounts => Map<String, int>.unmodifiable(_activityCounts);
  LiveHistogram get histogram => _histogram;
  int? get nativeTextureId => _nativeTextureId;
  int get previewWidth => _previewWidth;
  int get previewHeight => _previewHeight;
  ui.Image? get syntheticFrame => _syntheticFrame;
  bool get isSyntheticMode => _isSyntheticMode;
  PhotoEntry? get lastCapturedForReview => _lastCapturedForReview;
  PhotoEditRecipe? get copiedLabRecipe => _copiedLabRecipe;
  String? get lastGalleryExportError => _lastGalleryExportError;
  bool get lastGalleryExportSucceeded => _lastGalleryExportSucceeded;
  TiltLightingController get tiltLighting => _tiltLighting;
  HapticSoundEngine get audioHaptics => _audioHaptics;
  bool get isInitialized => _isInitialized;
  Offset? get focusPointNormalized => _focusPointNormalized;
  int get focusPulseId => _focusPulseId;
  double get maxZoom => _maxZoom;
  bool get supportsRaw => _supportsRaw;
  bool get usesNativeLiveLook => _usesNativeLiveLook;

  List<CameraSticker> get activeStickers {
    final result = <CameraSticker>[];
    for (final id in _settings.stickerIds) {
      for (final sticker in CameraSticker.catalog) {
        if (sticker.id == id) {
          result.add(sticker);
          break;
        }
      }
    }
    return List<CameraSticker>.unmodifiable(result);
  }

  Future<void> initialize() {
    if (_isInitialized) return Future<void>.value();
    _initializingFuture ??= _initializeInternal();
    return _initializingFuture!;
  }

  Future<void> _initializeInternal() async {
    try {
      await FileStore.instance.getAppDirPath();
      await _loadPersistedState();
      if (_disposed) return;

      _audioHaptics.updateSettings(_settings);
      _state = _state.copyWith(styleIntensity: activeStyle.defaultIntensity);
      if (_settings.showHorizonLevel) {
        _tiltLighting.start();
      } else {
        _tiltLighting.stop();
      }

      unawaited(_applyKeepScreenAwake(_settings.keepScreenAwake));

      final isTestEnv = _isRunningInTestEnvironment();
      CameraInitResult? nativeInit;

      if (_platform.isPlatformSupported) {
        if (!isTestEnv) {
          try {
            final status = await Permission.camera.status;
            if (!status.isGranted) {
              await Permission.camera.request();
            }
          } catch (_) {
            // Best-effort permission prompt; native initialize will verify.
          }
        }
        nativeInit = await _platform.initialize();
      }

      if (_disposed) return;

      if (nativeInit != null && nativeInit.textureId >= 0) {
        _isSyntheticMode = false;
        _nativeTextureId = nativeInit.textureId;
        _photoPreviewWidth = math.max(1, nativeInit.previewWidth);
        _photoPreviewHeight = math.max(1, nativeInit.previewHeight);
        _previewWidth = _photoPreviewWidth;
        _previewHeight = _photoPreviewHeight;
        if (nativeInit.lenses.isNotEmpty) {
          _lenses = nativeInit.lenses;
        }
        _activeLensId = nativeInit.activeLensId.isNotEmpty
            ? nativeInit.activeLensId
            : _lenses.first.id;
        _maxZoom = math.max(1.0, nativeInit.maxZoom);
        _supportsRaw = nativeInit.supportsRaw;
        _state = _state.copyWith(
          isoMin: nativeInit.isoMin,
          isoMax: nativeInit.isoMax,
          exposureMinNs: nativeInit.exposureMinNs,
          exposureMaxNs: nativeInit.exposureMaxNs,
        );

        await _syncNativeControls();
        await _platform.setVolumeShutterEnabled(_settings.volumeButtonShutter);
        await _platform.setKeepScreenAwake(_settings.keepScreenAwake);
        await _platform.setTelemetryEnabled(
          _settings.proModeEnabled || _settings.showHistogram,
        );
        await _syncNativeLiveLook();
        if (!isTestEnv) {
          unawaited(_prewarmDialCubes());
        }

        _telemetrySub?.cancel();
        _telemetrySub = _platform.telemetryStream.listen(
          _handleTelemetryEvent,
          onError: (Object _, StackTrace _) {},
        );
      } else {
        _isSyntheticMode = true;
        _nativeTextureId = null;
        _usesNativeLiveLook = false;
        _lenses = List<CameraLensInfo>.from(CameraLensInfo.syntheticDefaults);
        _activeLensId = _lenses
            .firstWhere((l) => l.role == 'wide', orElse: () => _lenses.first)
            .id;
        _maxZoom = 8.0;
        _supportsRaw = false;

        if (!isTestEnv) {
          _startSyntheticPreview();
        }
      }

      if (!_usesNativeLiveLook) {
        unawaited(_prewarmLut(activeStyle));
      }

      _isInitialized = true;
      if (!_disposed) {
        notifyListeners();
      }
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _loadPersistedState() async {
    try {
      _settings = await _storage.loadSettings();
    } catch (_) {
      _settings = const CameraSettings();
    }
    try {
      _styles = await _storage.loadStyles();
    } catch (_) {
      _styles = List<FilmStyle>.from(FilmStyle.defaults);
    }
    try {
      _customColorways = await _storage.loadCustomColorways();
    } catch (_) {
      _customColorways = [];
    }
    try {
      _filmRoll = await _storage.loadFilmRoll();
    } catch (_) {
      _filmRoll = [];
    }
    try {
      _activityCounts = await _storage.loadActivityCounts();
    } catch (_) {
      _activityCounts = {};
    }
  }

  Future<void> _safeSaveSettings() async {
    try {
      await _storage.saveSettings(_settings);
    } catch (_) {}
  }

  Future<void> _safeSaveStyles() async {
    try {
      await _storage.saveStyles(_styles);
    } catch (_) {}
  }

  Future<void> _safeSaveCustomColorways() async {
    try {
      await _storage.saveCustomColorways(_customColorways);
    } catch (_) {}
  }

  Future<void> _safeSaveFilmRoll() async {
    try {
      await _storage.saveFilmRoll(_filmRoll);
    } catch (_) {}
  }

  Future<void> _safeIncrementActivity() async {
    try {
      _activityCounts = await _storage.incrementActivityToday();
    } catch (_) {
      final now = DateTime.now();
      final key =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      _activityCounts[key] = (_activityCounts[key] ?? 0) + 1;
    }
  }

  bool _isRunningInTestEnvironment() {
    try {
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      return bindingName.contains('Test');
    } catch (_) {
      return true;
    }
  }

  Future<void> _applyKeepScreenAwake(bool enabled) async {
    if (_isRunningInTestEnvironment() || kIsWeb) return;
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {}
    await _platform.setKeepScreenAwake(enabled);
  }

  void _startSyntheticPreview() {
    _syntheticTimer?.cancel();
    unawaited(_renderSyntheticPreviewFrame());
    _syntheticTimer = Timer.periodic(const Duration(milliseconds: 110), (_) {
      _syntheticClockSec += 0.11;
      unawaited(_renderSyntheticPreviewFrame());
    });
  }

  Future<void> _renderSyntheticPreviewFrame() async {
    if (_disposed || _isRenderingSynthetic || !_isSyntheticMode) return;
    _isRenderingSynthetic = true;
    try {
      final lens = activeLens;
      const previewW = 180;
      const previewH = 240;
      final frame = await SyntheticSensor.renderPreviewFrame(
        width: previewW,
        height: previewH,
        timeSeconds: _syntheticClockSec,
        zoomFactor: _state.digitalZoom,
        focusNormalized: _state.focusNormalized,
        macroEnabled: _state.macroEnabled,
        lensRole: lens.role,
      );
      if (_disposed) {
        frame.dispose();
        return;
      }

      _syntheticTickCount++;
      if (_syntheticTickCount % 4 == 1) {
        try {
          final byteData = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (byteData != null && !_disposed) {
            _histogram = SyntheticSensor.computeHistogramFromRgba(
              byteData.buffer.asUint8List(),
              previewW,
              previewH,
            );
            telemetryNotifier.value = LiveTelemetrySnapshot(
              histogram: _histogram,
              liveIso: _state.liveIso,
              liveShutterNs: _state.liveShutterNs,
            );
          }
        } catch (_) {}
      }

      // Defer disposing the frame from two ticks prior so active painters never
      // read a disposed ui.Image.
      _pendingDisposeFrame?.dispose();
      _pendingDisposeFrame = _syntheticFrame;
      _syntheticFrame = frame;
      if (!_disposed) {
        notifyListeners();
      }
    } catch (_) {
      // Safe fallback in headless runtimes without Skia surface decoding.
    } finally {
      _isRenderingSynthetic = false;
    }
  }

  void _handleTelemetryEvent(CameraTelemetryEvent event) {
    if (_disposed) return;
    switch (event) {
      case TelemetryFrameEvent():
        _histogram = event.histogram;
        _state = _state.copyWith(
          liveIso: event.iso,
          liveShutterNs: event.shutterNs,
        );
        telemetryNotifier.value = LiveTelemetrySnapshot(
          histogram: event.histogram,
          liveIso: event.iso,
          liveShutterNs: event.shutterNs,
        );
      case AudioPeakEvent():
        _state = _state.copyWith(
          audioPeakLevel: event.level,
          recordingDurationMs: event.durationMs,
        );
        notifyListeners();
      case VolumeShutterEvent():
        if (_settings.volumeButtonShutter && !_state.isCapturing) {
          unawaited(capturePhotoOrToggleVideo());
        }
    }
  }

  String _lutKeyForStyle(FilmStyle style) {
    if (style.customLutFilePath != null && style.customLutFilePath!.isNotEmpty) {
      return 'custom:${style.id}:${style.customLutFilePath}';
    }
    return style.builtInLutKey;
  }

  Future<void> _syncNativeLiveLook() async {
    if (_disposed || _isSyntheticMode || _nativeTextureId == null) return;

    final seq = ++_liveLookSeq;
    final style = activeStyle;
    final lutKey = _lutKeyForStyle(style);
    final intensity = _state.styleIntensity.clamp(0.0, 1.0);
    final wbShift = _state.wbAuto ? 0.0 : ((_state.kelvin - 5500) / 3000.0);
    final temperature = (wbShift + style.temperature).clamp(-1.0, 1.0);
    final tint = (_state.tint + style.tint).clamp(-1.0, 1.0);

    Uint8List? lutRgbaBytes;
    if (lutKey != 'zero' && !_uploadedNativeLutKeys.contains(lutKey)) {
      try {
        final floatList = await LutTextureCache.instance.getCubeRgbaFloat32(style);
        if (_disposed || seq != _liveLookSeq) return;
        lutRgbaBytes = floatList.buffer.asUint8List(
          floatList.offsetInBytes,
          floatList.lengthInBytes,
        );
      } catch (_) {
        if (_disposed || seq != _liveLookSeq) return;
      }
    }

    final ok = await _platform.setLiveLook(
      lutKey: lutKey,
      lutSize: 33,
      lutRgbaBytes: lutRgbaBytes,
      intensity: intensity,
      contrast: style.contrast,
      saturation: style.saturation,
      temperature: temperature,
      tint: tint,
      vignette: style.vignette * intensity,
      highlights: _settings.hdrMode.highlightRecovery,
      shadows: _settings.hdrMode.shadowLift,
    );
    if (_disposed || seq != _liveLookSeq) return;

    if (ok) {
      if (lutKey != 'zero' && lutRgbaBytes != null) {
        _uploadedNativeLutKeys.add(lutKey);
      }
      if (!_usesNativeLiveLook) {
        _usesNativeLiveLook = true;
        notifyListeners();
      }
    }
  }

  Future<void> _prewarmDialCubes() async {
    final activeId = _settings.activeStyleId;
    for (final style in dialStyles) {
      if (_disposed || _isSyntheticMode) return;
      if (style.id == activeId) continue;
      if (_lutKeyForStyle(style) == 'zero') continue;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (_disposed || _isSyntheticMode) return;
      try {
        await LutTextureCache.instance.getCubeRgbaFloat32(style);
      } catch (_) {}
    }
  }

  Future<void> _syncNativeControls() async {
    if (_isSyntheticMode) return;
    await _platform.setExposureMode(
      mode: _state.exposureMode,
      ev: _state.evBias,
      iso: _state.iso,
      shutterNs: _state.shutterNs,
    );
    await _platform.setWhiteBalance(
      auto: _state.wbAuto,
      kelvin: _state.kelvin,
      tint: _state.tint,
    );
    await _platform.setFocus(
      auto: _state.focusAuto,
      distanceNormalized: _state.focusNormalized,
    );
    await _platform.setFlashMode(_state.flashMode);
    await _platform.setZoom(_state.digitalZoom);
  }

  // ---------------------------------------------------------------------------
  // Settings & Onboarding
  // ---------------------------------------------------------------------------

  Future<void> updateSettings(CameraSettings next) async {
    final prev = _settings;
    _settings = next;
    _audioHaptics.updateSettings(_settings);

    if (next.keepScreenAwake != prev.keepScreenAwake) {
      unawaited(_applyKeepScreenAwake(next.keepScreenAwake));
    }
    if (next.volumeButtonShutter != prev.volumeButtonShutter) {
      unawaited(_platform.setVolumeShutterEnabled(next.volumeButtonShutter));
    }
    final prevTelemetry = prev.proModeEnabled || prev.showHistogram;
    final nextTelemetry = next.proModeEnabled || next.showHistogram;
    if (nextTelemetry != prevTelemetry) {
      unawaited(_platform.setTelemetryEnabled(nextTelemetry));
    }
    if (next.showHorizonLevel != prev.showHorizonLevel) {
      if (next.showHorizonLevel) {
        _tiltLighting.start();
      } else {
        _tiltLighting.stop();
      }
    }
    if (next.hdrMode != prev.hdrMode) {
      unawaited(_syncNativeLiveLook());
    }

    notifyListeners();
    await _safeSaveSettings();
  }

  Future<void> completeOnboarding() async {
    await updateSettings(_settings.copyWith(hasCompletedOnboarding: true));
  }

  Future<void> resetOnboarding() async {
    await updateSettings(_settings.copyWith(hasCompletedOnboarding: false));
  }

  // ---------------------------------------------------------------------------
  // Styles & Color Science
  // ---------------------------------------------------------------------------

  Future<void> selectStyle(String styleId) async {
    FilmStyle? target;
    for (final s in _styles) {
      if (s.id == styleId) {
        target = s;
        break;
      }
    }
    if (target == null) return;

    if (_settings.activeStyleId != target.id) {
      unawaited(_audioHaptics.playDialTick());
    }
    _settings = _settings.copyWith(activeStyleId: target.id);
    _state = _state.copyWith(styleIntensity: target.defaultIntensity);
    if (!_usesNativeLiveLook) {
      unawaited(_prewarmLut(target));
    }
    unawaited(_syncNativeLiveLook());

    notifyListeners();
    await _safeSaveSettings();
  }

  Future<void> _prewarmLut(FilmStyle style) async {
    try {
      await LutTextureCache.instance.getTexture(style);
    } catch (_) {}
  }

  void setStyleIntensity(double intensity) {
    final clamped = intensity.clamp(0.0, 1.0);
    if ((clamped - _state.styleIntensity).abs() < 0.001) return;
    _state = _state.copyWith(styleIntensity: clamped);
    unawaited(_syncNativeLiveLook());
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Exposure, Action Dial, & White Balance
  // ---------------------------------------------------------------------------

  void setExposureMode(ExposureMode mode) {
    if (_state.exposureMode == mode) return;
    unawaited(_audioHaptics.playSwitch(mode != ExposureMode.auto));

    var nextDialParam = _state.activeDialParam;
    switch (mode) {
      case ExposureMode.auto:
        if (nextDialParam == ActiveDialParam.shutter ||
            nextDialParam == ActiveDialParam.iso) {
          nextDialParam = ActiveDialParam.ev;
        }
      case ExposureMode.manual:
        if (nextDialParam == ActiveDialParam.ev) {
          nextDialParam = ActiveDialParam.shutter;
        }
      case ExposureMode.shutterPriority:
        nextDialParam = ActiveDialParam.shutter;
      case ExposureMode.isoPriority:
        nextDialParam = ActiveDialParam.iso;
    }

    _state = _state.copyWith(
      exposureMode: mode,
      activeDialParam: nextDialParam,
    );

    unawaited(_platform.setExposureMode(
      mode: mode,
      ev: _state.evBias,
      iso: _state.iso,
      shutterNs: _state.shutterNs,
    ));
    notifyListeners();
  }

  void setActiveDialParam(ActiveDialParam param) {
    if (_state.activeDialParam == param) return;
    unawaited(_audioHaptics.playDialTick());
    _state = _state.copyWith(activeDialParam: param);
    notifyListeners();
  }

  void stepActionDial(int delta) {
    if (delta == 0) return;
    unawaited(_audioHaptics.playDialTick());

    switch (_state.activeDialParam) {
      case ActiveDialParam.ev:
        final raw = (_state.evBias + delta * (1.0 / 3.0)).clamp(-3.0, 3.0);
        final snapped = (raw * 3.0).round() / 3.0;
        _state = _state.copyWith(evBias: snapped);
        unawaited(_platform.setExposureMode(
          mode: _state.exposureMode,
          ev: snapped,
          iso: _state.iso,
          shutterNs: _state.shutterNs,
        ));

      case ActiveDialParam.shutter:
        final stops = _shutterStopsNs
            .where((ns) => ns >= _state.exposureMinNs && ns <= _state.exposureMaxNs)
            .toList();
        final activeStops = stops.isEmpty ? [_state.shutterNs] : stops;
        var nearestIdx = 0;
        var bestDist = (activeStops[0] - _state.shutterNs).abs();
        for (var i = 1; i < activeStops.length; i++) {
          final dist = (activeStops[i] - _state.shutterNs).abs();
          if (dist < bestDist) {
            bestDist = dist;
            nearestIdx = i;
          }
        }
        final nextIdx = (nearestIdx + delta).clamp(0, activeStops.length - 1);
        final nextNs = activeStops[nextIdx];
        final nextMode = _state.exposureMode == ExposureMode.auto
            ? ExposureMode.shutterPriority
            : _state.exposureMode;
        _state = _state.copyWith(
          exposureMode: nextMode,
          shutterNs: nextNs,
          liveShutterNs: nextNs,
        );
        unawaited(_platform.setExposureMode(
          mode: nextMode,
          ev: _state.evBias,
          iso: _state.iso,
          shutterNs: nextNs,
        ));

      case ActiveDialParam.iso:
        final stops = _isoStops
            .where((iso) => iso >= _state.isoMin && iso <= _state.isoMax)
            .toList();
        final activeStops = stops.isEmpty ? [_state.iso] : stops;
        var nearestIdx = 0;
        var bestDist = (activeStops[0] - _state.iso).abs();
        for (var i = 1; i < activeStops.length; i++) {
          final dist = (activeStops[i] - _state.iso).abs();
          if (dist < bestDist) {
            bestDist = dist;
            nearestIdx = i;
          }
        }
        final nextIdx = (nearestIdx + delta).clamp(0, activeStops.length - 1);
        final nextIso = activeStops[nextIdx];
        final nextMode = _state.exposureMode == ExposureMode.auto
            ? ExposureMode.isoPriority
            : _state.exposureMode;
        _state = _state.copyWith(
          exposureMode: nextMode,
          iso: nextIso,
          liveIso: nextIso,
        );
        unawaited(_platform.setExposureMode(
          mode: nextMode,
          ev: _state.evBias,
          iso: nextIso,
          shutterNs: _state.shutterNs,
        ));

      case ActiveDialParam.wb:
        final nextKelvin = (_state.kelvin + delta * 100).clamp(2500, 9500);
        _state = _state.copyWith(wbAuto: false, kelvin: nextKelvin);
        unawaited(_platform.setWhiteBalance(
          auto: false,
          kelvin: nextKelvin,
          tint: _state.tint,
        ));
        unawaited(_syncNativeLiveLook());

      case ActiveDialParam.tint:
        final rawTint = (_state.tint + delta * 0.05).clamp(-1.0, 1.0);
        final nextTint = double.parse(rawTint.toStringAsFixed(2));
        _state = _state.copyWith(wbAuto: false, tint: nextTint);
        unawaited(_platform.setWhiteBalance(
          auto: false,
          kelvin: _state.kelvin,
          tint: nextTint,
        ));
        unawaited(_syncNativeLiveLook());
    }

    notifyListeners();
  }

  void setWhiteBalance({required bool auto, int? kelvin, double? tint}) {
    final nextKelvin = (kelvin ?? _state.kelvin).clamp(2500, 9500);
    final nextTint = (tint ?? _state.tint).clamp(-1.0, 1.0);
    _state = _state.copyWith(
      wbAuto: auto,
      kelvin: nextKelvin,
      tint: nextTint,
    );
    unawaited(_platform.setWhiteBalance(
      auto: auto,
      kelvin: nextKelvin,
      tint: nextTint,
    ));
    unawaited(_syncNativeLiveLook());
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Capture Mode, Flash, Timer, Bracket, Macro, Lens, Zoom, Focus, Grid
  // ---------------------------------------------------------------------------

  void setCaptureMode(CaptureMode mode) {
    if (_state.captureMode == mode || _state.isRecording) return;
    unawaited(_audioHaptics.playSwitch(mode == CaptureMode.video));
    _state = _state.copyWith(captureMode: mode);
    notifyListeners();
  }

  void cycleFlashMode() {
    if (!activeLens.hasFlash) {
      setFlashMode(FlashMode.off);
      return;
    }
    const modes = FlashMode.values;
    final next = modes[(modes.indexOf(_state.flashMode) + 1) % modes.length];
    setFlashMode(next);
  }

  void setFlashMode(FlashMode mode) {
    final effective = activeLens.hasFlash ? mode : FlashMode.off;
    unawaited(_audioHaptics.playSwitch(effective != FlashMode.off));
    _state = _state.copyWith(flashMode: effective);
    unawaited(_platform.setFlashMode(effective));
    notifyListeners();
  }

  void cycleTimerMode() {
    const modes = TimerMode.values;
    final next = modes[(modes.indexOf(_state.timerMode) + 1) % modes.length];
    unawaited(_audioHaptics.playSwitch(next != TimerMode.off));
    _state = _state.copyWith(timerMode: next);
    notifyListeners();
  }

  void cycleBracketMode() {
    const modes = BracketMode.values;
    final next = modes[(modes.indexOf(_state.bracketMode) + 1) % modes.length];
    unawaited(_audioHaptics.playSwitch(next != BracketMode.off));
    _state = _state.copyWith(bracketMode: next);
    notifyListeners();
  }

  void toggleMacro() {
    final nextMacro = !_state.macroEnabled;
    unawaited(_audioHaptics.playSwitch(nextMacro));
    final nextFocus = nextMacro ? 0.14 : 0.78;
    _lastHapticFocusValue = nextFocus;
    _state = _state.copyWith(
      macroEnabled: nextMacro,
      focusAuto: !nextMacro,
      focusNormalized: nextFocus,
    );
    unawaited(_platform.setFocus(
      auto: !nextMacro,
      distanceNormalized: nextFocus,
    ));
    notifyListeners();
  }

  Future<void> switchLens(String lensId) async {
    if (lensId == _activeLensId || _state.isRecording) return;
    CameraLensInfo? target;
    for (final l in _lenses) {
      if (l.id == lensId) {
        target = l;
        break;
      }
    }
    if (target == null) return;

    unawaited(_audioHaptics.playLensClunk());
    _activeLensId = target.id;
    final nextFlash = target.hasFlash ? _state.flashMode : FlashMode.off;

    if (!_isSyntheticMode) {
      final res = await _platform.switchLens(target.id);
      if (_disposed) return;
      if (res != null) {
        _photoPreviewWidth = math.max(1, res.previewWidth);
        _photoPreviewHeight = math.max(1, res.previewHeight);
        if (!_state.isRecording) {
          _previewWidth = _photoPreviewWidth;
          _previewHeight = _photoPreviewHeight;
        }
        _maxZoom = math.max(1.0, res.maxZoom);
        _supportsRaw = res.supportsRaw;
        _state = _state.copyWith(
          isoMin: res.isoMin,
          isoMax: res.isoMax,
          exposureMinNs: res.exposureMinNs,
          exposureMaxNs: res.exposureMaxNs,
          digitalZoom: 1.0,
          flashMode: nextFlash,
        );
        await _syncNativeControls();
        await _syncNativeLiveLook();
      } else {
        _state = _state.copyWith(digitalZoom: 1.0, flashMode: nextFlash);
      }
    } else {
      _supportsRaw = target.supportsRaw;
      _state = _state.copyWith(
        digitalZoom: 1.0,
        flashMode: nextFlash,
      );
    }

    if (!_disposed) {
      notifyListeners();
    }
  }

  void setDigitalZoom(double zoom) {
    final clamped = zoom.clamp(1.0, _maxZoom);
    if ((clamped - _state.digitalZoom).abs() < 0.005) return;
    _state = _state.copyWith(digitalZoom: clamped);
    unawaited(_platform.setZoom(clamped));
    notifyListeners();
  }

  void tapToFocus(Offset normalized) {
    final clamped = Offset(
      normalized.dx.clamp(0.0, 1.0),
      normalized.dy.clamp(0.0, 1.0),
    );
    _focusPointNormalized = clamped;
    _focusPulseId++;
    unawaited(_audioHaptics.playFocusTick());
    _state = _state.copyWith(
      focusAuto: true,
      macroEnabled: false,
    );
    unawaited(_platform.setFocus(
      auto: true,
      tapX: clamped.dx,
      tapY: clamped.dy,
    ));
    notifyListeners();
  }

  void setManualFocus(double normalized) {
    final clamped = normalized.clamp(0.0, 1.0);
    if ((clamped - _lastHapticFocusValue).abs() >= 0.04) {
      unawaited(_audioHaptics.playFocusTick());
      _lastHapticFocusValue = clamped;
    }
    _state = _state.copyWith(
      focusAuto: false,
      focusNormalized: clamped,
      macroEnabled: clamped <= 0.22,
    );
    unawaited(_platform.setFocus(
      auto: false,
      distanceNormalized: clamped,
    ));
    notifyListeners();
  }

  Future<void> toggleGridOverlay() async {
    const grids = GridOverlayType.values;
    final next = grids[(grids.indexOf(_settings.gridType) + 1) % grids.length];
    unawaited(_audioHaptics.playSwitch(next != GridOverlayType.none));
    await updateSettings(_settings.copyWith(gridType: next));
  }

  // ---------------------------------------------------------------------------
  // Photo Capture, Burst, Video Recording
  // ---------------------------------------------------------------------------

  Future<void> capturePhotoOrToggleVideo() async {
    if (_disposed) return;

    if (_state.captureMode == CaptureMode.video) {
      if (_state.isRecording) {
        await _stopVideoRecording();
      } else {
        await _startVideoRecording();
      }
      return;
    }

    // Cancel an in-progress self-timer countdown on second press.
    if (_countdownTimer != null) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      _state = _state.copyWith(countdownRemaining: 0);
      notifyListeners();
      return;
    }

    if (_state.isCapturing) return;

    if (_state.timerMode != TimerMode.off) {
      var remaining = _state.timerMode.seconds;
      _state = _state.copyWith(countdownRemaining: remaining);
      unawaited(_audioHaptics.playTimerBeep());
      notifyListeners();

      final completer = Completer<void>();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
        if (_disposed) {
          timer.cancel();
          if (!completer.isCompleted) completer.complete();
          return;
        }
        remaining--;
        if (remaining > 0) {
          _state = _state.copyWith(countdownRemaining: remaining);
          unawaited(_audioHaptics.playTimerBeep());
          notifyListeners();
        } else {
          timer.cancel();
          _countdownTimer = null;
          _state = _state.copyWith(countdownRemaining: 0);
          notifyListeners();
          await _executeStillCapture();
          if (!completer.isCompleted) completer.complete();
        }
      });
      return completer.future;
    }

    await _executeStillCapture();
  }

  void startBurst() {
    if (_disposed || _state.captureMode != CaptureMode.photo || _isBurstActive) return;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _isBurstActive = true;
    _state = _state.copyWith(burstCount: 0, countdownRemaining: 0);
    notifyListeners();

    unawaited(_runBurstLoop());
  }

  Future<void> _runBurstLoop() async {
    while (_isBurstActive && !_disposed) {
      if (!_state.isCapturing) {
        await _executeStillCapture(isBurstShot: true);
        if (_disposed || !_isBurstActive) break;
        _state = _state.copyWith(burstCount: _state.burstCount + 1);
        notifyListeners();
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  void stopBurst() {
    if (!_isBurstActive) return;
    _isBurstActive = false;
    _burstTimer?.cancel();
    _burstTimer = null;
    _state = _state.copyWith(burstCount: 0);
    if (_lastCapturedForReview != null && _settings.photoReviewSeconds > 0) {
      _scheduleReviewDismiss();
    }
    notifyListeners();
  }

  Future<void> _executeStillCapture({bool isBurstShot = false}) async {
    if (_disposed || _state.isCapturing) return;
    _state = _state.copyWith(isCapturing: true);
    notifyListeners();
    unawaited(_audioHaptics.playShutter());

    try {
      final style = activeStyle;
      final lens = activeLens;
      final recipe = _buildCaptureRecipe(style, lens);
      final offsets = isBurstShot ? const [0.0] : _state.bracketMode.evOffsets;

      final List<String> nativeSourcePaths = [];
      final List<Uint8List> syntheticSourceJpegs = [];
      final List<String?> rawDngPaths = [];
      int metaIso = _state.exposureMode == ExposureMode.auto ? _state.liveIso : _state.iso;
      int metaShutterNs =
          _state.exposureMode == ExposureMode.auto ? _state.liveShutterNs : _state.shutterNs;
      int metaKelvin = _state.kelvin;
      double metaAperture = 1.8;

      if (!_isSyntheticMode) {
        final nativeResult = await _platform.capturePhoto(
          saveDng: _settings.saveRawCopy && _supportsRaw,
          maxResolution: _settings.maxResolution,
          bracketEvOffsets: offsets,
        );
        if (nativeResult != null && nativeResult.paths.isNotEmpty) {
          metaIso = nativeResult.iso;
          metaShutterNs = nativeResult.shutterNs;
          metaKelvin = nativeResult.kelvin;
          metaAperture = nativeResult.aperture;
          for (var i = 0; i < nativeResult.paths.length; i++) {
            final path = nativeResult.paths[i];
            if (await FileStore.instance.exists(path)) {
              nativeSourcePaths.add(path);
              rawDngPaths.add(
                i < nativeResult.rawPaths.length ? nativeResult.rawPaths[i] : null,
              );
            }
          }
        }
      }

      if (nativeSourcePaths.isEmpty) {
        final captureW = _settings.maxResolution ? 960 : 720;
        final captureH = _settings.maxResolution ? 1280 : 960;
        for (final evOffset in offsets) {
          final jpeg = await SyntheticSensor.captureJpegAsync(
            SyntheticCaptureInput(
              width: captureW,
              height: captureH,
              zoomFactor: _state.digitalZoom,
              focusNormalized: _state.focusNormalized,
              evOffset: _state.evBias + evOffset,
              kelvin: _state.kelvin,
              lensRole: lens.role,
              macroEnabled: _state.macroEnabled,
            ),
          );
          syntheticSourceJpegs.add(jpeg);
          rawDngPaths.add(null);
        }
      }

      PhotoEntry? lastSavedEntry;
      CubeLut? cachedLut;
      final totalShots = nativeSourcePaths.isNotEmpty
          ? nativeSourcePaths.length
          : syntheticSourceJpegs.length;

      for (var i = 0; i < totalShots; i++) {
        if (_disposed) return;

        final now = DateTime.now();
        final id = 'photo_${now.microsecondsSinceEpoch}_$i';
        late final String origPath;
        late final String renderedPath;
        late final int outWidth;
        late final int outHeight;
        var gradedNatively = false;

        if (nativeSourcePaths.isNotEmpty) {
          origPath = await FileStore.instance.persistFileFromPath(
            nativeSourcePaths[i],
            'photos/${id}_orig.jpg',
          );
          final appDir = await FileStore.instance.getAppDirPath();
          final targetPath = '$appDir/photos/${id}_edit.jpg';
          if (!origPath.startsWith('mem://') && !targetPath.startsWith('mem://')) {
            final lutKey = _lutKeyForStyle(style);
            Uint8List? lutRgbaBytes;
            if (lutKey != 'zero' && !_uploadedNativeLutKeys.contains(lutKey)) {
              try {
                final floatList = await LutTextureCache.instance.getCubeRgbaFloat32(style);
                lutRgbaBytes = floatList.buffer.asUint8List(
                  floatList.offsetInBytes,
                  floatList.lengthInBytes,
                );
              } catch (_) {}
            }
            final intensity = _state.styleIntensity.clamp(0.0, 1.0);
            final graded = await _platform.gradeStillImage(
              sourcePath: origPath,
              targetPath: targetPath,
              lutKey: lutKey,
              lutSize: 33,
              lutRgbaBytes: lutRgbaBytes,
              intensity: intensity,
              contrast: recipe.contrast,
              saturation: recipe.saturation,
              temperature: recipe.temperature,
              tint: recipe.tint,
              vignette: recipe.vignette * intensity,
              highlights: recipe.highlights,
              shadows: recipe.shadows,
              exposure: recipe.exposure,
            );
            if (graded != null && await FileStore.instance.exists(targetPath)) {
              if (lutKey != 'zero' && lutRgbaBytes != null) {
                _uploadedNativeLutKeys.add(lutKey);
              }
              renderedPath = targetPath;
              outWidth = graded['width']!;
              outHeight = graded['height']!;
              gradedNatively = true;
            }
          }
        }

        if (!gradedNatively) {
          Uint8List? rawBytes;
          if (nativeSourcePaths.isNotEmpty) {
            rawBytes = await FileStore.instance.readBytes(origPath);
            if (rawBytes == null) continue;
          } else {
            rawBytes = syntheticSourceJpegs[i];
            origPath = await FileStore.instance.writeBytes('photos/${id}_orig.jpg', rawBytes);
          }

          cachedLut ??= await LutTextureCache.instance.getLut(style);
          final processed = await PhotoProcessor.processAsync(
            PhotoProcessRequest(
              sourceBytes: rawBytes,
              recipe: recipe,
              lutSize: cachedLut.size,
              lutData: cachedLut.data,
              embedExifRecipe: _settings.embedExifRecipe,
            ),
          );
          renderedPath = await FileStore.instance.writeBytes(
            'photos/${id}_edit.jpg',
            processed.jpegBytes,
          );
          outWidth = processed.width;
          outHeight = processed.height;
        }

        String? savedDngPath;
        final nativeDng = rawDngPaths[i];
        if (nativeDng != null && nativeDng.isNotEmpty) {
          savedDngPath = await FileStore.instance.persistFileFromPath(
            nativeDng,
            'photos/${id}_raw.dng',
          );
        }

        if (_settings.saveToAlbum &&
            _canExportToGallery &&
            !renderedPath.startsWith('mem://')) {
          await _exportToGallery(renderedPath, isVideo: false);
        }

        final entry = PhotoEntry(
          id: id,
          mediaType: MediaType.photo,
          originalPath: origPath,
          renderedPath: renderedPath,
          rawDngPath: savedDngPath,
          capturedAt: now,
          lensLabel: lens.label,
          width: outWidth,
          height: outHeight,
          iso: metaIso,
          shutterDisplay: _formatShutter(metaShutterNs),
          kelvin: metaKelvin,
          aperture: metaAperture,
          focalLengthMm: lens.equiv35mm,
          pipelineName: _settings.pipeline.label,
          recipe: recipe,
        );

        _filmRoll.insert(0, entry);
        await _safeIncrementActivity();
        lastSavedEntry = entry;
      }

      await _safeSaveFilmRoll();

      if (lastSavedEntry != null && _settings.photoReviewSeconds != 0) {
        _lastCapturedForReview = lastSavedEntry;
        if (!isBurstShot && _settings.photoReviewSeconds > 0) {
          _scheduleReviewDismiss();
        }
      }
    } finally {
      _state = _state.copyWith(isCapturing: false);
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  PhotoEditRecipe _buildCaptureRecipe(FilmStyle style, CameraLensInfo lens) {
    final cropAspectLabel = _settings.aspectRatio == CaptureAspectRatio.ratio4x3
        ? 'Original'
        : _settings.aspectRatio.label;
    return PhotoEditRecipe(
      styleId: style.id,
      styleName: style.name,
      lutIntensity: _state.styleIntensity,
      exposure: 0.0,
      contrast: style.contrast,
      highlights: _settings.hdrMode.highlightRecovery,
      shadows: _settings.hdrMode.shadowLift,
      temperature: style.temperature,
      tint: style.tint,
      saturation: style.saturation,
      vibrance: 0.0,
      grainAmount: style.grainAmount,
      grainSize: style.grainSize,
      halation: style.halation,
      vignette: style.vignette,
      flipHorizontal: lens.facing == 'front' && _settings.mirrorFrontCamera,
      cropAspectLabel: cropAspectLabel,
    );
  }

  void _scheduleReviewDismiss() {
    _reviewTimer?.cancel();
    final seconds = _settings.photoReviewSeconds;
    if (seconds <= 0) return;
    _reviewTimer = Timer(Duration(seconds: seconds), dismissPhotoReview);
  }

  Future<void> _startVideoRecording() async {
    if (_disposed || _state.isRecording) return;

    final isTestEnv = _isRunningInTestEnvironment();
    if (!_isSyntheticMode && _settings.videoRecordAudio && !isTestEnv) {
      try {
        final micStatus = await Permission.microphone.status;
        if (!micStatus.isGranted) {
          await Permission.microphone.request();
        }
      } catch (_) {}
    }

    unawaited(_audioHaptics.playVideoStart());
    _state = _state.copyWith(
      isRecording: true,
      recordingDurationMs: 0,
      audioPeakLevel: 0.0,
    );
    notifyListeners();

    if (!_isSyntheticMode) {
      final width = _settings.video4k ? 3840 : 1920;
      final height = _settings.video4k ? 2160 : 1080;
      final started = await _platform.startVideoRecording(
        fps: _settings.videoFps,
        width: width,
        height: height,
        recordAudio: _settings.videoRecordAudio,
      );
      if (started) {
        _previewWidth = height;
        _previewHeight = width;
        if (!_disposed) notifyListeners();
      } else if (!_disposed) {
        _state = _state.copyWith(isRecording: false);
        notifyListeners();
      }
    } else if (!isTestEnv) {
      _syntheticVideoTimer?.cancel();
      final rng = math.Random();
      _syntheticVideoTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (_disposed || !_state.isRecording) return;
        _state = _state.copyWith(
          recordingDurationMs: _state.recordingDurationMs + 100,
          audioPeakLevel:
              _settings.videoRecordAudio ? (0.14 + rng.nextDouble() * 0.45) : 0.0,
        );
        notifyListeners();
      });
    }
  }

  Future<void> _stopVideoRecording() async {
    if (_disposed || !_state.isRecording) return;
    _syntheticVideoTimer?.cancel();
    _syntheticVideoTimer = null;
    unawaited(_audioHaptics.playVideoStop());

    String videoPath = '';
    int durationMs = _state.recordingDurationMs;

    if (!_isSyntheticMode) {
      final res = await _platform.stopVideoRecording();
      if (res != null) {
        videoPath = res.path;
        if (res.durationMs > 0) {
          durationMs = res.durationMs;
        }
      }
      _previewWidth = _photoPreviewWidth;
      _previewHeight = _photoPreviewHeight;
    }

    final lens = activeLens;
    final style = activeStyle;
    final recipe = _buildCaptureRecipe(style, lens);
    final lut = await LutTextureCache.instance.getLut(style);

    // Render a graded poster thumbnail so Film Roll displays video previews cleanly.
    final posterRaw = await SyntheticSensor.captureJpegAsync(
      SyntheticCaptureInput(
        width: 480,
        height: 640,
        zoomFactor: _state.digitalZoom,
        focusNormalized: _state.focusNormalized,
        evOffset: _state.evBias,
        kelvin: _state.kelvin,
        lensRole: lens.role,
        macroEnabled: _state.macroEnabled,
      ),
    );
    final processedPoster = await PhotoProcessor.processAsync(
      PhotoProcessRequest(
        sourceBytes: posterRaw,
        recipe: recipe,
        lutSize: lut.size,
        lutData: lut.data,
        embedExifRecipe: false,
      ),
    );

    final now = DateTime.now();
    final id = 'video_${now.microsecondsSinceEpoch}';
    final posterPath = await FileStore.instance.writeBytes(
      'videos/${id}_poster.jpg',
      processedPoster.jpegBytes,
    );
    String persistentVideoPath = '';
    if (videoPath.isNotEmpty) {
      final lower = videoPath.toLowerCase();
      final ext = lower.endsWith('.mp4') ? 'mp4' : 'mov';
      persistentVideoPath = await FileStore.instance.persistFileFromPath(
        videoPath,
        'videos/$id.$ext',
      );
    }
    final savedVideoPath =
        persistentVideoPath.isNotEmpty ? persistentVideoPath : posterPath;

    if (_settings.saveToAlbum &&
        persistentVideoPath.isNotEmpty &&
        _canExportToGallery &&
        !persistentVideoPath.startsWith('mem://')) {
      await _exportToGallery(persistentVideoPath, isVideo: true);
    }

    final entry = PhotoEntry(
      id: id,
      mediaType: MediaType.video,
      originalPath: savedVideoPath,
      renderedPath: posterPath,
      capturedAt: now,
      lensLabel: lens.label,
      width: _settings.video4k ? 3840 : 1920,
      height: _settings.video4k ? 2160 : 1080,
      durationMs: math.max(100, durationMs),
      iso: _state.exposureMode == ExposureMode.auto ? _state.liveIso : _state.iso,
      shutterDisplay: _formatShutter(_state.liveShutterNs),
      kelvin: _state.kelvin,
      focalLengthMm: lens.equiv35mm,
      pipelineName: _settings.pipeline.label,
      recipe: recipe,
    );

    _filmRoll.insert(0, entry);
    await _safeIncrementActivity();
    await _safeSaveFilmRoll();

    _state = _state.copyWith(
      isRecording: false,
      recordingDurationMs: 0,
      audioPeakLevel: 0.0,
    );
    if (!_disposed) {
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Photo Review, Film Roll & Photo Lab
  // ---------------------------------------------------------------------------

  void dismissPhotoReview() {
    _reviewTimer?.cancel();
    _reviewTimer = null;
    if (_lastCapturedForReview != null) {
      _lastCapturedForReview = null;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  Future<void> deletePhoto(PhotoEntry entry) async {
    _filmRoll.removeWhere((p) => p.id == entry.id);
    if (_lastCapturedForReview?.id == entry.id) {
      _reviewTimer?.cancel();
      _reviewTimer = null;
      _lastCapturedForReview = null;
    }

    try {
      await FileStore.instance.deleteFile(entry.originalPath);
      if (entry.renderedPath != entry.originalPath) {
        await FileStore.instance.deleteFile(entry.renderedPath);
      }
      if (entry.rawDngPath != null && entry.rawDngPath!.isNotEmpty) {
        await FileStore.instance.deleteFile(entry.rawDngPath!);
      }
    } catch (_) {}

    await _safeSaveFilmRoll();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> toggleFavorite(PhotoEntry entry) async {
    final idx = _filmRoll.indexWhere((p) => p.id == entry.id);
    if (idx < 0) return;

    final updated = _filmRoll[idx].copyWith(isFavorite: !_filmRoll[idx].isFavorite);
    _filmRoll[idx] = updated;
    if (_lastCapturedForReview?.id == updated.id) {
      _lastCapturedForReview = updated;
    }
    unawaited(_audioHaptics.playSwitch(updated.isFavorite));

    notifyListeners();
    await _safeSaveFilmRoll();
  }

  Future<PhotoEntry?> saveLabEdits(
    PhotoEntry entry,
    PhotoEditRecipe recipe, {
    bool exportToGallery = false,
  }) async {
    var origBytes = await FileStore.instance.readBytes(entry.originalPath);
    origBytes ??= await FileStore.instance.readBytes(entry.renderedPath);
    if (origBytes == null) return null;

    final style = _styles.firstWhere(
      (s) => s.id == recipe.styleId,
      orElse: () => activeStyle,
    );
    final lut = await LutTextureCache.instance.getLut(style);

    final processed = await PhotoProcessor.processAsync(
      PhotoProcessRequest(
        sourceBytes: origBytes,
        recipe: recipe,
        lutSize: lut.size,
        lutData: lut.data,
        embedExifRecipe: _settings.embedExifRecipe,
      ),
    );

    final newRenderedPath = await FileStore.instance.writeBytes(
      'photos/${entry.id}_edit_${DateTime.now().millisecondsSinceEpoch}.jpg',
      processed.jpegBytes,
    );

    if (entry.renderedPath != entry.originalPath &&
        entry.renderedPath != newRenderedPath) {
      try {
        await FileStore.instance.deleteFile(entry.renderedPath);
      } catch (_) {}
    }

    final updated = entry.copyWith(
      renderedPath: newRenderedPath,
      width: processed.width,
      height: processed.height,
      recipe: recipe,
    );

    final idx = _filmRoll.indexWhere((p) => p.id == entry.id);
    if (idx >= 0) {
      _filmRoll[idx] = updated;
    } else {
      _filmRoll.insert(0, updated);
    }
    if (_lastCapturedForReview?.id == updated.id) {
      _lastCapturedForReview = updated;
    }

    if (exportToGallery &&
        _canExportToGallery &&
        !newRenderedPath.startsWith('mem://')) {
      await _exportToGallery(newRenderedPath, isVideo: false);
    }

    await _safeSaveFilmRoll();
    if (!_disposed) {
      notifyListeners();
    }
    return updated;
  }

  bool get _canExportToGallery =>
      !kIsWeb && (galleryExporter != null || !_isRunningInTestEnvironment());

  Future<bool> _exportToGallery(String path, {required bool isVideo}) async {
    _lastGalleryExportError = null;
    try {
      if (galleryExporter != null) {
        await galleryExporter!(path, album: 'Kinetik', isVideo: isVideo);
      } else if (isVideo) {
        await Gal.putVideo(path, album: 'Kinetik');
      } else {
        await Gal.putImage(path, album: 'Kinetik');
      }
      _lastGalleryExportSucceeded = true;
      return true;
    } catch (e) {
      _lastGalleryExportSucceeded = false;
      _lastGalleryExportError = e.toString();
      return false;
    }
  }

  Future<PhotoEntry?> importPhotoToLab(Uint8List bytes, String name) async {
    try {
      const neutralRecipe = PhotoEditRecipe(
        styleId: 'zero',
        styleName: 'Zero',
        lutIntensity: 0.0,
        grainAmount: 0.0,
        vignette: 0.0,
      );
      final identity = CubeLut.identity(title: 'Zero');
      final processed = await PhotoProcessor.processAsync(
        PhotoProcessRequest(
          sourceBytes: bytes,
          recipe: neutralRecipe,
          lutSize: identity.size,
          lutData: identity.data,
          embedExifRecipe: _settings.embedExifRecipe,
        ),
      );

      final now = DateTime.now();
      final id = 'import_${now.microsecondsSinceEpoch}';
      final origPath =
          await FileStore.instance.writeBytes('photos/${id}_orig.jpg', bytes);
      final renderedPath = await FileStore.instance.writeBytes(
        'photos/${id}_edit.jpg',
        processed.jpegBytes,
      );

      final entry = PhotoEntry(
        id: id,
        mediaType: MediaType.photo,
        originalPath: origPath,
        renderedPath: renderedPath,
        capturedAt: now,
        lensLabel: name.trim().isNotEmpty ? 'IMPORT' : 'LAB',
        width: processed.width,
        height: processed.height,
        pipelineName: 'Imported',
        recipe: neutralRecipe,
      );

      _filmRoll.insert(0, entry);
      await _safeSaveFilmRoll();
      if (!_disposed) {
        notifyListeners();
      }
      return entry;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Film Style & LUT Management
  // ---------------------------------------------------------------------------

  Future<void> reorderStyles(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _styles.length) return;
    var targetIndex = newIndex;
    if (targetIndex > oldIndex) targetIndex -= 1;
    targetIndex = targetIndex.clamp(0, _styles.length - 1);
    if (oldIndex == targetIndex) return;

    final moved = _styles.removeAt(oldIndex);
    _styles.insert(targetIndex, moved);
    for (var i = 0; i < _styles.length; i++) {
      _styles[i] = _styles[i].copyWith(sortOrder: i);
    }

    unawaited(_audioHaptics.playDialTick());
    notifyListeners();
    await _safeSaveStyles();
  }

  Future<void> updateStyle(FilmStyle style) async {
    final idx = _styles.indexWhere((s) => s.id == style.id);
    if (idx < 0) return;

    _styles[idx] = style;
    LutTextureCache.instance.invalidate(style.id);
    _uploadedNativeLutKeys.removeWhere((k) => k.startsWith('custom:${style.id}:'));
    if (style.id == _settings.activeStyleId) {
      unawaited(_syncNativeLiveLook());
    }
    notifyListeners();
    await _safeSaveStyles();
  }

  Future<void> addCustomStyle(FilmStyle style) async {
    final normalized = style.copyWith(
      isBuiltIn: false,
      sortOrder: _styles.length,
    );
    _styles.add(normalized);
    notifyListeners();
    await _safeSaveStyles();
  }

  Future<void> deleteCustomStyle(String id) async {
    final idx = _styles.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final target = _styles[idx];
    if (target.isBuiltIn) return;

    _styles.removeAt(idx);
    LutTextureCache.instance.invalidate(id);
    _uploadedNativeLutKeys.removeWhere((k) => k.startsWith('custom:$id:'));

    if (target.customLutFilePath != null && target.customLutFilePath!.isNotEmpty) {
      try {
        await FileStore.instance.deleteFile(target.customLutFilePath!);
      } catch (_) {}
    }

    for (var i = 0; i < _styles.length; i++) {
      _styles[i] = _styles[i].copyWith(sortOrder: i);
    }

    if (_settings.activeStyleId == id && _styles.isNotEmpty) {
      await selectStyle(_styles.first.id);
    } else {
      notifyListeners();
    }
    await _safeSaveStyles();
  }

  Future<FilmStyle> importCubeLut(String rawCube, String name) async {
    final fallbackName = name.trim().isNotEmpty ? name.trim() : 'Custom LUT';
    final parsed = CubeLutParser.parse(rawCube, fallbackTitle: fallbackName);

    final id = 'lut_${DateTime.now().microsecondsSinceEpoch}';
    final savedPath = await FileStore.instance.writeText(
      'luts/$id.cube',
      parsed.toCubeString(),
    );

    final displayName = parsed.title.trim().isNotEmpty ? parsed.title.trim() : fallbackName;
    final style = FilmStyle(
      id: id,
      name: displayName,
      subtitle: 'Imported 3D .cube LUT',
      category: StyleCategory.creative,
      pipColorValue: 0xFF5AC8FA,
      builtInLutKey: 'zero',
      customLutFilePath: savedPath,
      isBuiltIn: false,
      isCustomRecipe: false,
      visibleOnDial: true,
      sortOrder: _styles.length,
      defaultIntensity: 1.0,
      grainAmount: 0.08,
      vignette: 0.06,
      contrast: 1.0,
    );

    _styles.add(style);
    await _safeSaveStyles();
    await selectStyle(style.id);
    return style;
  }

  // ---------------------------------------------------------------------------
  // Studio Hardware Customization & Lab Clipboard
  // ---------------------------------------------------------------------------

  Future<void> selectColorway(String id) async {
    unawaited(_audioHaptics.playSwitch(true));
    await updateSettings(_settings.copyWith(activeColorwayId: id));
  }

  Future<void> saveCustomColorway(CameraColorway colorway) async {
    final saved = colorway.copyWith(isCustom: true);
    final idx = _customColorways.indexWhere((c) => c.id == saved.id);
    if (idx >= 0) {
      _customColorways[idx] = saved;
    } else {
      _customColorways.add(saved);
    }
    await _safeSaveCustomColorways();
    await updateSettings(_settings.copyWith(activeColorwayId: saved.id));
  }

  Future<void> toggleSticker(String stickerId) async {
    final next = List<String>.from(_settings.stickerIds);
    final added = !next.contains(stickerId);
    if (added) {
      next.add(stickerId);
    } else {
      next.remove(stickerId);
    }
    unawaited(_audioHaptics.playSwitch(added));
    await updateSettings(_settings.copyWith(stickerIds: next));
  }

  void setCopiedLabRecipe(PhotoEditRecipe? recipe) {
    _copiedLabRecipe = recipe;
    notifyListeners();
  }

  String _formatShutter(int ns) {
    if (ns >= 900000000) {
      return '${(ns / 1000000000.0).toStringAsFixed(1)}s';
    }
    final denom = (1000000000.0 / math.max(1, ns)).round().clamp(2, 71000);
    return '1/${denom}s';
  }

  @override
  void dispose() {
    _disposed = true;
    _isBurstActive = false;
    _syntheticTimer?.cancel();
    _reviewTimer?.cancel();
    _countdownTimer?.cancel();
    _burstTimer?.cancel();
    _syntheticVideoTimer?.cancel();
    _telemetrySub?.cancel();

    _syntheticFrame?.dispose();
    _syntheticFrame = null;
    _pendingDisposeFrame?.dispose();
    _pendingDisposeFrame = null;

    _tiltLighting.dispose();
    telemetryNotifier.dispose();
    unawaited(_platform.dispose());
    super.dispose();
  }
}
