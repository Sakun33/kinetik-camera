import 'dart:convert';
import 'package:flutter/painting.dart';

enum StyleCategory {
  natural('Natural'),
  film('Color Film'),
  cinema('Cinema'),
  monochrome('Monochrome'),
  creative('Custom');

  const StyleCategory(this.label);
  final String label;
}

class FilmStyle {
  const FilmStyle({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.category,
    required this.pipColorValue,
    required this.builtInLutKey,
    this.customLutFilePath,
    this.isBuiltIn = true,
    this.isCustomRecipe = false,
    this.visibleOnDial = true,
    this.sortOrder = 0,
    this.defaultIntensity = 1.0,
    this.grainAmount = 0.14,
    this.grainSize = 1.15,
    this.halation = 0.0,
    this.vignette = 0.10,
    this.contrast = 1.02,
    this.temperature = 0.0,
    this.tint = 0.0,
    this.saturation = 1.0,
  });

  final String id;
  final String name;
  final String subtitle;
  final StyleCategory category;
  final int pipColorValue;
  final String builtInLutKey;
  final String? customLutFilePath;
  final bool isBuiltIn;
  final bool isCustomRecipe;
  final bool visibleOnDial;
  final int sortOrder;
  final double defaultIntensity;
  final double grainAmount;
  final double grainSize;
  final double halation;
  final double vignette;
  final double contrast;
  final double temperature;
  final double tint;
  final double saturation;

  Color get pipColor => Color(pipColorValue);

  FilmStyle copyWith({
    String? id,
    String? name,
    String? subtitle,
    StyleCategory? category,
    int? pipColorValue,
    String? builtInLutKey,
    String? customLutFilePath,
    bool? isBuiltIn,
    bool? isCustomRecipe,
    bool? visibleOnDial,
    int? sortOrder,
    double? defaultIntensity,
    double? grainAmount,
    double? grainSize,
    double? halation,
    double? vignette,
    double? contrast,
    double? temperature,
    double? tint,
    double? saturation,
  }) {
    return FilmStyle(
      id: id ?? this.id,
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      category: category ?? this.category,
      pipColorValue: pipColorValue ?? this.pipColorValue,
      builtInLutKey: builtInLutKey ?? this.builtInLutKey,
      customLutFilePath: customLutFilePath ?? this.customLutFilePath,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      isCustomRecipe: isCustomRecipe ?? this.isCustomRecipe,
      visibleOnDial: visibleOnDial ?? this.visibleOnDial,
      sortOrder: sortOrder ?? this.sortOrder,
      defaultIntensity: defaultIntensity ?? this.defaultIntensity,
      grainAmount: grainAmount ?? this.grainAmount,
      grainSize: grainSize ?? this.grainSize,
      halation: halation ?? this.halation,
      vignette: vignette ?? this.vignette,
      contrast: contrast ?? this.contrast,
      temperature: temperature ?? this.temperature,
      tint: tint ?? this.tint,
      saturation: saturation ?? this.saturation,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'category': category.name,
        'pipColorValue': pipColorValue,
        'builtInLutKey': builtInLutKey,
        'customLutFilePath': customLutFilePath,
        'isBuiltIn': isBuiltIn,
        'isCustomRecipe': isCustomRecipe,
        'visibleOnDial': visibleOnDial,
        'sortOrder': sortOrder,
        'defaultIntensity': defaultIntensity,
        'grainAmount': grainAmount,
        'grainSize': grainSize,
        'halation': halation,
        'vignette': vignette,
        'contrast': contrast,
        'temperature': temperature,
        'tint': tint,
        'saturation': saturation,
      };

  factory FilmStyle.fromJson(Map<String, dynamic> json) {
    final catName = json['category'] as String? ?? 'film';
    final cat = StyleCategory.values.firstWhere(
      (c) => c.name == catName,
      orElse: () => StyleCategory.film,
    );
    return FilmStyle(
      id: json['id'] as String,
      name: json['name'] as String,
      subtitle: (json['subtitle'] as String?) ?? '',
      category: cat,
      pipColorValue: (json['pipColorValue'] as int?) ?? 0xFFFF6B2B,
      builtInLutKey: (json['builtInLutKey'] as String?) ?? 'zero',
      customLutFilePath: json['customLutFilePath'] as String?,
      isBuiltIn: (json['isBuiltIn'] as bool?) ?? false,
      isCustomRecipe: (json['isCustomRecipe'] as bool?) ?? false,
      visibleOnDial: (json['visibleOnDial'] as bool?) ?? true,
      sortOrder: (json['sortOrder'] as int?) ?? 0,
      defaultIntensity: (json['defaultIntensity'] as num?)?.toDouble() ?? 1.0,
      grainAmount: (json['grainAmount'] as num?)?.toDouble() ?? 0.14,
      grainSize: (json['grainSize'] as num?)?.toDouble() ?? 1.15,
      halation: (json['halation'] as num?)?.toDouble() ?? 0.0,
      vignette: (json['vignette'] as num?)?.toDouble() ?? 0.10,
      contrast: (json['contrast'] as num?)?.toDouble() ?? 1.0,
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
      tint: (json['tint'] as num?)?.toDouble() ?? 0.0,
      saturation: (json['saturation'] as num?)?.toDouble() ?? 1.0,
    );
  }

  static String encodeList(List<FilmStyle> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<FilmStyle> decodeList(String raw) {
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => FilmStyle.fromJson(e as Map<String, dynamic>)).toList();
  }

  static const List<FilmStyle> defaults = [
    FilmStyle(
      id: 'zero',
      name: 'Zero',
      subtitle: 'Pure unprocessed digital negative',
      category: StyleCategory.natural,
      pipColorValue: 0xFFE5E5EA,
      builtInLutKey: 'zero',
      sortOrder: 0,
      defaultIntensity: 1.0,
      grainAmount: 0.0,
      halation: 0.0,
      vignette: 0.0,
      contrast: 1.0,
    ),
    FilmStyle(
      id: 'kinetik_cine',
      name: 'Kinetik Cine',
      subtitle: 'Rich teal shadows & warm golden skin',
      category: StyleCategory.cinema,
      pipColorValue: 0xFFFF6B2B,
      builtInLutKey: 'kinetik_cine',
      sortOrder: 1,
      defaultIntensity: 0.90,
      grainAmount: 0.16,
      halation: 0.12,
      vignette: 0.16,
      contrast: 1.05,
    ),
    FilmStyle(
      id: 'portra_400',
      name: 'Portra 400',
      subtitle: 'Creamy highlights, natural pastel daylight',
      category: StyleCategory.film,
      pipColorValue: 0xFFF4B97A,
      builtInLutKey: 'portra_400',
      sortOrder: 2,
      defaultIntensity: 0.92,
      grainAmount: 0.18,
      halation: 0.05,
      vignette: 0.10,
      contrast: 0.97,
    ),
    FilmStyle(
      id: 'kodachrome_64',
      name: 'Koda 64',
      subtitle: 'Punchy slide contrast & ruby reds',
      category: StyleCategory.film,
      pipColorValue: 0xFFE63946,
      builtInLutKey: 'kodachrome_64',
      sortOrder: 3,
      defaultIntensity: 0.95,
      grainAmount: 0.14,
      halation: 0.0,
      vignette: 0.18,
      contrast: 1.08,
    ),
    FilmStyle(
      id: 'classic_chrome',
      name: 'Chrome',
      subtitle: 'Documentary muted hues & crisp tones',
      category: StyleCategory.film,
      pipColorValue: 0xFF6B8E9B,
      builtInLutKey: 'classic_chrome',
      sortOrder: 4,
      defaultIntensity: 0.92,
      grainAmount: 0.12,
      halation: 0.0,
      vignette: 0.14,
      contrast: 1.06,
    ),
    FilmStyle(
      id: 'tokyo_mono',
      name: 'Tokyo Mono',
      subtitle: 'High-contrast Tri-X street monochrome',
      category: StyleCategory.monochrome,
      pipColorValue: 0xFF8E8E93,
      builtInLutKey: 'tokyo_mono',
      sortOrder: 5,
      defaultIntensity: 1.0,
      grainAmount: 0.28,
      grainSize: 1.25,
      halation: 0.0,
      vignette: 0.22,
      contrast: 1.12,
    ),
    FilmStyle(
      id: 'agbr_expired',
      name: 'AgBr Expired',
      subtitle: 'Silver halide matte grain & lifted blacks',
      category: StyleCategory.monochrome,
      pipColorValue: 0xFFC7C2B4,
      builtInLutKey: 'agbr_expired',
      sortOrder: 6,
      defaultIntensity: 1.0,
      grainAmount: 0.34,
      grainSize: 1.45,
      halation: 0.0,
      vignette: 0.26,
      contrast: 0.96,
    ),
    FilmStyle(
      id: 'cinestill_800t',
      name: '800T Night',
      subtitle: 'Tungsten cinema stock with red halation',
      category: StyleCategory.cinema,
      pipColorValue: 0xFF38BDF8,
      builtInLutKey: 'cinestill_800t',
      sortOrder: 7,
      defaultIntensity: 0.94,
      grainAmount: 0.24,
      halation: 0.42,
      vignette: 0.18,
      contrast: 1.04,
    ),
    FilmStyle(
      id: 'deakins',
      name: 'Deakins',
      subtitle: 'Soft atmospheric silver-amber cinema',
      category: StyleCategory.cinema,
      pipColorValue: 0xFFD4A373,
      builtInLutKey: 'deakins',
      sortOrder: 8,
      defaultIntensity: 0.90,
      grainAmount: 0.16,
      halation: 0.14,
      vignette: 0.20,
      contrast: 1.04,
    ),
    FilmStyle(
      id: 'altman_70s',
      name: 'Altman 70s',
      subtitle: 'Warm vintage New Hollywood zoom grain',
      category: StyleCategory.cinema,
      pipColorValue: 0xFFE9C46A,
      builtInLutKey: 'altman_70s',
      sortOrder: 9,
      defaultIntensity: 0.92,
      grainAmount: 0.26,
      grainSize: 1.35,
      halation: 0.18,
      vignette: 0.24,
      contrast: 0.94,
    ),
    FilmStyle(
      id: 'velvia_50',
      name: 'Velvia 50',
      subtitle: 'Vivid emerald & magenta landscape chrome',
      category: StyleCategory.film,
      pipColorValue: 0xFF34C759,
      builtInLutKey: 'velvia_50',
      sortOrder: 10,
      defaultIntensity: 0.88,
      grainAmount: 0.10,
      halation: 0.0,
      vignette: 0.15,
      contrast: 1.10,
    ),
    FilmStyle(
      id: 'lomo_cross',
      name: 'Cross XPro',
      subtitle: 'Experimental cross-processed cyan/amber',
      category: StyleCategory.creative,
      pipColorValue: 0xFFBF5AF2,
      builtInLutKey: 'lomo_cross',
      sortOrder: 11,
      defaultIntensity: 0.85,
      grainAmount: 0.25,
      halation: 0.10,
      vignette: 0.34,
      contrast: 1.08,
    ),
  ];
}
