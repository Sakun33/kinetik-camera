import 'dart:convert';
import 'package:flutter/painting.dart';

enum ChassisMaterial {
  matteAnodized('Anodized Aluminum', 'Fine bead-blasted metal grain'),
  brushedMetal('Brushed Titanium', 'Directional machined hairline sheen'),
  softCeramic('Soft Ceramic', 'Smooth studio porcelain luster'),
  translucentPoly('Translucent Poly', 'Smoked retro polymer depth'),
  leatherette('Classic Leatherette', 'Tactile rangefinder grip texture');

  const ChassisMaterial(this.label, this.subtitle);
  final String label;
  final String subtitle;
}

class CameraSticker {
  const CameraSticker({
    required this.id,
    required this.label,
    required this.glyph,
    required this.tintHex,
  });

  final String id;
  final String label;
  final String glyph;
  final int tintHex;

  Color get tint => Color(tintHex);

  static const List<CameraSticker> catalog = [
    CameraSticker(id: '35mm', label: '35MM FILM', glyph: '35mm', tintHex: 0xFFFF6B2B),
    CameraSticker(id: 'iso400', label: 'ISO 400', glyph: '400', tintHex: 0xFFFFD60A),
    CameraSticker(id: 'tokyo', label: 'TOKYO LAB', glyph: '東京', tintHex: 0xFFFF3B30),
    CameraSticker(id: 'cine', label: 'CINE 24P', glyph: '24p', tintHex: 0xFF34C759),
    CameraSticker(id: 'raw', label: 'RAW NEG', glyph: 'DNG', tintHex: 0xFF5AC8FA),
    CameraSticker(id: 'analog', label: 'NO AI', glyph: '0%AI', tintHex: 0xFFFFFFFF),
    CameraSticker(id: 'star', label: 'STAR', glyph: '✦', tintHex: 0xFFFFD60A),
    CameraSticker(id: 'bolt', label: 'KINETIK', glyph: '⚡', tintHex: 0xFFFF6B2B),
  ];
}

class CameraColorway {
  const CameraColorway({
    required this.id,
    required this.name,
    required this.tagline,
    required this.bodyColorValue,
    required this.topPlateColorValue,
    required this.accentColorValue,
    required this.dialColorValue,
    required this.bezelColorValue,
    required this.textColorValue,
    required this.material,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String tagline;
  final int bodyColorValue;
  final int topPlateColorValue;
  final int accentColorValue;
  final int dialColorValue;
  final int bezelColorValue;
  final int textColorValue;
  final ChassisMaterial material;
  final bool isCustom;

  Color get bodyColor => Color(bodyColorValue);
  Color get topPlateColor => Color(topPlateColorValue);
  Color get accentColor => Color(accentColorValue);
  Color get dialColor => Color(dialColorValue);
  Color get bezelColor => Color(bezelColorValue);
  Color get textColor => Color(textColorValue);

  bool get isLightBody => bodyColor.computeLuminance() > 0.45;

  CameraColorway copyWith({
    String? id,
    String? name,
    String? tagline,
    int? bodyColorValue,
    int? topPlateColorValue,
    int? accentColorValue,
    int? dialColorValue,
    int? bezelColorValue,
    int? textColorValue,
    ChassisMaterial? material,
    bool? isCustom,
  }) {
    return CameraColorway(
      id: id ?? this.id,
      name: name ?? this.name,
      tagline: tagline ?? this.tagline,
      bodyColorValue: bodyColorValue ?? this.bodyColorValue,
      topPlateColorValue: topPlateColorValue ?? this.topPlateColorValue,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      dialColorValue: dialColorValue ?? this.dialColorValue,
      bezelColorValue: bezelColorValue ?? this.bezelColorValue,
      textColorValue: textColorValue ?? this.textColorValue,
      material: material ?? this.material,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'tagline': tagline,
        'body': bodyColorValue,
        'top': topPlateColorValue,
        'accent': accentColorValue,
        'dial': dialColorValue,
        'bezel': bezelColorValue,
        'text': textColorValue,
        'material': material.name,
        'isCustom': isCustom,
      };

  factory CameraColorway.fromJson(Map<String, dynamic> json) {
    final matName = json['material'] as String? ?? 'matteAnodized';
    final mat = ChassisMaterial.values.firstWhere(
      (m) => m.name == matName,
      orElse: () => ChassisMaterial.matteAnodized,
    );
    return CameraColorway(
      id: (json['id'] as String?) ?? 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: (json['name'] as String?) ?? 'Custom Studio',
      tagline: (json['tagline'] as String?) ?? 'Shared custom camera skin',
      bodyColorValue: (json['body'] as int?) ?? 0xFF1F2124,
      topPlateColorValue: (json['top'] as int?) ?? 0xFF2B2E33,
      accentColorValue: (json['accent'] as int?) ?? 0xFFFF5A1F,
      dialColorValue: (json['dial'] as int?) ?? 0xFF3A3E45,
      bezelColorValue: (json['bezel'] as int?) ?? 0xFF121315,
      textColorValue: (json['text'] as int?) ?? 0xFFF4F4F6,
      material: mat,
      isCustom: (json['isCustom'] as bool?) ?? true,
    );
  }

  String toShareCode() {
    final jsonStr = jsonEncode(toJson());
    final encoded = base64Url.encode(utf8.encode(jsonStr)).replaceAll('=', '');
    return 'KINETIK1:$encoded';
  }

  static CameraColorway? tryFromShareCode(String raw) {
    try {
      final trimmed = raw.trim();
      if (!trimmed.startsWith('KINETIK1:')) return null;
      var payload = trimmed.substring('KINETIK1:'.length);
      while (payload.length % 4 != 0) {
        payload += '=';
      }
      final decoded = utf8.decode(base64Url.decode(payload));
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      return CameraColorway.fromJson(map).copyWith(isCustom: true);
    } catch (_) {
      return null;
    }
  }

  static const List<CameraColorway> presets = [
    CameraColorway(
      id: 'braun_orange',
      name: 'Braun Orange',
      tagline: 'Dieter-inspired matte graphite & signal orange',
      bodyColorValue: 0xFF1D1E22,
      topPlateColorValue: 0xFF2B2D33,
      accentColorValue: 0xFFFF5A1F,
      dialColorValue: 0xFF393D45,
      bezelColorValue: 0xFF101114,
      textColorValue: 0xFFF5F5F7,
      material: ChassisMaterial.matteAnodized,
    ),
    CameraColorway(
      id: 'graphite_pro',
      name: 'Graphite Pro',
      tagline: 'Stealth anodized dark metal with crimson tally',
      bodyColorValue: 0xFF141518,
      topPlateColorValue: 0xFF202227,
      accentColorValue: 0xFFE63946,
      dialColorValue: 0xFF2C2F36,
      bezelColorValue: 0xFF0A0B0D,
      textColorValue: 0xFFEAECEF,
      material: ChassisMaterial.matteAnodized,
    ),
    CameraColorway(
      id: 'leica_chrome',
      name: 'Leica Chrome',
      tagline: 'Classic silver brass top deck over vulcanite black',
      bodyColorValue: 0xFF1B1C1E,
      topPlateColorValue: 0xFFD9DCE0,
      accentColorValue: 0xFFD62828,
      dialColorValue: 0xFFC5C9CF,
      bezelColorValue: 0xFF111214,
      textColorValue: 0xFFF4F5F7,
      material: ChassisMaterial.brushedMetal,
    ),
    CameraColorway(
      id: 'persimmon_pop',
      name: 'Persimmon Pop',
      tagline: 'Warm studio coral ceramic & cream dials',
      bodyColorValue: 0xFFE26D4A,
      topPlateColorValue: 0xFFF28B6B,
      accentColorValue: 0xFF1D1E22,
      dialColorValue: 0xFFF6EFE6,
      bezelColorValue: 0xFF2A1D18,
      textColorValue: 0xFF1D1917,
      material: ChassisMaterial.softCeramic,
    ),
    CameraColorway(
      id: 'forest_film',
      name: 'Forest Film',
      tagline: 'British racing green leatherette & satin brass',
      bodyColorValue: 0xFF1C352B,
      topPlateColorValue: 0xFF27473A,
      accentColorValue: 0xFFE0A82E,
      dialColorValue: 0xFFD4B26A,
      bezelColorValue: 0xFF0F1E18,
      textColorValue: 0xFFF2EFE9,
      material: ChassisMaterial.leatherette,
    ),
    CameraColorway(
      id: 'cobalt_night',
      name: 'Cobalt Night',
      tagline: 'Deep Aegean anodized blue & cyber cyan',
      bodyColorValue: 0xFF152238,
      topPlateColorValue: 0xFF1F3252,
      accentColorValue: 0xFF38BDF8,
      dialColorValue: 0xFF2A426B,
      bezelColorValue: 0xFF0B1320,
      textColorValue: 0xFFF0F6FF,
      material: ChassisMaterial.matteAnodized,
    ),
    CameraColorway(
      id: 'matcha_ceramic',
      name: 'Matcha Ceramic',
      tagline: 'Muted sage green porcelain with warm terracotta',
      bodyColorValue: 0xFF8CA087,
      topPlateColorValue: 0xFFA2B69D,
      accentColorValue: 0xFFD96B43,
      dialColorValue: 0xFFEBE8DE,
      bezelColorValue: 0xFF283026,
      textColorValue: 0xFF1C231A,
      material: ChassisMaterial.softCeramic,
    ),
    CameraColorway(
      id: 'smoked_translucent',
      name: 'Smoked Ice',
      tagline: 'Retro translucent dark polymer & neon amber',
      bodyColorValue: 0xFF262A34,
      topPlateColorValue: 0xFF363C4A,
      accentColorValue: 0xFFFFB703,
      dialColorValue: 0xFF4B5366,
      bezelColorValue: 0xFF14171D,
      textColorValue: 0xFFEBF0FA,
      material: ChassisMaterial.translucentPoly,
    ),
    CameraColorway(
      id: 'chalk_studio',
      name: 'Chalk Studio',
      tagline: 'Minimalist warm bone white & obsidian chrome',
      bodyColorValue: 0xFFE9E6DF,
      topPlateColorValue: 0xFFF4F1EB,
      accentColorValue: 0xFFFF4D2E,
      dialColorValue: 0xFFD3CFC6,
      bezelColorValue: 0xFF222224,
      textColorValue: 0xFF18181A,
      material: ChassisMaterial.softCeramic,
    ),
    CameraColorway(
      id: 'acid_retro',
      name: 'Acid Retro',
      tagline: 'High-voltage lime shutter & titanium slate',
      bodyColorValue: 0xFF232528,
      topPlateColorValue: 0xFF34383D,
      accentColorValue: 0xFFB7FF2A,
      dialColorValue: 0xFF484D54,
      bezelColorValue: 0xFF101214,
      textColorValue: 0xFFF6F9F0,
      material: ChassisMaterial.brushedMetal,
    ),
  ];

  static CameraColorway byId(String id, [List<CameraColorway> customList = const []]) {
    for (final c in customList) {
      if (c.id == id) return c;
    }
    for (final c in presets) {
      if (c.id == id) return c;
    }
    return presets.first;
  }
}
