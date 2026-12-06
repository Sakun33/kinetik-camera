import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/models/film_style.dart';
import '../../core/models/photo_entry.dart';
import '../photo_lab/photo_lab_screen.dart';
import 'photo_viewer_screen.dart';

enum _FilmFilterKind { all, photos, videos, raw, favorites, style }

class GalleryScreen extends StatefulWidget {
  const GalleryScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  _FilmFilterKind _filterKind = _FilmFilterKind.all;
  String? _filterStyleId;
  bool _isMultiSelect = false;
  final Set<String> _selectedIds = <String>{};
  bool _isImporting = false;
  bool _isBatchWorking = false;

  FilmStyle? _findStyle(String styleId) {
    for (final s in widget.controller.styles) {
      if (s.id == styleId) return s;
    }
    for (final s in FilmStyle.defaults) {
      if (s.id == styleId) return s;
    }
    return null;
  }

  List<(String id, String name, Color pip)> _stylesInRoll(
    List<PhotoEntry> roll,
    Color fallbackAccent,
  ) {
    final present = <String, String>{};
    for (final entry in roll) {
      present.putIfAbsent(entry.recipe.styleId, () => entry.recipe.styleName);
    }
    if (present.isEmpty) return const [];

    final ordered = <(String, String, Color)>[];
    final seen = <String>{};
    for (final s in widget.controller.styles) {
      if (present.containsKey(s.id)) {
        seen.add(s.id);
        ordered.add((s.id, s.name, s.pipColor));
      }
    }
    for (final kv in present.entries) {
      if (!seen.contains(kv.key)) {
        final fallbackStyle = _findStyle(kv.key);
        ordered.add((kv.key, kv.value, fallbackStyle?.pipColor ?? fallbackAccent));
      }
    }
    return ordered;
  }

  List<PhotoEntry> _applyFilter(List<PhotoEntry> roll) {
    return switch (_filterKind) {
      _FilmFilterKind.all => roll,
      _FilmFilterKind.photos => roll.where((e) => !e.isVideo).toList(),
      _FilmFilterKind.videos => roll.where((e) => e.isVideo).toList(),
      _FilmFilterKind.raw => roll.where((e) => e.hasRaw).toList(),
      _FilmFilterKind.favorites => roll.where((e) => e.isFavorite).toList(),
      _FilmFilterKind.style => roll
          .where((e) => e.recipe.styleId == _filterStyleId)
          .toList(),
    };
  }

  String _formatDuration(int ms) {
    final totalSec = math.max(0, ms ~/ 1000);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _importPhotoToLab() async {
    if (_isImporting) return;
    setState(() => _isImporting = true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (!mounted || files.isEmpty) return;

      final picked = files.first;
      final Uint8List bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        _showToast('Selected file was empty');
        return;
      }

      final entry = await widget.controller.importPhotoToLab(bytes, picked.name);
      if (!mounted) return;
      if (entry == null) {
        _showToast('Could not decode selected image');
        return;
      }

      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PhotoLabScreen(
            controller: widget.controller,
            entry: entry,
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        _showToast('Image picker cancelled or unavailable');
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  void _toggleMultiSelectMode() {
    unawaited(widget.controller.audioHaptics.playSwitch(!_isMultiSelect));
    setState(() {
      _isMultiSelect = !_isMultiSelect;
      if (!_isMultiSelect) {
        _selectedIds.clear();
      }
    });
  }

  void _toggleSelection(String id) {
    unawaited(widget.controller.audioHaptics.playDialTick());
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  List<PhotoEntry> _selectedEntries(List<PhotoEntry> roll) {
    return roll.where((e) => _selectedIds.contains(e.id)).toList();
  }

  Future<void> _batchFavorite(List<PhotoEntry> roll) async {
    final targets = _selectedEntries(roll);
    if (targets.isEmpty || _isBatchWorking) return;
    setState(() => _isBatchWorking = true);
    try {
      final shouldFavorite = targets.any((e) => !e.isFavorite);
      for (final entry in targets) {
        if (entry.isFavorite != shouldFavorite) {
          await widget.controller.toggleFavorite(entry);
        }
      }
      if (mounted) {
        _showToast(
          shouldFavorite
              ? 'Starred ${targets.length} item(s)'
              : 'Removed star from ${targets.length} item(s)',
        );
      }
    } finally {
      if (mounted) setState(() => _isBatchWorking = false);
    }
  }

  Future<void> _batchShare(List<PhotoEntry> roll) async {
    final targets = _selectedEntries(roll);
    if (targets.isEmpty || _isBatchWorking) return;
    setState(() => _isBatchWorking = true);
    try {
      final xFiles = <XFile>[];
      final names = <String>[];
      for (final entry in targets) {
        final path = entry.isVideo ? entry.originalPath : entry.renderedPath;
        var bytes = await FileStore.instance.readBytes(path);
        bytes ??= await FileStore.instance.readBytes(entry.renderedPath);
        if (bytes == null || bytes.isEmpty) continue;

        final isMp4 = entry.isVideo && entry.originalPath.toLowerCase().endsWith('.mp4');
        final isMov = entry.isVideo && entry.originalPath.toLowerCase().endsWith('.mov');
        final ext = isMp4 ? 'mp4' : (isMov ? 'mov' : 'jpg');
        final mime = isMp4
            ? 'video/mp4'
            : (isMov ? 'video/quicktime' : 'image/jpeg');
        final name = 'kinetik_${entry.id}.$ext';
        xFiles.add(XFile.fromData(bytes, name: name, mimeType: mime));
        names.add(name);
      }

      if (xFiles.isEmpty) {
        if (mounted) _showToast('No shareable bytes found for selection');
        return;
      }

      await SharePlus.instance.share(
        ShareParams(
          files: xFiles,
          fileNameOverrides: names,
          subject: 'Kinetik Film Roll (${xFiles.length} items)',
        ),
      );
    } catch (_) {
      if (mounted) {
        _showToast('Share sheet unavailable in this runtime');
      }
    } finally {
      if (mounted) setState(() => _isBatchWorking = false);
    }
  }

  Future<void> _batchDelete(List<PhotoEntry> roll) async {
    final targets = _selectedEntries(roll);
    if (targets.isEmpty || _isBatchWorking) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16181D),
        title: Text(
          'Delete ${targets.length} item(s)?',
          style: const TextStyle(color: Color(0xFFF3F4F6)),
        ),
        content: const Text(
          'This permanently removes the selected negatives, rendered edits, and linked DNG files.',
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
    setState(() => _isBatchWorking = true);
    try {
      for (final entry in targets) {
        await widget.controller.deletePhoto(entry);
      }
      if (mounted) {
        setState(() {
          _selectedIds.clear();
          _isMultiSelect = false;
        });
        _showToast('Deleted ${targets.length} item(s)');
      }
    } finally {
      if (mounted) setState(() => _isBatchWorking = false);
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(16, 0, 16, _isMultiSelect ? 70 : 16),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final colorway = widget.controller.activeColorway;
        final accent = colorway.accentColor;
        final roll = widget.controller.filmRoll;
        final dynamicStyles = _stylesInRoll(roll, accent);

        if (_filterKind == _FilmFilterKind.style &&
            !dynamicStyles.any((s) => s.$1 == _filterStyleId)) {
          _filterKind = _FilmFilterKind.all;
          _filterStyleId = null;
        }

        final filtered = _applyFilter(roll);
        final validRollIds = roll.map((e) => e.id).toSet();
        _selectedIds.removeWhere((id) => !validRollIds.contains(id));

        return Scaffold(
          backgroundColor: const Color(0xFF0A0B0E),
          appBar: AppBar(
            backgroundColor: const Color(0xFF111317),
            foregroundColor: const Color(0xFFF4F5F7),
            elevation: 0,
            titleSpacing: 4,
            title: Row(
              children: [
                const Flexible(
                  child: Text(
                    'FILM ROLL',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1B1E26),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0x28FFFFFF)),
                  ),
                  child: Text(
                    _filterKind == _FilmFilterKind.all
                        ? '${roll.length}'
                        : '${filtered.length}/${roll.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton.icon(
                onPressed: _isImporting ? null : _importPhotoToLab,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: _isImporting
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text(
                  'Import',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: _isMultiSelect ? 'Done Selecting' : 'Select Multiple',
                onPressed: roll.isEmpty ? null : _toggleMultiSelectMode,
                icon: Icon(
                  _isMultiSelect
                      ? Icons.check_circle_rounded
                      : Icons.checklist_rounded,
                  color: _isMultiSelect ? accent : const Color(0xFFE5E7EB),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                // Filter chip strip
                _buildFilterStrip(
                  accent: accent,
                  roll: roll,
                  dynamicStyles: dynamicStyles,
                ),
                // Main Grid or Empty State
                Expanded(
                  child: roll.isEmpty
                      ? _buildEmptyRollState(accent)
                      : (filtered.isEmpty
                          ? _buildEmptyFilteredState(accent)
                          : _buildContactSheetGrid(
                              filtered: filtered,
                              accent: accent,
                            )),
                ),
                // Multi-select batch action dock
                if (_isMultiSelect)
                  _buildBatchActionBar(
                    roll: roll,
                    filtered: filtered,
                    accent: accent,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFilterStrip({
    required Color accent,
    required List<PhotoEntry> roll,
    required List<(String id, String name, Color pip)> dynamicStyles,
  }) {
    final photoCount = roll.where((e) => !e.isVideo).length;
    final videoCount = roll.where((e) => e.isVideo).length;
    final rawCount = roll.where((e) => e.hasRaw).length;
    final favCount = roll.where((e) => e.isFavorite).length;

    return Container(
      height: 50,
      decoration: const BoxDecoration(
        color: Color(0xFF0E1014),
        border: Border(bottom: BorderSide(color: Color(0x16FFFFFF))),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        children: [
          _buildFilterChip(
            label: 'All (${roll.length})',
            selected: _filterKind == _FilmFilterKind.all,
            accent: accent,
            onTap: () => setState(() {
              _filterKind = _FilmFilterKind.all;
              _filterStyleId = null;
            }),
          ),
          const SizedBox(width: 6),
          _buildFilterChip(
            label: 'Photos ($photoCount)',
            selected: _filterKind == _FilmFilterKind.photos,
            accent: accent,
            onTap: () => setState(() {
              _filterKind = _FilmFilterKind.photos;
              _filterStyleId = null;
            }),
          ),
          const SizedBox(width: 6),
          _buildFilterChip(
            label: 'Videos ($videoCount)',
            selected: _filterKind == _FilmFilterKind.videos,
            accent: accent,
            onTap: () => setState(() {
              _filterKind = _FilmFilterKind.videos;
              _filterStyleId = null;
            }),
          ),
          const SizedBox(width: 6),
          _buildFilterChip(
            label: 'RAW ($rawCount)',
            selected: _filterKind == _FilmFilterKind.raw,
            accent: accent,
            onTap: () => setState(() {
              _filterKind = _FilmFilterKind.raw;
              _filterStyleId = null;
            }),
          ),
          const SizedBox(width: 6),
          _buildFilterChip(
            label: 'Favorites ($favCount)',
            selected: _filterKind == _FilmFilterKind.favorites,
            accent: accent,
            leadingDotColor: const Color(0xFFFFD60A),
            onTap: () => setState(() {
              _filterKind = _FilmFilterKind.favorites;
              _filterStyleId = null;
            }),
          ),
          for (final st in dynamicStyles) ...[
            const SizedBox(width: 6),
            _buildFilterChip(
              label: st.$2,
              selected:
                  _filterKind == _FilmFilterKind.style && _filterStyleId == st.$1,
              accent: accent,
              leadingDotColor: st.$3,
              onTap: () => setState(() {
                _filterKind = _FilmFilterKind.style;
                _filterStyleId = st.$1;
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
    Color? leadingDotColor,
  }) {
    final activeFg =
        accent.computeLuminance() > 0.55 ? Colors.black : Colors.white;
    return GestureDetector(
      onTap: () {
        unawaited(widget.controller.audioHaptics.playDialTick());
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : const Color(0xFF171A21),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? accent : const Color(0x28FFFFFF),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leadingDotColor != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: leadingDotColor,
                  border: Border.all(color: const Color(0x55000000), width: 0.6),
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? activeFg : const Color(0xFFE5E7EB),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactSheetGrid({
    required List<PhotoEntry> filtered,
    required Color accent,
  }) {
    return GridView.builder(
      padding: const EdgeInsets.all(6),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 5,
        mainAxisSpacing: 5,
        childAspectRatio: 0.78,
      ),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final entry = filtered[index];
        final isSelected = _selectedIds.contains(entry.id);
        final style = _findStyle(entry.recipe.styleId);
        final pipColor = style?.pipColor ?? accent;
        final provider =
            FileStore.instance.imageProviderForPath(entry.renderedPath);

        return GestureDetector(
          onTap: () {
            if (_isMultiSelect) {
              _toggleSelection(entry.id);
              return;
            }
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PhotoViewerScreen(
                  controller: widget.controller,
                  initialIndex: index,
                  entries: filtered,
                ),
              ),
            );
          },
          onLongPress: () {
            if (!_isMultiSelect) {
              unawaited(widget.controller.audioHaptics.playSwitch(true));
              setState(() {
                _isMultiSelect = true;
                _selectedIds.add(entry.id);
              });
            } else {
              _toggleSelection(entry.id);
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              color: const Color(0xFF14171D),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected
                    ? accent
                    : (entry.isVideo
                        ? const Color(0x38FFFFFF)
                        : const Color(0x20FFFFFF)),
                width: isSelected ? 2.2 : 1.0,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6.5),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Thumbnail or clean video placeholder frame
                  if (provider != null)
                    Image(
                      image: provider,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (_, _, _) => entry.isVideo
                          ? _VideoContactPlaceholder(
                              durationText: _formatDuration(entry.durationMs),
                              accent: accent,
                            )
                          : const _MissingFramePlaceholder(),
                    )
                  else if (entry.isVideo)
                    _VideoContactPlaceholder(
                      durationText: _formatDuration(entry.durationMs),
                      accent: accent,
                    )
                  else
                    const _MissingFramePlaceholder(),

                  // Video overlay cue when poster thumbnail is present
                  if (entry.isVideo && provider != null)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xAA0C0E12),
                            border: Border.all(color: const Color(0x66FFFFFF)),
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    ),

                  // Bottom gradient scrim for legible style tag
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 34,
                    child: IgnorePointer(
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0xD6000000)],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Top-left RAW / VID badges
                  Positioned(
                    top: 5,
                    left: 5,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (entry.hasRaw)
                          const _GridBadge(
                            text: 'RAW',
                            bgColor: Color(0xCC0EA5E9),
                            fgColor: Colors.white,
                          ),
                        if (entry.isVideo) ...[
                          if (entry.hasRaw) const SizedBox(width: 3),
                          _GridBadge(
                            text: 'VID ${_formatDuration(entry.durationMs)}',
                            bgColor: const Color(0xDDFF3B30),
                            fgColor: Colors.white,
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Top-right ★ Favorite badge or Multi-select indicator
                  Positioned(
                    top: 5,
                    right: 5,
                    child: _isMultiSelect
                        ? Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected ? accent : const Color(0x99000000),
                              border: Border.all(
                                color: isSelected ? Colors.white : const Color(0xAAFFFFFF),
                                width: 1.4,
                              ),
                            ),
                            child: isSelected
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 13,
                                    color: accent.computeLuminance() > 0.55
                                        ? Colors.black
                                        : Colors.white,
                                  )
                                : null,
                          )
                        : (entry.isFavorite
                            ? Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xB3000000),
                                ),
                                child: const Icon(
                                  Icons.star_rounded,
                                  size: 13,
                                  color: Color(0xFFFFD60A),
                                ),
                              )
                            : const SizedBox.shrink()),
                  ),

                  // Bottom style pip dot + name tag
                  Positioned(
                    left: 5,
                    right: 5,
                    bottom: 5,
                    child: Row(
                      children: [
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: pipColor,
                            border: Border.all(
                              color: const Color(0x88FFFFFF),
                              width: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            entry.recipe.styleName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              shadows: [
                                Shadow(color: Colors.black, blurRadius: 3),
                              ],
                            ),
                          ),
                        ),
                        if (_isMultiSelect && entry.isFavorite)
                          const Padding(
                            padding: EdgeInsets.only(left: 2),
                            child: Icon(
                              Icons.star_rounded,
                              size: 11,
                              color: Color(0xFFFFD60A),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildBatchActionBar({
    required List<PhotoEntry> roll,
    required List<PhotoEntry> filtered,
    required Color accent,
  }) {
    final count = _selectedIds.length;
    final allFilteredSelected =
        filtered.isNotEmpty && filtered.every((e) => _selectedIds.contains(e.id));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF111317),
        border: Border(top: BorderSide(color: Color(0x24FFFFFF))),
      ),
      child: Row(
        children: [
          TextButton(
            onPressed: filtered.isEmpty
                ? null
                : () {
                    setState(() {
                      if (allFilteredSelected) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds.addAll(filtered.map((e) => e.id));
                      }
                    });
                  },
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              allFilteredSelected ? 'Clear' : 'All ($count)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Batch Favorite',
            onPressed: (count == 0 || _isBatchWorking)
                ? null
                : () => _batchFavorite(roll),
            icon: const Icon(Icons.star_rounded, color: Color(0xFFFFD60A)),
          ),
          IconButton(
            tooltip: 'Batch Share',
            onPressed:
                (count == 0 || _isBatchWorking) ? null : () => _batchShare(roll),
            icon: const Icon(Icons.ios_share_rounded, color: Color(0xFFF3F4F6)),
          ),
          IconButton(
            tooltip: 'Batch Delete',
            onPressed:
                (count == 0 || _isBatchWorking) ? null : () => _batchDelete(roll),
            icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF453A)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyRollState(Color accent) {
    final fg = accent.computeLuminance() > 0.55 ? Colors.black : Colors.white;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xFF12151B),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x24FFFFFF)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.16),
                    border: Border.all(color: accent.withValues(alpha: 0.5)),
                  ),
                  child: Icon(Icons.camera_roll_outlined, size: 28, color: accent),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Film Roll is Empty',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Capture a shot with the Kinetik shutter or import any photo directly into the non-destructive Photo Lab.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 12.5),
                ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Color(0x33FFFFFF)),
                      ),
                      icon: const Icon(Icons.photo_camera_outlined, size: 17),
                      label: const Text('Capture Photo'),
                    ),
                    FilledButton.icon(
                      onPressed: _isImporting ? null : _importPhotoToLab,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: fg,
                      ),
                      icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
                      label: const Text(
                        'Import Photo to Lab',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyFilteredState(Color accent) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.filter_none_rounded,
              size: 40,
              color: Color(0xFF6B7280),
            ),
            const SizedBox(height: 10),
            const Text(
              'No frames match this filter',
              style: TextStyle(
                color: Color(0xFFE5E7EB),
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => setState(() {
                _filterKind = _FilmFilterKind.all;
                _filterStyleId = null;
              }),
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                side: BorderSide(color: accent.withValues(alpha: 0.6)),
              ),
              child: const Text('Show All Frames'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GridBadge extends StatelessWidget {
  const _GridBadge({
    required this.text,
    required this.bgColor,
    required this.fgColor,
  });

  final String text;
  final Color bgColor;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          color: fgColor,
        ),
      ),
    );
  }
}

class _VideoContactPlaceholder extends StatelessWidget {
  const _VideoContactPlaceholder({
    required this.durationText,
    required this.accent,
  });

  final String durationText;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1A1E28), Color(0xFF0D0F14)],
        ),
      ),
      child: Column(
        children: [
          // Top sprocket strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                5,
                (_) => Container(
                  width: 7,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xCC111317),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.8),
                          width: 1.2,
                        ),
                      ),
                      child: Icon(Icons.play_arrow_rounded, color: accent, size: 22),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      durationText,
                      style: const TextStyle(
                        color: Color(0xFFD1D5DB),
                        fontSize: 10,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Bottom sprocket strip
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 22),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                5,
                (_) => Container(
                  width: 7,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x28FFFFFF),
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MissingFramePlaceholder extends StatelessWidget {
  const _MissingFramePlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF151820),
      child: const Center(
        child: Icon(
          Icons.image_outlined,
          size: 26,
          color: Color(0xFF4B5563),
        ),
      ),
    );
  }
}
