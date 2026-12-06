import 'dart:convert';

enum MediaType { photo, video }

class PhotoEditRecipe {
  const PhotoEditRecipe({
    required this.styleId,
    required this.styleName,
    this.lutIntensity = 1.0,
    this.exposure = 0.0,
    this.contrast = 1.0,
    this.highlights = 0.0,
    this.shadows = 0.0,
    this.temperature = 0.0,
    this.tint = 0.0,
    this.saturation = 1.0,
    this.vibrance = 0.0,
    this.grainAmount = 0.14,
    this.grainSize = 1.15,
    this.halation = 0.0,
    this.vignette = 0.10,
    this.straightenDegrees = 0.0,
    this.quarterTurns = 0,
    this.flipHorizontal = false,
    this.cropAspectLabel = 'Original',
  });

  final String styleId;
  final String styleName;
  final double lutIntensity;
  final double exposure;
  final double contrast;
  final double highlights;
  final double shadows;
  final double temperature;
  final double tint;
  final double saturation;
  final double vibrance;
  final double grainAmount;
  final double grainSize;
  final double halation;
  final double vignette;
  final double straightenDegrees;
  final int quarterTurns;
  final bool flipHorizontal;
  final String cropAspectLabel;

  PhotoEditRecipe copyWith({
    String? styleId,
    String? styleName,
    double? lutIntensity,
    double? exposure,
    double? contrast,
    double? highlights,
    double? shadows,
    double? temperature,
    double? tint,
    double? saturation,
    double? vibrance,
    double? grainAmount,
    double? grainSize,
    double? halation,
    double? vignette,
    double? straightenDegrees,
    int? quarterTurns,
    bool? flipHorizontal,
    String? cropAspectLabel,
  }) {
    return PhotoEditRecipe(
      styleId: styleId ?? this.styleId,
      styleName: styleName ?? this.styleName,
      lutIntensity: lutIntensity ?? this.lutIntensity,
      exposure: exposure ?? this.exposure,
      contrast: contrast ?? this.contrast,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      temperature: temperature ?? this.temperature,
      tint: tint ?? this.tint,
      saturation: saturation ?? this.saturation,
      vibrance: vibrance ?? this.vibrance,
      grainAmount: grainAmount ?? this.grainAmount,
      grainSize: grainSize ?? this.grainSize,
      halation: halation ?? this.halation,
      vignette: vignette ?? this.vignette,
      straightenDegrees: straightenDegrees ?? this.straightenDegrees,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      flipHorizontal: flipHorizontal ?? this.flipHorizontal,
      cropAspectLabel: cropAspectLabel ?? this.cropAspectLabel,
    );
  }

  Map<String, dynamic> toJson() => {
        'styleId': styleId,
        'styleName': styleName,
        'lutIntensity': lutIntensity,
        'exposure': exposure,
        'contrast': contrast,
        'highlights': highlights,
        'shadows': shadows,
        'temperature': temperature,
        'tint': tint,
        'saturation': saturation,
        'vibrance': vibrance,
        'grainAmount': grainAmount,
        'grainSize': grainSize,
        'halation': halation,
        'vignette': vignette,
        'straightenDegrees': straightenDegrees,
        'quarterTurns': quarterTurns,
        'flipHorizontal': flipHorizontal,
        'cropAspectLabel': cropAspectLabel,
      };

  factory PhotoEditRecipe.fromJson(Map<String, dynamic> json) => PhotoEditRecipe(
        styleId: (json['styleId'] as String?) ?? 'zero',
        styleName: (json['styleName'] as String?) ?? 'Zero',
        lutIntensity: (json['lutIntensity'] as num?)?.toDouble() ?? 1.0,
        exposure: (json['exposure'] as num?)?.toDouble() ?? 0.0,
        contrast: (json['contrast'] as num?)?.toDouble() ?? 1.0,
        highlights: (json['highlights'] as num?)?.toDouble() ?? 0.0,
        shadows: (json['shadows'] as num?)?.toDouble() ?? 0.0,
        temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
        tint: (json['tint'] as num?)?.toDouble() ?? 0.0,
        saturation: (json['saturation'] as num?)?.toDouble() ?? 1.0,
        vibrance: (json['vibrance'] as num?)?.toDouble() ?? 0.0,
        grainAmount: (json['grainAmount'] as num?)?.toDouble() ?? 0.0,
        grainSize: (json['grainSize'] as num?)?.toDouble() ?? 1.15,
        halation: (json['halation'] as num?)?.toDouble() ?? 0.0,
        vignette: (json['vignette'] as num?)?.toDouble() ?? 0.0,
        straightenDegrees: (json['straightenDegrees'] as num?)?.toDouble() ?? 0.0,
        quarterTurns: (json['quarterTurns'] as int?) ?? 0,
        flipHorizontal: (json['flipHorizontal'] as bool?) ?? false,
        cropAspectLabel: (json['cropAspectLabel'] as String?) ?? 'Original',
      );

  String toExifTag() =>
      'KINETIK|style=$styleName|int=${(lutIntensity * 100).round()}%|exp=${exposure.toStringAsFixed(2)}EV|grain=${(grainAmount * 100).round()}%';
}

class PhotoEntry {
  const PhotoEntry({
    required this.id,
    required this.mediaType,
    required this.originalPath,
    required this.renderedPath,
    required this.capturedAt,
    required this.recipe,
    this.rawDngPath,
    this.isFavorite = false,
    this.lensLabel = '1x',
    this.width = 1200,
    this.height = 1600,
    this.durationMs = 0,
    this.iso = 100,
    this.shutterDisplay = '1/125s',
    this.kelvin = 5500,
    this.aperture = 1.8,
    this.focalLengthMm = 24,
    this.pipelineName = 'NaturalRAW',
  });

  final String id;
  final MediaType mediaType;
  final String originalPath;
  final String renderedPath;
  final String? rawDngPath;
  final DateTime capturedAt;
  final bool isFavorite;
  final String lensLabel;
  final int width;
  final int height;
  final int durationMs;
  final int iso;
  final String shutterDisplay;
  final int kelvin;
  final double aperture;
  final int focalLengthMm;
  final String pipelineName;
  final PhotoEditRecipe recipe;

  bool get hasRaw => rawDngPath != null && rawDngPath!.isNotEmpty;
  bool get isVideo => mediaType == MediaType.video;

  PhotoEntry copyWith({
    String? renderedPath,
    String? rawDngPath,
    bool? isFavorite,
    int? width,
    int? height,
    PhotoEditRecipe? recipe,
  }) {
    return PhotoEntry(
      id: id,
      mediaType: mediaType,
      originalPath: originalPath,
      renderedPath: renderedPath ?? this.renderedPath,
      rawDngPath: rawDngPath ?? this.rawDngPath,
      capturedAt: capturedAt,
      isFavorite: isFavorite ?? this.isFavorite,
      lensLabel: lensLabel,
      width: width ?? this.width,
      height: height ?? this.height,
      durationMs: durationMs,
      iso: iso,
      shutterDisplay: shutterDisplay,
      kelvin: kelvin,
      aperture: aperture,
      focalLengthMm: focalLengthMm,
      pipelineName: pipelineName,
      recipe: recipe ?? this.recipe,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'mediaType': mediaType.name,
        'originalPath': originalPath,
        'renderedPath': renderedPath,
        'rawDngPath': rawDngPath,
        'capturedAt': capturedAt.toIso8601String(),
        'isFavorite': isFavorite,
        'lensLabel': lensLabel,
        'width': width,
        'height': height,
        'durationMs': durationMs,
        'iso': iso,
        'shutterDisplay': shutterDisplay,
        'kelvin': kelvin,
        'aperture': aperture,
        'focalLengthMm': focalLengthMm,
        'pipelineName': pipelineName,
        'recipe': recipe.toJson(),
      };

  factory PhotoEntry.fromJson(Map<String, dynamic> json) => PhotoEntry(
        id: json['id'] as String,
        mediaType: (json['mediaType'] as String?) == 'video' ? MediaType.video : MediaType.photo,
        originalPath: json['originalPath'] as String,
        renderedPath: json['renderedPath'] as String,
        rawDngPath: json['rawDngPath'] as String?,
        capturedAt: DateTime.tryParse((json['capturedAt'] as String?) ?? '') ?? DateTime.now(),
        isFavorite: (json['isFavorite'] as bool?) ?? false,
        lensLabel: (json['lensLabel'] as String?) ?? '1x',
        width: (json['width'] as int?) ?? 1200,
        height: (json['height'] as int?) ?? 1600,
        durationMs: (json['durationMs'] as int?) ?? 0,
        iso: (json['iso'] as int?) ?? 100,
        shutterDisplay: (json['shutterDisplay'] as String?) ?? '1/125s',
        kelvin: (json['kelvin'] as int?) ?? 5500,
        aperture: (json['aperture'] as num?)?.toDouble() ?? 1.8,
        focalLengthMm: (json['focalLengthMm'] as int?) ?? 24,
        pipelineName: (json['pipelineName'] as String?) ?? 'NaturalRAW',
        recipe: PhotoEditRecipe.fromJson((json['recipe'] as Map<String, dynamic>?) ?? const {}),
      );

  static String encodeList(List<PhotoEntry> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<PhotoEntry> decodeList(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => PhotoEntry.fromJson(e as Map<String, dynamic>)).toList();
  }
}
