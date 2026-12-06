import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/models/film_style.dart';
import '../../core/models/photo_entry.dart';
import '../photo_lab/photo_lab_screen.dart';

class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    super.key,
    required this.controller,
    required this.initialIndex,
    required this.entries,
  });

  final KinetikCameraController controller;
  final int initialIndex;
  final List<PhotoEntry> entries;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late List<PhotoEntry> _entries;
  late int _currentIndex;
  late final PageController _pageController;

  bool _showHud = true;
  bool _isExifExpanded = false;
  bool _isZoomed = false;
  bool _isSharing = false;
  double _dragOffsetY = 0.0;

  @override
  void initState() {
    super.initState();
    _entries = List<PhotoEntry>.from(widget.entries);
    _currentIndex = _entries.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _entries.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
    widget.controller.addListener(_onControllerUpdated);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    _pageController.dispose();
    super.dispose();
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    final rollById = {for (final e in widget.controller.filmRoll) e.id: e};
    final synced = <PhotoEntry>[];
    for (final existing in _entries) {
      final latest = rollById[existing.id];
      if (latest != null) {
        synced.add(latest);
      }
    }

    if (synced.isEmpty && _entries.isNotEmpty) {
      Navigator.of(context).maybePop();
      return;
    }

    setState(() {
      _entries = synced;
      if (_entries.isNotEmpty) {
        _currentIndex = _currentIndex.clamp(0, _entries.length - 1);
      }
    });
  }

  PhotoEntry? get _currentEntry =>
      _entries.isEmpty ? null : _entries[_currentIndex.clamp(0, _entries.length - 1)];

  FilmStyle? _findStyle(String styleId) {
    for (final s in widget.controller.styles) {
      if (s.id == styleId) return s;
    }
    for (final s in FilmStyle.defaults) {
      if (s.id == styleId) return s;
    }
    return null;
  }

  String _formatDuration(int ms) {
    final totalSec = math.max(0, ms ~/ 1000);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _formatTimestamp(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d  $hh:$mm';
  }

  Future<void> _shareEntry(PhotoEntry entry) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      final pathToRead =
          entry.isVideo ? entry.originalPath : entry.renderedPath;
      var bytes = await FileStore.instance.readBytes(pathToRead);
      bytes ??= await FileStore.instance.readBytes(entry.renderedPath);
      if (bytes == null) {
        _showToast('Media bytes unavailable for sharing');
        return;
      }

      final isMp4 = entry.isVideo && entry.originalPath.toLowerCase().endsWith('.mp4');
      final isMov = entry.isVideo && entry.originalPath.toLowerCase().endsWith('.mov');
      final ext = isMp4 ? 'mp4' : (isMov ? 'mov' : 'jpg');
      final mime = isMp4
          ? 'video/mp4'
          : (isMov ? 'video/quicktime' : 'image/jpeg');
      final name = 'kinetik_${entry.id}.$ext';

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: name,
              mimeType: mime,
            ),
          ],
          fileNameOverrides: [name],
          subject: 'Shot on Kinetik Camera (${entry.recipe.styleName})',
        ),
      );
    } catch (_) {
      if (mounted) {
        _showToast('Share sheet is unavailable in this runtime');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  Future<void> _confirmDelete(PhotoEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16181D),
        title: Text(
          entry.isVideo ? 'Delete Video?' : 'Delete Photo?',
          style: const TextStyle(color: Color(0xFFF3F4F6)),
        ),
        content: const Text(
          'This removes the negative, rendered edit, and any linked DNG RAW file from your Film Roll.',
          style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF3B30),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await widget.controller.deletePhoto(entry);
  }

  void _openPhotoLab(PhotoEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoLabScreen(
          controller: widget.controller,
          entry: entry,
        ),
      ),
    );
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 74),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final entry = _currentEntry;
    if (entry == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'No media in selection',
            style: TextStyle(color: Color(0xFF9CA3AF)),
          ),
        ),
      );
    }

    final colorway = widget.controller.activeColorway;
    final accent = colorway.accentColor;
    final dragAlpha = (1.0 - (_dragOffsetY.abs() / 320.0)).clamp(0.2, 1.0);
    final dragScale = (1.0 - (_dragOffsetY.abs() / 900.0)).clamp(0.76, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: dragAlpha),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Swipeable zoomable PageView with vertical drag-down to dismiss
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    setState(() {
                      if (_isExifExpanded) {
                        _isExifExpanded = false;
                      } else {
                        _showHud = !_showHud;
                      }
                    });
                  },
                  onVerticalDragUpdate: (_isZoomed || _isExifExpanded)
                      ? null
                      : (details) {
                          setState(() {
                            _dragOffsetY = math.max(0.0, _dragOffsetY + details.delta.dy);
                          });
                        },
                  onVerticalDragEnd: (_isZoomed || _isExifExpanded)
                      ? null
                      : (details) {
                          final vy = details.velocity.pixelsPerSecond.dy;
                          if (_dragOffsetY > 110 || vy > 520) {
                            Navigator.of(context).pop();
                          } else {
                            setState(() => _dragOffsetY = 0.0);
                          }
                        },
                  onVerticalDragCancel: () {
                    if (_dragOffsetY != 0.0) {
                      setState(() => _dragOffsetY = 0.0);
                    }
                  },
                  child: Transform.translate(
                    offset: Offset(0, _dragOffsetY),
                    child: Transform.scale(
                      scale: dragScale,
                      child: PageView.builder(
                        controller: _pageController,
                        physics: _isZoomed
                            ? const NeverScrollableScrollPhysics()
                            : const PageScrollPhysics(),
                        itemCount: _entries.length,
                        onPageChanged: (idx) {
                          setState(() {
                            _currentIndex = idx;
                            _isZoomed = false;
                          });
                        },
                        itemBuilder: (context, index) {
                          final item = _entries[index];
                          return _ZoomableMediaPage(
                            key: ValueKey('viewer_${item.id}_${item.renderedPath}'),
                            entry: item,
                            accent: accent,
                            durationText: _formatDuration(item.durationMs),
                            onZoomChanged: (zoomed) {
                              if (index == _currentIndex && _isZoomed != zoomed) {
                                setState(() => _isZoomed = zoomed);
                              }
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ),

                // 2. Top HUD bar
                if (_showHud && _dragOffsetY < 16)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xCC000000), Color(0x00000000)],
                        ),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Back',
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${_currentIndex + 1} / ${_entries.length}  •  ${entry.lensLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  _formatTimestamp(entry.capturedAt),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFFB0B7C3),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: entry.isFavorite ? 'Remove Favorite' : 'Favorite',
                            onPressed: () => widget.controller.toggleFavorite(entry),
                            icon: Icon(
                              entry.isFavorite
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: entry.isFavorite
                                  ? const Color(0xFFFFD60A)
                                  : Colors.white,
                            ),
                          ),
                          IconButton(
                            tooltip: 'EXIF & Film Recipe',
                            onPressed: () {
                              setState(() {
                                _isExifExpanded = !_isExifExpanded;
                              });
                            },
                            icon: Icon(
                              _isExifExpanded
                                  ? Icons.info_rounded
                                  : Icons.info_outline_rounded,
                              color: _isExifExpanded ? accent : Colors.white,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            onPressed: () => _confirmDelete(entry),
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFFF6B6B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // 3. Bottom Action Bar & Expandable EXIF + Film Recipe Sheet
                if (_showHud && _dragOffsetY < 16)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _buildBottomSheetAndActions(
                      entry: entry,
                      accent: accent,
                      maxHeight: constraints.maxHeight * 0.62,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomSheetAndActions({
    required PhotoEntry entry,
    required Color accent,
    required double maxHeight,
  }) {
    final style = _findStyle(entry.recipe.styleId);
    final pipColor = style?.pipColor ?? accent;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xEC101216),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: Color(0x28FFFFFF))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Expandable EXIF & Film Recipe Header Handle
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _isExifExpanded = !_isExifExpanded),
            onVerticalDragEnd: (details) {
              final vy = details.velocity.pixelsPerSecond.dy;
              if (vy < -150) {
                setState(() => _isExifExpanded = true);
              } else if (vy > 150) {
                setState(() => _isExifExpanded = false);
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: const Color(0x44FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: pipColor,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${entry.recipe.styleName} ${(entry.recipe.lutIntensity * 100).round()}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'ISO ${entry.iso} • ${entry.shutterDisplay} • ${entry.focalLengthMm}mm • f/${entry.aperture.toStringAsFixed(1)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: Color(0xFF9CA3AF),
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _isExifExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        size: 20,
                        color: const Color(0xFFD1D5DB),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Expandable EXIF & Film Recipe Content
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: _isExifExpanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: math.max(120.0, maxHeight - 96)),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Divider(color: Color(0x1FFFFFFF), height: 12),
                    const Text(
                      'EXIF & EXPOSURE TELEMETRY',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ExifSpecTile(label: 'ISO', value: '${entry.iso}'),
                        _ExifSpecTile(label: 'SHUTTER', value: entry.shutterDisplay),
                        _ExifSpecTile(
                          label: 'FOCAL',
                          value: '${entry.focalLengthMm}mm (${entry.lensLabel})',
                        ),
                        _ExifSpecTile(
                          label: 'APERTURE',
                          value: 'f/${entry.aperture.toStringAsFixed(1)}',
                        ),
                        _ExifSpecTile(label: 'KELVIN', value: '${entry.kelvin}K'),
                        _ExifSpecTile(label: 'PIPELINE', value: entry.pipelineName),
                        _ExifSpecTile(
                          label: 'SIZE',
                          value: '${entry.width}×${entry.height}',
                        ),
                        if (entry.hasRaw)
                          _ExifSpecTile(
                            label: 'RAW',
                            value: 'DNG Attached',
                            highlight: accent,
                          ),
                        if (entry.isVideo)
                          _ExifSpecTile(
                            label: 'DURATION',
                            value: _formatDuration(entry.durationMs),
                            highlight: const Color(0xFFFF453A),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'FILM RECIPE & COLOR SCIENCE',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ExifSpecTile(
                          label: 'STYLE',
                          value:
                              '${entry.recipe.styleName} (${(entry.recipe.lutIntensity * 100).round()}%)',
                          highlight: pipColor,
                        ),
                        _ExifSpecTile(
                          label: 'EXPOSURE',
                          value:
                              '${entry.recipe.exposure >= 0 ? '+' : ''}${entry.recipe.exposure.toStringAsFixed(2)} EV',
                        ),
                        _ExifSpecTile(
                          label: 'CONTRAST',
                          value: entry.recipe.contrast.toStringAsFixed(2),
                        ),
                        _ExifSpecTile(
                          label: 'GRAIN',
                          value: '${(entry.recipe.grainAmount * 100).round()}%',
                        ),
                        _ExifSpecTile(
                          label: 'HALATION',
                          value: '${(entry.recipe.halation * 100).round()}%',
                        ),
                        _ExifSpecTile(
                          label: 'VIGNETTE',
                          value: '${(entry.recipe.vignette * 100).round()}%',
                        ),
                        _ExifSpecTile(
                          label: 'CROP',
                          value: entry.recipe.cropAspectLabel,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF090A0D),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0x24FFFFFF)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              entry.recipe.toExifTag(),
                              style: const TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: Color(0xFFD1D5DB),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy EXIF Recipe Tag',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: entry.recipe.toExifTag()),
                              );
                              _showToast('EXIF recipe tag copied');
                            },
                            icon: const Icon(
                              Icons.copy_rounded,
                              size: 16,
                              color: Color(0xFF9CA3AF),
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

          // Primary Bottom Actions Row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: entry.isVideo ? null : () => _openPhotoLab(entry),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor:
                          accent.computeLuminance() > 0.55 ? Colors.black : Colors.white,
                      disabledBackgroundColor: const Color(0xFF1F232B),
                      disabledForegroundColor: const Color(0xFF6B7280),
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                    ),
                    icon: Icon(
                      entry.isVideo ? Icons.videocam_rounded : Icons.tune_rounded,
                      size: 18,
                    ),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        entry.isVideo ? 'Video Clip' : 'Develop in Photo Lab',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isSharing ? null : () => _shareEntry(entry),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0x36FFFFFF)),
                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
                    ),
                    icon: _isSharing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 17),
                    label: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Share', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomableMediaPage extends StatefulWidget {
  const _ZoomableMediaPage({
    super.key,
    required this.entry,
    required this.accent,
    required this.durationText,
    required this.onZoomChanged,
  });

  final PhotoEntry entry;
  final Color accent;
  final String durationText;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableMediaPage> createState() => _ZoomableMediaPageState();
}

class _ZoomableMediaPageState extends State<_ZoomableMediaPage> {
  final TransformationController _transformController = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transformController.addListener(_handleMatrixChanged);
  }

  @override
  void dispose() {
    _transformController.removeListener(_handleMatrixChanged);
    _transformController.dispose();
    super.dispose();
  }

  void _handleMatrixChanged() {
    final scale = _transformController.value.getMaxScaleOnAxis();
    final nextZoomed = scale > 1.05;
    if (nextZoomed != _zoomed) {
      _zoomed = nextZoomed;
      widget.onZoomChanged(nextZoomed);
      if (mounted) setState(() {});
    }
  }

  void _handleDoubleTap(TapDownDetails details, Size size) {
    if (_zoomed) {
      _transformController.value = Matrix4.identity();
      return;
    }
    const targetScale = 2.5;
    final dx = -details.localPosition.dx * (targetScale - 1.0);
    final dy = -details.localPosition.dy * (targetScale - 1.0);
    _transformController.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final provider = FileStore.instance.imageProviderForPath(widget.entry.renderedPath);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        TapDownDetails? doubleTapDetails;

        final mediaContent = provider != null
            ? Image(
                image: provider,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => _VideoOrMissingPlaceholder(
                  entry: widget.entry,
                  durationText: widget.durationText,
                  accent: widget.accent,
                ),
              )
            : _VideoOrMissingPlaceholder(
                entry: widget.entry,
                durationText: widget.durationText,
                accent: widget.accent,
              );

        return GestureDetector(
          onDoubleTapDown: (d) => doubleTapDetails = d,
          onDoubleTap: () {
            if (doubleTapDetails != null) {
              _handleDoubleTap(doubleTapDetails!, size);
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              InteractiveViewer(
                transformationController: _transformController,
                minScale: 1.0,
                maxScale: 5.0,
                panEnabled: _zoomed,
                scaleEnabled: true,
                child: Center(child: mediaContent),
              ),
              if (widget.entry.isVideo)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xBB0D0F14),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0x44FFFFFF)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.play_circle_filled_rounded,
                          color: widget.accent,
                          size: 26,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'PRO VIDEO  •  ${widget.durationText}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _VideoOrMissingPlaceholder extends StatelessWidget {
  const _VideoOrMissingPlaceholder({
    required this.entry,
    required this.durationText,
    required this.accent,
  });

  final PhotoEntry entry;
  final String durationText;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(24),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF13161C),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x28FFFFFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            entry.isVideo
                ? Icons.movie_creation_outlined
                : Icons.broken_image_outlined,
            size: 52,
            color: accent,
          ),
          const SizedBox(height: 12),
          Text(
            entry.isVideo ? 'VIDEO RECORDING ($durationText)' : 'Image preview unavailable',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${entry.width}×${entry.height} • ${entry.recipe.styleName}',
            style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ExifSpecTile extends StatelessWidget {
  const _ExifSpecTile({
    required this.label,
    required this.value,
    this.highlight,
  });

  final String label;
  final String value;
  final Color? highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF171A21),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlight?.withValues(alpha: 0.45) ?? const Color(0x22FFFFFF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: Color(0xFF9CA3AF),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: highlight ?? const Color(0xFFF3F4F6),
            ),
          ),
        ],
      ),
    );
  }
}
