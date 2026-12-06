import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/lut/filter_thumbnail_cache.dart';
import '../core/models/film_style.dart';

/// Rounded thumbnail tile rendering a real 3D LUT-graded sample preview
/// for a [FilmStyle], with a tinted gradient placeholder while warming up.
class FilterThumbnailTile extends StatefulWidget {
  const FilterThumbnailTile({
    super.key,
    required this.style,
    this.size = 62,
    this.borderRadius = 14,
    this.selected = false,
    this.accentColor = const Color(0xFFFFD60A),
    this.showCheckmark = false,
  });

  final FilmStyle style;
  final double size;
  final double borderRadius;
  final bool selected;
  final Color accentColor;
  final bool showCheckmark;

  @override
  State<FilterThumbnailTile> createState() => _FilterThumbnailTileState();
}

class _FilterThumbnailTileState extends State<FilterThumbnailTile> {
  Uint8List? _bytes;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
  }

  @override
  void didUpdateWidget(covariant FilterThumbnailTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_styleSignature(oldWidget.style) != _styleSignature(widget.style)) {
      _loadThumbnail();
    }
  }

  String _styleSignature(FilmStyle s) =>
      '${s.id}|${s.builtInLutKey}|${s.customLutFilePath ?? ''}|'
      '${s.defaultIntensity}|${s.contrast}|${s.temperature}|'
      '${s.tint}|${s.saturation}|${s.grainAmount}|${s.halation}|${s.vignette}';

  void _loadThumbnail() {
    final token = ++_loadToken;
    final cached = FilterThumbnailCache.instance.getCached(widget.style);
    if (cached != null) {
      if (_bytes != cached) {
        _bytes = cached;
      }
      return;
    }

    _bytes = null;
    FilterThumbnailCache.instance.getThumbnail(widget.style).then((bytes) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _bytes = bytes;
      });
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final innerRadius =
        (widget.borderRadius - 2.0).clamp(2.0, widget.borderRadius);
    final pip = widget.style.pipColor;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.all(widget.selected ? 2.0 : 1.0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: widget.selected
                ? widget.accentColor
                : const Color(0x2BFFFFFF),
            width: widget.selected ? 2.5 : 1.0,
          ),
          boxShadow: widget.selected
              ? [
                  BoxShadow(
                    color: widget.accentColor.withValues(alpha: 0.30),
                    blurRadius: 10,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(innerRadius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      pip.withValues(alpha: 0.45),
                      const Color(0xFF171920),
                    ],
                  ),
                ),
              ),
              if (_bytes != null)
                Image.memory(
                  _bytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                ),
              if (widget.showCheckmark)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: widget.accentColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xCC000000),
                        width: 1.2,
                      ),
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 12,
                      color: Colors.black,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Halide / Apple Photos–inspired horizontal visual preset strip with
/// LUT-graded thumbnails, active look subtitle, strength slider, and manage pill.
class FilterPresetStrip extends StatelessWidget {
  const FilterPresetStrip({
    super.key,
    required this.styles,
    required this.activeStyle,
    required this.intensity,
    required this.onSelectStyle,
    required this.onIntensityChanged,
    this.onManageTap,
    this.accentColor = const Color(0xFFFFD60A),
    this.showHeaderDetails = true,
  });

  final List<FilmStyle> styles;
  final FilmStyle activeStyle;
  final double intensity;
  final ValueChanged<FilmStyle> onSelectStyle;
  final ValueChanged<double> onIntensityChanged;
  final VoidCallback? onManageTap;
  final Color accentColor;
  final bool showHeaderDetails;

  @override
  Widget build(BuildContext context) {
    final clampedIntensity = intensity.clamp(0.0, 1.0);
    final showStrengthSlider = showHeaderDetails && activeStyle.id != 'zero';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: const Color(0xD9111216),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x1CFFFFFF), width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showHeaderDetails) ...[
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: activeStyle.pipColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        activeStyle.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      if (activeStyle.subtitle.isNotEmpty)
                        Text(
                          activeStyle.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF9EA4B0),
                            fontSize: 10.5,
                            height: 1.2,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onManageTap != null) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onManageTap,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF22252E),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0x26FFFFFF),
                          width: 0.8,
                        ),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 12,
                            color: Colors.white70,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Manage',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (showStrengthSlider) ...[
              const SizedBox(height: 2),
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    const Text(
                      'Strength',
                      style: TextStyle(
                        color: Color(0xFF9EA4B0),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderThemeData(
                          trackHeight: 2.5,
                          activeTrackColor: accentColor,
                          inactiveTrackColor: const Color(0x33FFFFFF),
                          thumbColor: Colors.white,
                          overlayColor: accentColor.withValues(alpha: 0.16),
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: const RoundSliderOverlayShape(
                            overlayRadius: 11,
                          ),
                        ),
                        child: Slider(
                          value: clampedIntensity,
                          min: 0.0,
                          max: 1.0,
                          onChanged: onIntensityChanged,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 34,
                      child: Text(
                        '${(clampedIntensity * 100).round()}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 6),
          ],
          SizedBox(
            height: 80,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              itemCount: styles.length,
              separatorBuilder: (_, _) => const SizedBox(width: 9),
              itemBuilder: (context, index) {
                final style = styles[index];
                final isSelected = style.id == activeStyle.id;
                return SizedBox(
                  width: 62,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelectStyle(style),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilterThumbnailTile(
                          style: style,
                          size: 56,
                          borderRadius: 13,
                          selected: isSelected,
                          accentColor: accentColor,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          style.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isSelected
                                ? accentColor
                                : const Color(0xFFD1D5DB),
                            fontSize: 10.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w500,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
