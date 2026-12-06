enum ExposureMode {
  auto('A', 'Auto'),
  manual('M', 'Manual'),
  shutterPriority('Tv', 'Shutter Priority'),
  isoPriority('Sv', 'ISO Priority');

  const ExposureMode(this.shortLabel, this.fullLabel);
  final String shortLabel;
  final String fullLabel;
}

enum CaptureMode {
  photo('PHOTO'),
  video('VIDEO');

  const CaptureMode(this.label);
  final String label;
}

enum ActiveDialParam {
  ev('EV'),
  shutter('SHUTTER'),
  iso('ISO'),
  wb('WB'),
  tint('TINT');

  const ActiveDialParam(this.label);
  final String label;
}

enum FlashMode {
  off('OFF'),
  auto('AUTO'),
  on('ON'),
  torch('TORCH');

  const FlashMode(this.label);
  final String label;
}

enum TimerMode {
  off('OFF', 0),
  threeSec('3s', 3),
  tenSec('10s', 10);

  const TimerMode(this.label, this.seconds);
  final String label;
  final int seconds;
}

enum BracketMode {
  off('AEB OFF', [0.0]),
  pm1('±1 EV', [-1.0, 0.0, 1.0]),
  pm2('±2 EV', [-2.0, 0.0, 2.0]);

  const BracketMode(this.label, this.evOffsets);
  final String label;
  final List<double> evOffsets;
}

class CameraLensInfo {
  const CameraLensInfo({
    required this.id,
    required this.facing,
    required this.role,
    required this.label,
    required this.focalLengthMm,
    required this.equiv35mm,
    required this.zoomFactor,
    this.supportsRaw = true,
    this.hasFlash = true,
    this.minFocusDistance = 10.0,
  });

  final String id;
  final String facing; // back | front
  final String role; // ultraWide | wide | telephoto | front
  final String label; // 0.5x | 1x | 3x | FRONT
  final double focalLengthMm;
  final int equiv35mm;
  final double zoomFactor;
  final bool supportsRaw;
  final bool hasFlash;
  final double minFocusDistance;

  factory CameraLensInfo.fromMap(Map<String, dynamic> map) => CameraLensInfo(
        id: (map['id'] as String?) ?? '0',
        facing: (map['facing'] as String?) ?? 'back',
        role: (map['role'] as String?) ?? 'wide',
        label: (map['label'] as String?) ?? '1x',
        focalLengthMm: (map['focalLengthMm'] as num?)?.toDouble() ?? 4.2,
        equiv35mm: (map['equiv35mm'] as int?) ?? 24,
        zoomFactor: (map['zoomFactor'] as num?)?.toDouble() ?? 1.0,
        supportsRaw: (map['supportsRaw'] as bool?) ?? true,
        hasFlash: (map['hasFlash'] as bool?) ?? true,
        minFocusDistance: (map['minFocusDistance'] as num?)?.toDouble() ?? 10.0,
      );

  static const List<CameraLensInfo> syntheticDefaults = [
    CameraLensInfo(
      id: 'sim_uw',
      facing: 'back',
      role: 'ultraWide',
      label: '0.5x',
      focalLengthMm: 2.2,
      equiv35mm: 13,
      zoomFactor: 0.5,
      minFocusDistance: 14.0,
    ),
    CameraLensInfo(
      id: 'sim_wide',
      facing: 'back',
      role: 'wide',
      label: '1x',
      focalLengthMm: 6.8,
      equiv35mm: 24,
      zoomFactor: 1.0,
      minFocusDistance: 9.0,
    ),
    CameraLensInfo(
      id: 'sim_tele',
      facing: 'back',
      role: 'telephoto',
      label: '3x',
      focalLengthMm: 18.5,
      equiv35mm: 77,
      zoomFactor: 3.0,
      minFocusDistance: 3.0,
    ),
    CameraLensInfo(
      id: 'sim_front',
      facing: 'front',
      role: 'front',
      label: 'FRONT',
      focalLengthMm: 2.7,
      equiv35mm: 23,
      zoomFactor: 1.0,
      supportsRaw: false,
      hasFlash: false,
      minFocusDistance: 5.0,
    ),
  ];
}

class LiveHistogram {
  const LiveHistogram({
    required this.luma,
    required this.red,
    required this.green,
    required this.blue,
    this.highlightClipPct = 0.0,
    this.shadowClipPct = 0.0,
  });

  final List<double> luma;
  final List<double> red;
  final List<double> green;
  final List<double> blue;
  final double highlightClipPct;
  final double shadowClipPct;

  static final LiveHistogram empty = LiveHistogram(
    luma: List<double>.filled(32, 0.15),
    red: List<double>.filled(32, 0.12),
    green: List<double>.filled(32, 0.14),
    blue: List<double>.filled(32, 0.11),
  );
}

class ShootingState {
  const ShootingState({
    this.captureMode = CaptureMode.photo,
    this.exposureMode = ExposureMode.auto,
    this.activeDialParam = ActiveDialParam.ev,
    this.flashMode = FlashMode.off,
    this.timerMode = TimerMode.off,
    this.bracketMode = BracketMode.off,
    this.evBias = 0.0,
    this.iso = 200,
    this.shutterNs = 8333333,
    this.wbAuto = true,
    this.kelvin = 5500,
    this.tint = 0.0,
    this.focusAuto = true,
    this.focusNormalized = 0.78, // 0.0 = macro, 1.0 = infinity
    this.macroEnabled = false,
    this.digitalZoom = 1.0,
    this.isoMin = 50,
    this.isoMax = 6400,
    this.exposureMinNs = 14084, // ~1/71000s
    this.exposureMaxNs = 1000000000, // 1s
    this.isRecording = false,
    this.recordingDurationMs = 0,
    this.audioPeakLevel = 0.0,
    this.countdownRemaining = 0,
    this.burstCount = 0,
    this.isCapturing = false,
    this.styleIntensity = 0.92,
    this.liveIso = 125,
    this.liveShutterNs = 8333333,
  });

  final CaptureMode captureMode;
  final ExposureMode exposureMode;
  final ActiveDialParam activeDialParam;
  final FlashMode flashMode;
  final TimerMode timerMode;
  final BracketMode bracketMode;
  final double evBias;
  final int iso;
  final int shutterNs;
  final bool wbAuto;
  final int kelvin;
  final double tint;
  final bool focusAuto;
  final double focusNormalized;
  final bool macroEnabled;
  final double digitalZoom;
  final int isoMin;
  final int isoMax;
  final int exposureMinNs;
  final int exposureMaxNs;
  final bool isRecording;
  final int recordingDurationMs;
  final double audioPeakLevel;
  final int countdownRemaining;
  final int burstCount;
  final bool isCapturing;
  final double styleIntensity;
  final int liveIso;
  final int liveShutterNs;

  String get shutterFormatted {
    final ns = exposureMode == ExposureMode.auto ? liveShutterNs : shutterNs;
    if (ns >= 900000000) {
      return '${(ns / 1000000000.0).toStringAsFixed(1)}s';
    }
    final denom = (1000000000.0 / ns).round().clamp(2, 71000);
    return '1/$denom';
  }

  String get focusDistanceLabel {
    if (focusAuto && !macroEnabled) return 'AF';
    if (focusNormalized >= 0.96) return '∞';
    // Exponential map from 0.08m to 12.0m
    final meters = 0.08 * (1.0 + focusNormalized * focusNormalized * 120.0);
    if (meters < 1.0) return '${(meters * 100).round()}cm';
    return '${meters.toStringAsFixed(1)}m';
  }

  ShootingState copyWith({
    CaptureMode? captureMode,
    ExposureMode? exposureMode,
    ActiveDialParam? activeDialParam,
    FlashMode? flashMode,
    TimerMode? timerMode,
    BracketMode? bracketMode,
    double? evBias,
    int? iso,
    int? shutterNs,
    bool? wbAuto,
    int? kelvin,
    double? tint,
    bool? focusAuto,
    double? focusNormalized,
    bool? macroEnabled,
    double? digitalZoom,
    int? isoMin,
    int? isoMax,
    int? exposureMinNs,
    int? exposureMaxNs,
    bool? isRecording,
    int? recordingDurationMs,
    double? audioPeakLevel,
    int? countdownRemaining,
    int? burstCount,
    bool? isCapturing,
    double? styleIntensity,
    int? liveIso,
    int? liveShutterNs,
  }) {
    return ShootingState(
      captureMode: captureMode ?? this.captureMode,
      exposureMode: exposureMode ?? this.exposureMode,
      activeDialParam: activeDialParam ?? this.activeDialParam,
      flashMode: flashMode ?? this.flashMode,
      timerMode: timerMode ?? this.timerMode,
      bracketMode: bracketMode ?? this.bracketMode,
      evBias: evBias ?? this.evBias,
      iso: iso ?? this.iso,
      shutterNs: shutterNs ?? this.shutterNs,
      wbAuto: wbAuto ?? this.wbAuto,
      kelvin: kelvin ?? this.kelvin,
      tint: tint ?? this.tint,
      focusAuto: focusAuto ?? this.focusAuto,
      focusNormalized: focusNormalized ?? this.focusNormalized,
      macroEnabled: macroEnabled ?? this.macroEnabled,
      digitalZoom: digitalZoom ?? this.digitalZoom,
      isoMin: isoMin ?? this.isoMin,
      isoMax: isoMax ?? this.isoMax,
      exposureMinNs: exposureMinNs ?? this.exposureMinNs,
      exposureMaxNs: exposureMaxNs ?? this.exposureMaxNs,
      isRecording: isRecording ?? this.isRecording,
      recordingDurationMs: recordingDurationMs ?? this.recordingDurationMs,
      audioPeakLevel: audioPeakLevel ?? this.audioPeakLevel,
      countdownRemaining: countdownRemaining ?? this.countdownRemaining,
      burstCount: burstCount ?? this.burstCount,
      isCapturing: isCapturing ?? this.isCapturing,
      styleIntensity: styleIntensity ?? this.styleIntensity,
      liveIso: liveIso ?? this.liveIso,
      liveShutterNs: liveShutterNs ?? this.liveShutterNs,
    );
  }
}
