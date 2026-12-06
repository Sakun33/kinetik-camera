import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/lut/lut_texture_cache.dart';
import '../../core/models/colorway.dart';
import '../../core/models/film_style.dart';

/// Tactile Film Styles & Recipes manager:
/// - Reorder styles on the physical Style Dial
/// - Toggle dial visibility & fine-tune default recipe parameters
/// - Import & export standard 3D `.cube` LUT files
/// - Create custom Film Recipes on top of any built-in base LUT
class StylesManagerScreen extends StatefulWidget {
  const StylesManagerScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  @override
  State<StylesManagerScreen> createState() => _StylesManagerScreenState();
}

class _StylesManagerScreenState extends State<StylesManagerScreen> {
  final Set<String> _expandedIds = <String>{};
  bool _isBusy = false;

  static const List<int> _pipPalette = [
    0xFFFF6B2B,
    0xFFE63946,
    0xFFF4B97A,
    0xFFE9C46A,
    0xFF34C759,
    0xFF38BDF8,
    0xFF6B8E9B,
    0xFFBF5AF2,
    0xFFC7C2B4,
    0xFFE5E5EA,
  ];

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? const Color(0xFFB42318) : const Color(0xFF1F242D),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _importCubeLut() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.any,
        dialogTitle: 'Import 3D .cube LUT',
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      final raw = utf8.decode(bytes);
      final cleanName = picked.name.replaceAll(
        RegExp(r'\.cube$', caseSensitive: false),
        '',
      );
      final imported = await widget.controller.importCubeLut(raw, cleanName);
      if (!mounted) return;
      setState(() {
        _expandedIds.add(imported.id);
      });
      _showSnack('Imported "${imported.name}" onto Style Dial.');
    } on FormatException {
      _showSnack(
        'Could not decode file as UTF-8 text. Select a valid ASCII .cube LUT.',
        isError: true,
      );
    } catch (e) {
      _showSnack(
        'Invalid .cube LUT: ${e.toString().replaceFirst('CubeLutParseException: ', '')}',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _exportCubeLut(FilmStyle style) async {
    try {
      final lut = await LutTextureCache.instance.getLut(style);
      final cubeText = lut.toCubeString();
      final safeName = _sanitizeFileName(style.name);
      final fileName = '$safeName.cube';
      final bytes = Uint8List.fromList(utf8.encode(cubeText));

      try {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                bytes,
                mimeType: 'text/plain',
                name: fileName,
              ),
            ],
            fileNameOverrides: [fileName],
            subject: '$fileName — Kinetik 3D LUT',
          ),
        );
        return;
      } catch (_) {
        try {
          await SharePlus.instance.share(
            ShareParams(
              text: cubeText,
              subject: fileName,
            ),
          );
          return;
        } catch (_) {
          // Clipboard fallback when native share sheet is unavailable.
          await Clipboard.setData(ClipboardData(text: cubeText));
          _showSnack('Copied $fileName LUT data to clipboard.');
          return;
        }
      }
    } catch (e) {
      _showSnack('Failed to export .cube LUT: $e', isError: true);
    }
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return cleaned.isEmpty ? 'kinetik_lut' : cleaned;
  }

  Future<void> _openCreateRecipeSheet(CameraColorway colorway) async {
    final created = await showModalBottomSheet<FilmStyle>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14161A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => _CreateRecipeSheet(
        colorway: colorway,
        pipPalette: _pipPalette,
      ),
    );
    if (created != null) {
      await widget.controller.addCustomStyle(created);
      await widget.controller.selectStyle(created.id);
      if (mounted) {
        setState(() {
          _expandedIds.add(created.id);
        });
        _showSnack('Saved recipe "${created.name}" to Style Dial.');
      }
    }
  }

  Future<void> _confirmDeleteStyle(FilmStyle style) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF181A1F),
        title: Text('Delete "${style.name}"?'),
        content: const Text(
          'This custom film recipe or imported LUT will be permanently removed from your Style Dial.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD92D20),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteCustomStyle(style.id);
      if (mounted) {
        setState(() => _expandedIds.remove(style.id));
        _showSnack('Removed "${style.name}".');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final colorway = widget.controller.activeColorway;
        final accent = colorway.accentColor;
        final styles = widget.controller.styles;
        final activeId = widget.controller.activeStyle.id;
        final dialCount = widget.controller.dialStyles.length;

        return Scaffold(
          backgroundColor: const Color(0xFF0D0E11),
          appBar: AppBar(
            backgroundColor: const Color(0xFF121418),
            foregroundColor: const Color(0xFFF3F4F6),
            elevation: 0,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FILM STYLES & LUTS',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  'Dial Order, Recipes & 3D .cube Manager',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              // Top action strip
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF14161B),
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _isBusy ? null : _importCubeLut,
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: accent.computeLuminance() > 0.55
                                ? const Color(0xFF111214)
                                : Colors.white,
                          ),
                          icon: const Icon(Icons.file_upload_outlined, size: 18),
                          label: const Text('Import .cube LUT'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _openCreateRecipeSheet(colorway),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFF3F4F6),
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                          label: const Text('Create Film Recipe'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$dialCount of ${styles.length} styles mounted on physical Style Dial. Drag handles to reorder.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF9CA3AF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                  buildDefaultDragHandles: false,
                  itemCount: styles.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final adjusted = newIndex > oldIndex ? newIndex + 1 : newIndex;
                    widget.controller.reorderStyles(oldIndex, adjusted);
                  },
                  proxyDecorator: (child, index, animation) {
                    return Material(
                      color: Colors.transparent,
                      elevation: 8,
                      borderRadius: BorderRadius.circular(14),
                      child: child,
                    );
                  },
                  itemBuilder: (context, index) {
                    final style = styles[index];
                    final isActive = style.id == activeId;
                    final isExpanded = _expandedIds.contains(style.id);

                    return Container(
                      key: ValueKey<String>(style.id),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF17191F),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isActive
                              ? accent
                              : Colors.white.withValues(alpha: 0.09),
                          width: isActive ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() {
                                if (isExpanded) {
                                  _expandedIds.remove(style.id);
                                } else {
                                  _expandedIds.add(style.id);
                                }
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: const Padding(
                                      padding: EdgeInsets.only(right: 10),
                                      child: Icon(
                                        Icons.drag_indicator_rounded,
                                        color: Color(0xFF6B7280),
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () =>
                                        widget.controller.selectStyle(style.id),
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: style.pipColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isActive
                                              ? Colors.white
                                              : Colors.white
                                                  .withValues(alpha: 0.25),
                                          width: isActive ? 2.0 : 1.0,
                                        ),
                                        boxShadow: isActive
                                            ? [
                                                BoxShadow(
                                                  color: style.pipColor
                                                      .withValues(alpha: 0.6),
                                                  blurRadius: 6,
                                                ),
                                              ]
                                            : null,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            Text(
                                              style.name,
                                              style: const TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFF9FAFB),
                                              ),
                                            ),
                                            _TagBadge(
                                              label: style.category.label
                                                  .toUpperCase(),
                                              color: const Color(0xFF262A34),
                                              textColor:
                                                  const Color(0xFFD1D5DB),
                                            ),
                                            if (style.isCustomRecipe)
                                              _TagBadge(
                                                label: 'RECIPE',
                                                color: accent.withValues(
                                                    alpha: 0.18),
                                                textColor: accent,
                                              )
                                            else if (!style.isBuiltIn)
                                              _TagBadge(
                                                label: '.CUBE',
                                                color: const Color(0xFF1E3A5F),
                                                textColor:
                                                    const Color(0xFF7DD3FC),
                                              ),
                                            if (isActive)
                                              _TagBadge(
                                                label: 'ACTIVE',
                                                color: accent,
                                                textColor:
                                                    accent.computeLuminance() >
                                                            0.55
                                                        ? Colors.black
                                                        : Colors.white,
                                              ),
                                          ],
                                        ),
                                        if (style.subtitle.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            style.subtitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF9CA3AF),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Switch.adaptive(
                                        value: style.visibleOnDial,
                                        activeTrackColor: accent,
                                        onChanged: (visible) {
                                          widget.controller.updateStyle(
                                            style.copyWith(
                                                visibleOnDial: visible),
                                          );
                                        },
                                      ),
                                      const Text(
                                        'DIAL',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.8,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Icon(
                                    isExpanded
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    color: const Color(0xFF9CA3AF),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (isExpanded)
                            Container(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFF111318),
                                borderRadius: const BorderRadius.vertical(
                                  bottom: Radius.circular(14),
                                ),
                                border: Border(
                                  top: BorderSide(
                                    color:
                                        Colors.white.withValues(alpha: 0.06),
                                  ),
                                ),
                              ),
                              child: Column(
                                children: [
                                  _TuningSlider(
                                    label: 'Default Intensity',
                                    valueLabel:
                                        '${(style.defaultIntensity * 100).round()}%',
                                    value: style.defaultIntensity
                                        .clamp(0.0, 1.0),
                                    min: 0.0,
                                    max: 1.0,
                                    accentColor: accent,
                                    onChanged: (v) => widget.controller
                                        .updateStyle(
                                            style.copyWith(defaultIntensity: v)),
                                  ),
                                  _TuningSlider(
                                    label: 'Grain Amount',
                                    valueLabel:
                                        '${(style.grainAmount * 100).round()}%',
                                    value: style.grainAmount.clamp(0.0, 1.0),
                                    min: 0.0,
                                    max: 1.0,
                                    accentColor: accent,
                                    onChanged: (v) => widget.controller
                                        .updateStyle(
                                            style.copyWith(grainAmount: v)),
                                  ),
                                  _TuningSlider(
                                    label: 'Halation',
                                    valueLabel:
                                        '${(style.halation * 100).round()}%',
                                    value: style.halation.clamp(0.0, 1.0),
                                    min: 0.0,
                                    max: 1.0,
                                    accentColor: accent,
                                    onChanged: (v) => widget.controller
                                        .updateStyle(
                                            style.copyWith(halation: v)),
                                  ),
                                  _TuningSlider(
                                    label: 'Contrast',
                                    valueLabel:
                                        style.contrast.toStringAsFixed(2),
                                    value: style.contrast.clamp(0.6, 1.4),
                                    min: 0.6,
                                    max: 1.4,
                                    accentColor: accent,
                                    onChanged: (v) => widget.controller
                                        .updateStyle(
                                            style.copyWith(contrast: v)),
                                  ),
                                  _TuningSlider(
                                    label: 'Color Temp',
                                    valueLabel:
                                        '${style.temperature >= 0 ? '+' : ''}${style.temperature.toStringAsFixed(2)}',
                                    value: style.temperature.clamp(-1.0, 1.0),
                                    min: -1.0,
                                    max: 1.0,
                                    accentColor: accent,
                                    onChanged: (v) => widget.controller
                                        .updateStyle(
                                            style.copyWith(temperature: v)),
                                  ),
                                  const SizedBox(height: 8),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: () {
                                            widget.controller
                                                .selectStyle(style.id);
                                            _showSnack(
                                                'Selected "${style.name}".');
                                          },
                                          icon: const Icon(
                                            Icons.check_circle_outline,
                                            size: 16,
                                          ),
                                          label: Text(
                                            isActive
                                                ? 'Mounted on Viewfinder'
                                                : 'Select Style',
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: () =>
                                              _exportCubeLut(style),
                                          icon: const Icon(
                                            Icons.ios_share_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Export .cube'),
                                        ),
                                        if (!style.isBuiltIn)
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                _confirmDeleteStyle(style),
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor:
                                                  const Color(0xFFF87171),
                                              side: const BorderSide(
                                                color: Color(0x55F87171),
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 16,
                                            ),
                                            label: const Text('Delete'),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TagBadge extends StatelessWidget {
  const _TagBadge({
    required this.label,
    required this.color,
    required this.textColor,
  });

  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
          color: textColor,
        ),
      ),
    );
  }
}

class _TuningSlider extends StatelessWidget {
  const _TuningSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.accentColor,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final Color accentColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD1D5DB),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: accentColor,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: accentColor,
              inactiveColor: const Color(0xFF2B2F3A),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _CreateRecipeSheet extends StatefulWidget {
  const _CreateRecipeSheet({
    required this.colorway,
    required this.pipPalette,
  });

  final CameraColorway colorway;
  final List<int> pipPalette;

  @override
  State<_CreateRecipeSheet> createState() => _CreateRecipeSheetState();
}

class _CreateRecipeSheetState extends State<_CreateRecipeSheet> {
  final TextEditingController _nameController = TextEditingController();
  late FilmStyle _baseStyle;
  StyleCategory _category = StyleCategory.creative;
  late int _pipColorValue;
  double _intensity = 0.92;
  double _grain = 0.20;
  double _halation = 0.12;
  double _contrast = 1.04;
  double _temp = 0.05;

  @override
  void initState() {
    super.initState();
    _baseStyle = FilmStyle.defaults[1]; // Kinetik Cine default base
    _pipColorValue = widget.pipPalette.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _selectBase(FilmStyle base) {
    setState(() {
      _baseStyle = base;
      _intensity = base.defaultIntensity;
      _grain = base.grainAmount;
      _halation = base.halation;
      _contrast = base.contrast;
      _temp = base.temperature;
    });
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    final recipe = FilmStyle(
      id: 'recipe_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      subtitle: 'Custom recipe · Base ${_baseStyle.name}',
      category: _category,
      pipColorValue: _pipColorValue,
      builtInLutKey: _baseStyle.builtInLutKey,
      isBuiltIn: false,
      isCustomRecipe: true,
      visibleOnDial: true,
      defaultIntensity: _intensity,
      grainAmount: _grain,
      grainSize: _baseStyle.grainSize,
      halation: _halation,
      vignette: _baseStyle.vignette,
      contrast: _contrast,
      temperature: _temp,
    );
    Navigator.of(context).pop(recipe);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.colorway.accentColor;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'CREATE FILM RECIPE',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.3,
                color: Color(0xFFF9FAFB),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Recipe Name',
                hintText: 'e.g. Dusk Kodak 500T',
                filled: true,
                fillColor: const Color(0xFF1D2028),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            const Text(
              'Base 3D LUT',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFFD1D5DB),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: FilmStyle.defaults.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final base = FilmStyle.defaults[idx];
                  final selected = base.id == _baseStyle.id;
                  return ChoiceChip(
                    selected: selected,
                    selectedColor: accent.withValues(alpha: 0.25),
                    avatar: CircleAvatar(
                      backgroundColor: base.pipColor,
                      radius: 6,
                    ),
                    label: Text(base.name),
                    onSelected: (_) => _selectBase(base),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Category',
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
                for (final cat in StyleCategory.values)
                  ChoiceChip(
                    selected: _category == cat,
                    selectedColor: accent.withValues(alpha: 0.25),
                    label: Text(cat.label),
                    onSelected: (_) => setState(() => _category = cat),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Dial Pip Color',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFFD1D5DB),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final hex in widget.pipPalette)
                  GestureDetector(
                    onTap: () => setState(() => _pipColorValue = hex),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _pipColorValue == hex
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.2),
                          width: _pipColorValue == hex ? 2.5 : 1.0,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _TuningSlider(
              label: 'Default Intensity',
              valueLabel: '${(_intensity * 100).round()}%',
              value: _intensity,
              min: 0.0,
              max: 1.0,
              accentColor: accent,
              onChanged: (v) => setState(() => _intensity = v),
            ),
            _TuningSlider(
              label: 'Grain Amount',
              valueLabel: '${(_grain * 100).round()}%',
              value: _grain,
              min: 0.0,
              max: 1.0,
              accentColor: accent,
              onChanged: (v) => setState(() => _grain = v),
            ),
            _TuningSlider(
              label: 'Halation',
              valueLabel: '${(_halation * 100).round()}%',
              value: _halation,
              min: 0.0,
              max: 1.0,
              accentColor: accent,
              onChanged: (v) => setState(() => _halation = v),
            ),
            _TuningSlider(
              label: 'Contrast',
              valueLabel: _contrast.toStringAsFixed(2),
              value: _contrast,
              min: 0.6,
              max: 1.4,
              accentColor: accent,
              onChanged: (v) => setState(() => _contrast = v),
            ),
            _TuningSlider(
              label: 'Temperature',
              valueLabel:
                  '${_temp >= 0 ? '+' : ''}${_temp.toStringAsFixed(2)}',
              value: _temp,
              min: -1.0,
              max: 1.0,
              accentColor: accent,
              onChanged: (v) => setState(() => _temp = v),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _nameController.text.trim().isEmpty ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: accent.computeLuminance() > 0.55
                      ? Colors.black
                      : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Film Recipe'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
