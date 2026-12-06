import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/models/colorway.dart';
import '../../widgets/knurled_dial.dart';
import '../../widgets/shutter_button.dart';
import '../../widgets/tactile_chassis.dart';

enum _ColorChannel {
  body('Body'),
  topPlate('Top Plate'),
  accent('Accent / Shutter'),
  dial('Dials'),
  bezel('Bezel'),
  text('Text');

  const _ColorChannel(this.label);
  final String label;
}

/// Interactive Colorway Studio:
/// - Live tilt-lit 3D camera body preview (`TactileChassis` + `KnurledDial` + `TactileShutterButton`)
/// - Horizontal Presets & Custom Skins gallery
/// - Custom Mixer (name, 5 `ChassisMaterial` finishes, 6 color channels)
/// - Die-cut Camera Stickers tray
/// - `KINETIK1:...` QR Code Share & Import dialog
class ColorwayStudioScreen extends StatefulWidget {
  const ColorwayStudioScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  @override
  State<ColorwayStudioScreen> createState() => _ColorwayStudioScreenState();
}

class _ColorwayStudioScreenState extends State<ColorwayStudioScreen> {
  late CameraColorway _draft;
  late TextEditingController _nameController;
  _ColorChannel _activeChannel = _ColorChannel.body;
  Offset _manualLightDelta = Offset.zero;
  int _dialPreviewTicks = 0;

  static const List<int> _studioSwatches = [
    0xFF1D1E22, // Braun Matte
    0xFF141518, // Obsidian
    0xFF2B2D33, // Gunmetal
    0xFF393D45, // Titanium Slate
    0xFFD9DCE0, // Leica Silver
    0xFFF4F1EB, // Chalk White
    0xFFE9E6DF, // Warm Bone
    0xFF101114, // Deep Bezel
    0xFFFF5A1F, // Signal Orange
    0xFFE63946, // Crimson Tally
    0xFFE26D4A, // Persimmon Coral
    0xFFE0A82E, // Brass Gold
    0xFFFFB703, // Amber Glow
    0xFFB7FF2A, // Acid Lime
    0xFF34C759, // Emerald
    0xFF1C352B, // Racing Green
    0xFF8CA087, // Matcha Sage
    0xFF152238, // Cobalt Night
    0xFF38BDF8, // Cyber Cyan
    0xFFD4B26A, // Satin Brass
  ];

  @override
  void initState() {
    super.initState();
    _draft = widget.controller.activeColorway;
    _nameController = TextEditingController(text: _draft.name);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _loadColorwayIntoMixer(CameraColorway colorway) {
    setState(() {
      _draft = colorway;
      if (_nameController.text != colorway.name) {
        _nameController.text = colorway.name;
      }
    });
  }

  int _channelColorValue(_ColorChannel channel) {
    return switch (channel) {
      _ColorChannel.body => _draft.bodyColorValue,
      _ColorChannel.topPlate => _draft.topPlateColorValue,
      _ColorChannel.accent => _draft.accentColorValue,
      _ColorChannel.dial => _draft.dialColorValue,
      _ColorChannel.bezel => _draft.bezelColorValue,
      _ColorChannel.text => _draft.textColorValue,
    };
  }

  void _setChannelColorValue(_ColorChannel channel, int hex) {
    setState(() {
      _draft = switch (channel) {
        _ColorChannel.body => _draft.copyWith(bodyColorValue: hex),
        _ColorChannel.topPlate => _draft.copyWith(topPlateColorValue: hex),
        _ColorChannel.accent => _draft.copyWith(accentColorValue: hex),
        _ColorChannel.dial => _draft.copyWith(dialColorValue: hex),
        _ColorChannel.bezel => _draft.copyWith(bezelColorValue: hex),
        _ColorChannel.text => _draft.copyWith(textColorValue: hex),
      };
    });
  }

  Future<void> _saveCustomSkin() async {
    final cleanName = _nameController.text.trim().isEmpty
        ? 'Custom Studio'
        : _nameController.text.trim();
    final id = _draft.isCustom && _draft.id.startsWith('custom_')
        ? _draft.id
        : 'custom_${DateTime.now().microsecondsSinceEpoch}';

    final toSave = _draft.copyWith(
      id: id,
      name: cleanName,
      tagline: 'Custom ${_draft.material.label} finish',
      isCustom: true,
    );
    await widget.controller.saveCustomColorway(toSave);
    if (!mounted) return;
    setState(() {
      _draft = toSave;
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved & equipped "${toSave.name}"'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openShareImportDialog() async {
    final shareColorway = _draft.copyWith(
      name: _nameController.text.trim().isEmpty
          ? _draft.name
          : _nameController.text.trim(),
    );

    final imported = await showDialog<CameraColorway>(
      context: context,
      builder: (ctx) => _ShareImportSkinDialog(colorway: shareColorway),
    );

    if (imported != null) {
      final saved = imported.copyWith(
        id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
        isCustom: true,
      );
      await widget.controller.saveCustomColorway(saved);
      if (!mounted) return;
      _loadColorwayIntoMixer(saved);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Imported skin "${saved.name}"'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.controller,
        widget.controller.tiltLighting,
      ]),
      builder: (context, _) {
        final tilt = widget.controller.tiltLighting;
        final lx = (tilt.lightX + _manualLightDelta.dx).clamp(-1.0, 1.0);
        final ly = (tilt.lightY + _manualLightDelta.dy).clamp(-1.0, 1.0);
        final allColorways = widget.controller.allColorways;
        final activeSavedId = widget.controller.activeColorway.id;
        final activeStickerIds = widget.controller.settings.stickerIds;
        final activeStickers = widget.controller.activeStickers;
        final accent = _draft.accentColor;
        final selectedChannelHex = _channelColorValue(_activeChannel);

        return Scaffold(
          backgroundColor: const Color(0xFF0C0D10),
          appBar: AppBar(
            backgroundColor: const Color(0xFF121418),
            foregroundColor: const Color(0xFFF3F4F6),
            elevation: 0,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'COLORWAY STUDIO',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  'Hardware Chassis, Materials & QR Skins',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextButton.icon(
                  onPressed: _openShareImportDialog,
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                  ),
                  icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                  label: const Text('Share / Import'),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            children: [
              // 1. Live Tilt-Lit Mini 3D Camera Body Preview
              GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    _manualLightDelta = Offset(
                      (_manualLightDelta.dx + details.delta.dx * 0.008)
                          .clamp(-0.9, 0.9),
                      (_manualLightDelta.dy + details.delta.dy * 0.008)
                          .clamp(-0.9, 0.9),
                    );
                  });
                },
                onDoubleTap: () => setState(() => _manualLightDelta = Offset.zero),
                child: SizedBox(
                  height: 212,
                  child: TactileChassis(
                    colorway: _draft,
                    lightX: lx,
                    lightY: ly,
                    stickers: activeStickers,
                    borderRadius: 24,
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                    nameplateText: _nameController.text.trim().isEmpty
                        ? 'KINETIK-1'
                        : _nameController.text.trim().toUpperCase(),
                    topPlateFraction: 0.28,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Mini Top Plate Deck (KnurledDial + ShutterButton)
                        Row(
                          children: [
                            Expanded(
                              child: KnurledDial(
                                axis: Axis.horizontal,
                                colorway: _draft,
                                lightX: lx,
                                lightY: ly,
                                height: 38,
                                label: 'STYLE',
                                valueLabel: _dialPreviewTicks == 0
                                    ? 'TILT'
                                    : '${_dialPreviewTicks > 0 ? '+' : ''}$_dialPreviewTicks',
                                onStep: (delta) {
                                  widget.controller.audioHaptics.playDialTick();
                                  setState(() => _dialPreviewTicks += delta);
                                },
                              ),
                            ),
                            const SizedBox(width: 14),
                            TactileShutterButton(
                              size: 54,
                              colorway: _draft,
                              lightX: lx,
                              lightY: ly,
                              onPressed: () {
                                widget.controller.audioHaptics.playShutter();
                              },
                            ),
                          ],
                        ),
                        // Recessed Mini Lens & Finish Readout
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: _draft.bezelColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      const Color(0xFF1F2937),
                                      const Color(0xFF07080A),
                                      accent.withValues(alpha: 0.35),
                                    ],
                                    stops: const [0.0, 0.72, 1.0],
                                  ),
                                  border: Border.all(
                                    color: _draft.dialColor,
                                    width: 2.5,
                                  ),
                                ),
                                child: Center(
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: accent.withValues(alpha: 0.75),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _nameController.text.trim().isEmpty
                                          ? _draft.name
                                          : _nameController.text.trim(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: _draft.textColor,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_draft.material.label} · Drag body to preview light',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF9CA3AF),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // 2. Horizontal Presets Gallery
              _SectionTitle(
                title: 'PRESETS & SAVED SKINS',
                subtitle: '${allColorways.length} finishes available',
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 106,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: allColorways.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, idx) {
                    final cw = allColorways[idx];
                    final isEquipped = cw.id == activeSavedId;
                    return GestureDetector(
                      onTap: () {
                        widget.controller.selectColorway(cw.id);
                        _loadColorwayIntoMixer(cw);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 132,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16181E),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isEquipped
                                ? cw.accentColor
                                : Colors.white.withValues(alpha: 0.10),
                            width: isEquipped ? 2.0 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                _MiniColorPill(color: cw.topPlateColor),
                                const SizedBox(width: 4),
                                _MiniColorPill(color: cw.bodyColor),
                                const SizedBox(width: 4),
                                _MiniColorPill(color: cw.accentColor),
                                const Spacer(),
                                if (cw.isCustom)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cw.accentColor
                                          .withValues(alpha: 0.20),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'CUSTOM',
                                      style: TextStyle(
                                        fontSize: 8,
                                        fontWeight: FontWeight.w800,
                                        color: cw.accentColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cw.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFF3F4F6),
                                  ),
                                ),
                                Text(
                                  cw.material.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 22),

              // 3. Custom Mixer
              const _SectionTitle(
                title: 'CUSTOM MIXER',
                subtitle: 'Dial in material grain, chassis metals & accent',
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF15171D),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _nameController,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Colorway Name',
                        filled: true,
                        fillColor: const Color(0xFF1D2028),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (v) {
                        setState(() {
                          _draft = _draft.copyWith(name: v);
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Chassis Material',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD1D5DB),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final mat in ChassisMaterial.values)
                          ChoiceChip(
                            selected: _draft.material == mat,
                            selectedColor: accent.withValues(alpha: 0.25),
                            label: Text(mat.label),
                            onSelected: (_) {
                              setState(() {
                                _draft = _draft.copyWith(material: mat);
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _draft.material.subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Color Channel',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFD1D5DB),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final ch in _ColorChannel.values)
                          ChoiceChip(
                            selected: _activeChannel == ch,
                            selectedColor: accent.withValues(alpha: 0.24),
                            avatar: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: Color(_channelColorValue(ch)),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.4),
                                ),
                              ),
                            ),
                            label: Text(ch.label),
                            onSelected: (_) =>
                                setState(() => _activeChannel = ch),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final hex in _studioSwatches)
                          GestureDetector(
                            onTap: () =>
                                _setChannelColorValue(_activeChannel, hex),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Color(hex),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selectedChannelHex == hex
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.18),
                                  width: selectedChannelHex == hex ? 2.5 : 1.0,
                                ),
                                boxShadow: selectedChannelHex == hex
                                    ? [
                                        BoxShadow(
                                          color: Color(hex)
                                              .withValues(alpha: 0.65),
                                          blurRadius: 6,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _saveCustomSkin,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: accent.computeLuminance() > 0.55
                                  ? Colors.black
                                  : Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                            ),
                            icon: const Icon(Icons.save_outlined, size: 18),
                            label: const Text('Save Custom Skin'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: _openShareImportDialog,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_rounded, size: 18),
                          label: const Text('QR'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // 4. Camera Stickers Tray
              _SectionTitle(
                title: 'CAMERA STICKERS',
                subtitle:
                    '${activeStickerIds.length} attached · Tap badges to toggle on chassis',
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF15171D),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < CameraSticker.catalog.length; i++)
                      _StickerTile(
                        sticker: CameraSticker.catalog[i],
                        index: i,
                        selected: activeStickerIds
                            .contains(CameraSticker.catalog[i].id),
                        accentColor: accent,
                        onTap: () => widget.controller
                            .toggleSticker(CameraSticker.catalog[i].id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            color: Color(0xFFE5E7EB),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 11.5,
            color: Color(0xFF9CA3AF),
          ),
        ),
      ],
    );
  }
}

class _MiniColorPill extends StatelessWidget {
  const _MiniColorPill({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
    );
  }
}

class _StickerTile extends StatelessWidget {
  const _StickerTile({
    required this.sticker,
    required this.index,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final CameraSticker sticker;
  final int index;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tilt = (index.isEven ? -1 : 1) * 0.04;
    final isWhiteTint = sticker.tint.computeLuminance() > 0.85;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.16)
              : const Color(0xFF1C1F27),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? accentColor
                : Colors.white.withValues(alpha: 0.12),
            width: selected ? 1.6 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.rotate(
              angle: tilt,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: isWhiteTint ? const Color(0xFF141517) : sticker.tint,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: const Color(0xFFF6F4EE), width: 1.2),
                ),
                child: Text(
                  sticker.glyph,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isWhiteTint
                        ? const Color(0xFFF6F4EE)
                        : (sticker.tint.computeLuminance() > 0.55
                            ? const Color(0xFF141517)
                            : Colors.white),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              sticker.label,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFE5E7EB),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_circle, size: 15, color: accentColor),
            ],
          ],
        ),
      ),
    );
  }
}

class _ShareImportSkinDialog extends StatefulWidget {
  const _ShareImportSkinDialog({required this.colorway});

  final CameraColorway colorway;

  @override
  State<_ShareImportSkinDialog> createState() => _ShareImportSkinDialogState();
}

class _ShareImportSkinDialogState extends State<_ShareImportSkinDialog> {
  final TextEditingController _importController = TextEditingController();
  String? _errorText;
  bool _copied = false;

  @override
  void dispose() {
    _importController.dispose();
    super.dispose();
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  Future<void> _shareCode(String code) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: code,
          subject: '${widget.colorway.name} — Kinetik Camera Skin',
        ),
      );
    } catch (_) {
      await _copyCode(code);
    }
  }

  void _attemptImport() {
    final parsed = CameraColorway.tryFromShareCode(_importController.text);
    if (parsed == null) {
      setState(() {
        _errorText = 'Invalid code. Expected a KINETIK1:... skin string.';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.colorway.toShareCode();
    final accent = widget.colorway.accentColor;
    final screenH = MediaQuery.sizeOf(context).height;
    final qrSize = screenH < 680 ? 132.0 : 164.0;

    return Dialog(
      backgroundColor: const Color(0xFF15171D),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 380,
          maxHeight: math.min(640, screenH * 0.88),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'SHARE / IMPORT SKIN',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: Color(0xFFF9FAFB),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Clean QR Studio Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: [
                            SizedBox(
                              width: qrSize,
                              height: qrSize,
                              child: QrImageView(
                                data: code,
                                version: QrVersions.auto,
                                size: qrSize,
                                backgroundColor: Colors.white,
                                eyeStyle: const QrEyeStyle(
                                  eyeShape: QrEyeShape.square,
                                  color: Color(0xFF111214),
                                ),
                                dataModuleStyle: const QrDataModuleStyle(
                                  dataModuleShape: QrDataModuleShape.square,
                                  color: Color(0xFF111214),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              widget.colorway.name,
                              style: const TextStyle(
                                color: Color(0xFF111214),
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              widget.colorway.material.label,
                              style: const TextStyle(
                                color: Color(0xFF4B5563),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _copyCode(code),
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: accent.computeLuminance() > 0.55
                                  ? Colors.black
                                  : Colors.white,
                            ),
                            icon: Icon(
                              _copied ? Icons.check_rounded : Icons.copy_rounded,
                              size: 16,
                            ),
                            label: Text(_copied ? 'Copied!' : 'Copy Code'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _shareCode(code),
                            icon: const Icon(Icons.ios_share_rounded, size: 16),
                            label: const Text('Share'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: Color(0x22FFFFFF)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _importController,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                        ),
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: 'Paste KINETIK1:... Skin Code',
                          hintText: 'KINETIK1:eyJpZCI6...',
                          errorText: _errorText,
                          filled: true,
                          fillColor: const Color(0xFF1E2129),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (_) {
                          if (_errorText != null) {
                            setState(() => _errorText = null);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: _attemptImport,
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Import Skin'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
