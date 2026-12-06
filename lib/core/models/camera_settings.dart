import 'dart:convert';

enum ProcessingPipeline {
  superRaw('NaturalRAW', 'Natural grain, filmic highlight rolloff, zero AI'),
  proRaw('ProRAW', 'Balanced high-dynamic-range sensor tone'),
  basic('Basic', 'Clean standard camera processing');

  const ProcessingPipeline(this.label, this.description);
  final String label;
  final String description;
}

enum HdrMode {
  off('Off', 0.0, 0.0),
  low('Low', -0.25, 0.15),
  medium('Medium', -0.55, 0.30),
  high('High', -0.85, 0.48);

  const HdrMode(this.label, this.highlightRecovery, this.shadowLift);
  final String label;
  final double highlightRecovery;
  final double shadowLift;
}

enum CaptureAspectRatio {
  ratio4x3('4:3', 4.0 / 3.0),
  ratio3x2('3:2', 3.0 / 2.0),
  ratio16x9('16:9', 16.0 / 9.0),
  ratio1x1('1:1', 1.0),
  ratio65x24('65:24', 65.0 / 24.0); // XPan panoramic cinema!

  const CaptureAspectRatio(this.label, this.portraitNumeratorOverDenominator);
  final String label;
  // Width / Height in portrait orientation is inverse of 4:3 etc.
  final double portraitNumeratorOverDenominator;

  double get previewAspectPortrait => 1.0 / portraitNumeratorOverDenominator;
}

enum GridOverlayType {
  none('Off'),
  ruleOfThirds('Rule of Thirds'),
  square('Square Center'),
  goldenRatio('Golden Ratio'),
  diagonal('Diagonal');

  const GridOverlayType(this.label);
  final String label;
}

enum SoundPack {
  leicaM('Leica M Rangefinder'),
  contaxT2('Contax T2 Point & Shoot'),
  hasselblad('Hasselblad Medium Format'),
  silentStudio('Soft Studio');

  const SoundPack(this.label);
  final String label;
}

class CameraSettings {
  const CameraSettings({
    this.hasCompletedOnboarding = false,
    this.pipeline = ProcessingPipeline.superRaw,
    this.saveRawCopy = false,
    this.maxResolution = true,
    this.hdrMode = HdrMode.medium,
    this.aspectRatio = CaptureAspectRatio.ratio4x3,
    this.saveToAlbum = true,
    this.mirrorFrontCamera = true,
    this.geotagPhotos = false,
    this.embedExifRecipe = true,
    this.photoReviewSeconds = 2,
    this.preserveSettingsAcrossLaunch = true,
    this.volumeButtonShutter = true,
    this.keepScreenAwake = true,
    this.soundsEnabled = true,
    this.respectHardwareMute = true,
    this.soundVolume = 0.85,
    this.soundPack = SoundPack.leicaM,
    this.hapticsEnabled = true,
    this.gridType = GridOverlayType.none,
    this.showHorizonLevel = false,
    this.showHistogram = false,
    this.focusPeakingEnabled = false,
    this.peakingColorHex = 0xFFFFD60A,
    this.zebraEnabled = false,
    this.zebraHighlightThreshold = 0.96,
    this.zebraShadowThreshold = 0.03,
    this.showMagnifierLoupe = true,
    this.proModeEnabled = false,
    this.showFiltersStrip = true,
    this.videoFps = 24,
    this.video4k = true,
    this.videoRecordAudio = true,
    this.videoStabilization = true,
    this.activeStyleId = 'kinetik_cine',
    this.activeColorwayId = 'braun_orange',
    this.stickerIds = const <String>[],
  });

  final bool hasCompletedOnboarding;
  final ProcessingPipeline pipeline;
  final bool saveRawCopy;
  final bool maxResolution;
  final HdrMode hdrMode;
  final CaptureAspectRatio aspectRatio;
  final bool saveToAlbum;
  final bool mirrorFrontCamera;
  final bool geotagPhotos;
  final bool embedExifRecipe;
  final int photoReviewSeconds; // 0 = off, 1..5 seconds, or -1 = hold until dismissed
  final bool preserveSettingsAcrossLaunch;
  final bool volumeButtonShutter;
  final bool keepScreenAwake;
  final bool soundsEnabled;
  final bool respectHardwareMute;
  final double soundVolume;
  final SoundPack soundPack;
  final bool hapticsEnabled;
  final GridOverlayType gridType;
  final bool showHorizonLevel;
  final bool showHistogram;
  final bool focusPeakingEnabled;
  final int peakingColorHex;
  final bool zebraEnabled;
  final double zebraHighlightThreshold;
  final double zebraShadowThreshold;
  final bool showMagnifierLoupe;
  final bool proModeEnabled;
  final bool showFiltersStrip;
  final int videoFps; // 24 | 30 | 60
  final bool video4k;
  final bool videoRecordAudio;
  final bool videoStabilization;
  final String activeStyleId;
  final String activeColorwayId;
  final List<String> stickerIds;

  CameraSettings copyWith({
    bool? hasCompletedOnboarding,
    ProcessingPipeline? pipeline,
    bool? saveRawCopy,
    bool? maxResolution,
    HdrMode? hdrMode,
    CaptureAspectRatio? aspectRatio,
    bool? saveToAlbum,
    bool? mirrorFrontCamera,
    bool? geotagPhotos,
    bool? embedExifRecipe,
    int? photoReviewSeconds,
    bool? preserveSettingsAcrossLaunch,
    bool? volumeButtonShutter,
    bool? keepScreenAwake,
    bool? soundsEnabled,
    bool? respectHardwareMute,
    double? soundVolume,
    SoundPack? soundPack,
    bool? hapticsEnabled,
    GridOverlayType? gridType,
    bool? showHorizonLevel,
    bool? showHistogram,
    bool? focusPeakingEnabled,
    int? peakingColorHex,
    bool? zebraEnabled,
    double? zebraHighlightThreshold,
    double? zebraShadowThreshold,
    bool? showMagnifierLoupe,
    bool? proModeEnabled,
    bool? showFiltersStrip,
    int? videoFps,
    bool? video4k,
    bool? videoRecordAudio,
    bool? videoStabilization,
    String? activeStyleId,
    String? activeColorwayId,
    List<String>? stickerIds,
  }) {
    return CameraSettings(
      hasCompletedOnboarding: hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      pipeline: pipeline ?? this.pipeline,
      saveRawCopy: saveRawCopy ?? this.saveRawCopy,
      maxResolution: maxResolution ?? this.maxResolution,
      hdrMode: hdrMode ?? this.hdrMode,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      saveToAlbum: saveToAlbum ?? this.saveToAlbum,
      mirrorFrontCamera: mirrorFrontCamera ?? this.mirrorFrontCamera,
      geotagPhotos: geotagPhotos ?? this.geotagPhotos,
      embedExifRecipe: embedExifRecipe ?? this.embedExifRecipe,
      photoReviewSeconds: photoReviewSeconds ?? this.photoReviewSeconds,
      preserveSettingsAcrossLaunch: preserveSettingsAcrossLaunch ?? this.preserveSettingsAcrossLaunch,
      volumeButtonShutter: volumeButtonShutter ?? this.volumeButtonShutter,
      keepScreenAwake: keepScreenAwake ?? this.keepScreenAwake,
      soundsEnabled: soundsEnabled ?? this.soundsEnabled,
      respectHardwareMute: respectHardwareMute ?? this.respectHardwareMute,
      soundVolume: soundVolume ?? this.soundVolume,
      soundPack: soundPack ?? this.soundPack,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      gridType: gridType ?? this.gridType,
      showHorizonLevel: showHorizonLevel ?? this.showHorizonLevel,
      showHistogram: showHistogram ?? this.showHistogram,
      focusPeakingEnabled: focusPeakingEnabled ?? this.focusPeakingEnabled,
      peakingColorHex: peakingColorHex ?? this.peakingColorHex,
      zebraEnabled: zebraEnabled ?? this.zebraEnabled,
      zebraHighlightThreshold: zebraHighlightThreshold ?? this.zebraHighlightThreshold,
      zebraShadowThreshold: zebraShadowThreshold ?? this.zebraShadowThreshold,
      showMagnifierLoupe: showMagnifierLoupe ?? this.showMagnifierLoupe,
      proModeEnabled: proModeEnabled ?? this.proModeEnabled,
      showFiltersStrip: showFiltersStrip ?? this.showFiltersStrip,
      videoFps: videoFps ?? this.videoFps,
      video4k: video4k ?? this.video4k,
      videoRecordAudio: videoRecordAudio ?? this.videoRecordAudio,
      videoStabilization: videoStabilization ?? this.videoStabilization,
      activeStyleId: activeStyleId ?? this.activeStyleId,
      activeColorwayId: activeColorwayId ?? this.activeColorwayId,
      stickerIds: stickerIds ?? this.stickerIds,
    );
  }

  Map<String, dynamic> toJson() => {
        'hasCompletedOnboarding': hasCompletedOnboarding,
        'pipeline': pipeline.name,
        'saveRawCopy': saveRawCopy,
        'maxResolution': maxResolution,
        'hdrMode': hdrMode.name,
        'aspectRatio': aspectRatio.name,
        'saveToAlbum': saveToAlbum,
        'mirrorFrontCamera': mirrorFrontCamera,
        'geotagPhotos': geotagPhotos,
        'embedExifRecipe': embedExifRecipe,
        'photoReviewSeconds': photoReviewSeconds,
        'preserveSettingsAcrossLaunch': preserveSettingsAcrossLaunch,
        'volumeButtonShutter': volumeButtonShutter,
        'keepScreenAwake': keepScreenAwake,
        'soundsEnabled': soundsEnabled,
        'respectHardwareMute': respectHardwareMute,
        'soundVolume': soundVolume,
        'soundPack': soundPack.name,
        'hapticsEnabled': hapticsEnabled,
        'gridType': gridType.name,
        'showHorizonLevel': showHorizonLevel,
        'showHistogram': showHistogram,
        'focusPeakingEnabled': focusPeakingEnabled,
        'peakingColorHex': peakingColorHex,
        'zebraEnabled': zebraEnabled,
        'zebraHighlightThreshold': zebraHighlightThreshold,
        'zebraShadowThreshold': zebraShadowThreshold,
        'showMagnifierLoupe': showMagnifierLoupe,
        'proModeEnabled': proModeEnabled,
        'showFiltersStrip': showFiltersStrip,
        'videoFps': videoFps,
        'video4k': video4k,
        'videoRecordAudio': videoRecordAudio,
        'videoStabilization': videoStabilization,
        'activeStyleId': activeStyleId,
        'activeColorwayId': activeColorwayId,
        'stickerIds': stickerIds,
      };

  factory CameraSettings.fromJson(Map<String, dynamic> json) {
    T enumByName<T extends Enum>(List<T> values, dynamic raw, T fallback) {
      if (raw is! String) return fallback;
      for (final v in values) {
        if (v.name == raw) return v;
      }
      return fallback;
    }

    return CameraSettings(
      hasCompletedOnboarding: (json['hasCompletedOnboarding'] as bool?) ?? false,
      pipeline: enumByName(ProcessingPipeline.values, json['pipeline'], ProcessingPipeline.superRaw),
      saveRawCopy: (json['saveRawCopy'] as bool?) ?? false,
      maxResolution: (json['maxResolution'] as bool?) ?? true,
      hdrMode: enumByName(HdrMode.values, json['hdrMode'], HdrMode.medium),
      aspectRatio: enumByName(CaptureAspectRatio.values, json['aspectRatio'], CaptureAspectRatio.ratio4x3),
      saveToAlbum: (json['saveToAlbum'] as bool?) ?? true,
      mirrorFrontCamera: (json['mirrorFrontCamera'] as bool?) ?? true,
      geotagPhotos: (json['geotagPhotos'] as bool?) ?? false,
      embedExifRecipe: (json['embedExifRecipe'] as bool?) ?? true,
      photoReviewSeconds: (json['photoReviewSeconds'] as int?) ?? 2,
      preserveSettingsAcrossLaunch: (json['preserveSettingsAcrossLaunch'] as bool?) ?? true,
      volumeButtonShutter: (json['volumeButtonShutter'] as bool?) ?? true,
      keepScreenAwake: (json['keepScreenAwake'] as bool?) ?? true,
      soundsEnabled: (json['soundsEnabled'] as bool?) ?? true,
      respectHardwareMute: (json['respectHardwareMute'] as bool?) ?? true,
      soundVolume: (json['soundVolume'] as num?)?.toDouble() ?? 0.85,
      soundPack: enumByName(SoundPack.values, json['soundPack'], SoundPack.leicaM),
      hapticsEnabled: (json['hapticsEnabled'] as bool?) ?? true,
      gridType: enumByName(GridOverlayType.values, json['gridType'], GridOverlayType.none),
      showHorizonLevel: (json['showHorizonLevel'] as bool?) ?? false,
      showHistogram: (json['showHistogram'] as bool?) ?? false,
      focusPeakingEnabled: (json['focusPeakingEnabled'] as bool?) ?? false,
      peakingColorHex: (json['peakingColorHex'] as int?) ?? 0xFFFFD60A,
      zebraEnabled: (json['zebraEnabled'] as bool?) ?? false,
      zebraHighlightThreshold: (json['zebraHighlightThreshold'] as num?)?.toDouble() ?? 0.96,
      zebraShadowThreshold: (json['zebraShadowThreshold'] as num?)?.toDouble() ?? 0.03,
      showMagnifierLoupe: (json['showMagnifierLoupe'] as bool?) ?? true,
      proModeEnabled: (json['proModeEnabled'] as bool?) ?? false,
      showFiltersStrip: (json['showFiltersStrip'] as bool?) ?? true,
      videoFps: (json['videoFps'] as int?) ?? 24,
      video4k: (json['video4k'] as bool?) ?? true,
      videoRecordAudio: (json['videoRecordAudio'] as bool?) ?? true,
      videoStabilization: (json['videoStabilization'] as bool?) ?? true,
      activeStyleId: (json['activeStyleId'] as String?) ?? 'kinetik_cine',
      activeColorwayId: (json['activeColorwayId'] as String?) ?? 'braun_orange',
      stickerIds: (json['stickerIds'] as List<dynamic>?)?.cast<String>() ?? const <String>[],
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory CameraSettings.fromJsonString(String raw) =>
      CameraSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
