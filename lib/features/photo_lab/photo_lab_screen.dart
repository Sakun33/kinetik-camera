import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/engine/photo_processor.dart';
import '../../core/lut/cube_lut.dart';
import '../../core/lut/lut_texture_cache.dart';
import '../../core/models/colorway.dart';
import '../../core/models/film_style.dart';
import '../../core/models/photo_entry.dart';
import '../../core/models/shooting_state.dart';
import '../../widgets/histogram_widget.dart';
import '../../widgets/shader_preview.dart';

class PhotoLabScreen extends StatefulWidget {
  const PhotoLabScreen({
    super.key,
    required this.controller,
    required this.entry,
  });

  final KinetikCameraController controller;
  final PhotoEntry entry;

  @override
  State<PhotoLabScreen> createState() => _PhotoLabScreenState();
}

class _PhotoLabScreenState extends State<PhotoLabScreen> {
  static const PhotoEditRecipe _zeroRecipe = PhotoEditRecipe(
    styleId: 'zero',
    styleName: 'Zero',
    lutIntensity: 0.0,
    exposure: 0.0,
    contrast: 1.0,
    highlights: 0.0,
    shadows: 0.0,
    temperature: 0.0,
    tint: 0.0,
    saturation: 1.0,
    vibrance: 0.0,
    grainAmount: 0.0,
    grainSize: 1.15,
    halation: 0.0,
    vignette: 0.0,
    straightenDegrees: 0.0,
    quarterTurns: 0,
    flipHorizontal: false,
    cropAspectLabel: 'Original',
  );

  static const List<String> _aspectChoices = [
    'Original',
    '4:3',
    '3:2',
    '16:9',
    '1:1',
    '65:24',
  ];

  late PhotoEntry _currentEntry;
  late PhotoEditRecipe _recipe;

  ui.Image? _previewImage;
  ui.Image? _miniThumbImage;
  Uint8List? _histSampleRgba;
  int _histSampleW = 0;
  int _histSampleH = 0;
  CubeLut? _activeLut;
  String _loadedLutKey = '';
  LiveHistogram _liveHistogram = LiveHistogram.empty;

  bool _isLoadingImage = true;
  String? _loadError;
  bool _isSaving = false;
  bool _isSharing = false;
  bool _isComparingOriginal = false;
  bool _splitWipeEnabled = false;
  double _splitX = 0.5;
  int _activeTab = 0; // 0: Styles, 1: Light & Color, 2: Film FX, 3: Crop & Geometry

  @override
  void initState() {
    super.initState();
    _currentEntry = widget.entry;
    _recipe = widget.entry.recipe;
    _loadPreviewImage();
    _loadActiveLut();
  }

  @override
  void dispose() {
    _previewImage?.dispose();
    _miniThumbImage?.dispose();
    super.dispose();
  }

  FilmStyle _resolveStyle(String styleId) {
    for (final s in widget.controller.styles) {
      if (s.id == styleId) return s;
    }
    for (final s in FilmStyle.defaults) {
      if (s.id == styleId) return s;
    }
    return FilmStyle.defaults.first;
  }

  Future<void> _loadPreviewImage() async {
    try {
      ui.Image? decoded;
      final candidatePaths = <String>[
        _currentEntry.originalPath,
        if (_currentEntry.renderedPath != _currentEntry.originalPath)
          _currentEntry.renderedPath,
      ];

      for (final path in candidatePaths) {
        final bytes = await FileStore.instance.readBytes(path);
        if (bytes == null || bytes.isEmpty) continue;
        decoded = await _decodeDownscaled(bytes, maxDim: 1600);
        if (decoded != null) break;
      }

      if (!mounted) {
        decoded?.dispose();
        return;
      }

      if (decoded == null) {
        setState(() {
          _isLoadingImage = false;
          _loadError = 'Unable to decode photo source from Film Roll.';
        });
        return;
      }

      setState(() {
        _previewImage = decoded;
        _isLoadingImage = false;
        _loadError = null;
      });

      final mini = await _renderResizedImage(decoded, maxDim: 160);
      if (!mounted) {
        mini?.dispose();
        return;
      }
      if (mini != null) {
        setState(() {
          _miniThumbImage = mini;
        });
      }

      final sample = await _extractSampleRgba(mini ?? decoded);
      if (!mounted) return;
      if (sample != null) {
        _histSampleRgba = sample.$1;
        _histSampleW = sample.$2;
        _histSampleH = sample.$3;
        _recomputeHistogram();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingImage = false;
        _loadError = 'Failed to open darkroom preview: $e';
      });
    }
  }

  Future<ui.Image?> _decodeDownscaled(Uint8List bytes, {required int maxDim}) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      int? targetW;
      int? targetH;
      final longest = math.max(w, h);
      if (longest > maxDim && w > 0 && h > 0) {
        if (w >= h) {
          targetW = maxDim;
          targetH = math.max(1, (h * maxDim / w).round());
        } else {
          targetH = maxDim;
          targetW = math.max(1, (w * maxDim / h).round());
        }
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: targetW,
        targetHeight: targetH,
      );
      final frame = await codec.getNextFrame();
      return frame.image;
    } catch (_) {
      try {
        final fallbackCodec = await ui.instantiateImageCodec(bytes);
        final frame = await fallbackCodec.getNextFrame();
        fallbackCodec.dispose();
        return frame.image;
      } catch (_) {
        return null;
      }
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  Future<ui.Image?> _renderResizedImage(ui.Image src, {required int maxDim}) async {
    try {
      final sw = src.width.toDouble();
      final sh = src.height.toDouble();
      if (sw <= 0 || sh <= 0) return null;
      final scale = math.min(1.0, maxDim / math.max(sw, sh));
      final tw = math.max(1, (sw * scale).round());
      final th = math.max(1, (sh * scale).round());
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, sw, sh),
        Rect.fromLTWH(0, 0, tw.toDouble(), th.toDouble()),
        Paint()..filterQuality = FilterQuality.low,
      );
      final picture = recorder.endRecording();
      final out = await picture.toImage(tw, th);
      picture.dispose();
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<(Uint8List, int, int)?> _extractSampleRgba(ui.Image src) async {
    try {
      const targetMax = 56;
      final sw = math.max(1, src.width);
      final sh = math.max(1, src.height);
      final scale = math.min(1.0, targetMax / math.max(sw, sh));
      final w = math.max(1, (sw * scale).round());
      final h = math.max(1, (sh * scale).round());

      ui.Image sampleImg;
      var ownsSampleImg = false;
      if (w == sw && h == sh) {
        sampleImg = src;
      } else {
        final resized = await _renderResizedImage(src, maxDim: targetMax);
        if (resized == null) return null;
        sampleImg = resized;
        ownsSampleImg = true;
      }

      final bd = await sampleImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      final imgW = sampleImg.width;
      final imgH = sampleImg.height;
      if (ownsSampleImg) {
        sampleImg.dispose();
      }
      if (bd == null) return null;
      return (bd.buffer.asUint8List(), imgW, imgH);
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadActiveLut() async {
    final style = _resolveStyle(_recipe.styleId);
    final key = '${style.id}|${style.builtInLutKey}|${style.customLutFilePath ?? ""}';
    if (_loadedLutKey == key && _activeLut != null) return;
    _loadedLutKey = key;
    try {
      final lut = await LutTextureCache.instance.getLut(style);
      if (!mounted || _loadedLutKey != key) return;
      _activeLut = lut;
      _recomputeHistogram();
    } catch (_) {}
  }

  void _updateRecipe(PhotoEditRecipe next, {bool reloadLut = false}) {
    setState(() {
      _recipe = next;
    });
    if (reloadLut) {
      unawaited(_loadActiveLut());
    }
    _recomputeHistogram();
  }

  void _recomputeHistogram() {
    final rgba = _histSampleRgba;
    if (rgba == null || _histSampleW <= 0 || _histSampleH <= 0) return;

    final recipe = _isComparingOriginal ? _zeroRecipe : _recipe;
    final lut = _isComparingOriginal ? null : _activeLut;
    final lumaBins = List<int>.filled(32, 0);
    final rBins = List<int>.filled(32, 0);
    final gBins = List<int>.filled(32, 0);
    final bBins = List<int>.filled(32, 0);

    final expMult = math.pow(2.0, recipe.exposure).toDouble();
    final rolledDiv = 1.0 - math.exp(-1.35);

    var samples = 0;
    var hi = 0;
    var lo = 0;

    for (var i = 0; i + 3 < rgba.length; i += 4) {
      var r = (rgba[i] / 255.0) * expMult;
      var g = (rgba[i + 1] / 255.0) * expMult;
      var b = (rgba[i + 2] / 255.0) * expMult;

      final lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      if (recipe.highlights < 0.0) {
        final hm = _smoothstep(0.45, 1.15, lum);
        final mult = 1.0 + (recipe.highlights * 0.48) * hm;
        r *= mult;
        g *= mult;
        b *= mult;
      } else if (recipe.highlights > 0.0) {
        final hm = _smoothstep(0.50, 1.0, lum);
        final boost = recipe.highlights * 0.35 * hm;
        r += r * boost;
        g += g * boost;
        b += b * boost;
      }
      if (recipe.shadows != 0.0) {
        final sm = 1.0 - _smoothstep(0.0, 0.50, lum);
        final lift = recipe.shadows * 0.18 * sm;
        r += lift;
        g += lift;
        b += lift;
      }

      r = _rollChannel(r, rolledDiv);
      g = _rollChannel(g, rolledDiv);
      b = _rollChannel(b, rolledDiv);

      r = (r * (1.0 + recipe.temperature * 0.16 + recipe.tint * 0.08)).clamp(0.0, 1.0);
      g = (g * (1.0 - recipe.tint * 0.10)).clamp(0.0, 1.0);
      b = (b * (1.0 - recipe.temperature * 0.16 + recipe.tint * 0.08)).clamp(0.0, 1.0);

      r = ((r - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);
      g = ((g - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);
      b = ((b - 0.5) * recipe.contrast + 0.5).clamp(0.0, 1.0);

      final lumSat = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      r = (lumSat + (r - lumSat) * recipe.saturation).clamp(0.0, 1.0);
      g = (lumSat + (g - lumSat) * recipe.saturation).clamp(0.0, 1.0);
      b = (lumSat + (b - lumSat) * recipe.saturation).clamp(0.0, 1.0);

      if (recipe.vibrance.abs() > 0.001) {
        final mx = math.max(r, math.max(g, b));
        final mn = math.min(r, math.min(g, b));
        final vibAmt = 1.0 + recipe.vibrance * (1.0 - (mx - mn));
        final lumV = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        r = (lumV + (r - lumV) * vibAmt).clamp(0.0, 1.0);
        g = (lumV + (g - lumV) * vibAmt).clamp(0.0, 1.0);
        b = (lumV + (b - lumV) * vibAmt).clamp(0.0, 1.0);
      }

      if (lut != null && recipe.lutIntensity > 0.001) {
        final (lr, lg, lb) = lut.sample(r, g, b);
        final li = recipe.lutIntensity.clamp(0.0, 1.0);
        r = r + (lr - r) * li;
        g = g + (lg - g) * li;
        b = b + (lb - b) * li;
      }

      final rByte = (r.clamp(0.0, 1.0) * 255.0).round();
      final gByte = (g.clamp(0.0, 1.0) * 255.0).round();
      final bByte = (b.clamp(0.0, 1.0) * 255.0).round();
      final lumByte = ((rByte * 54 + gByte * 183 + bByte * 19) >> 8).clamp(0, 255);

      lumaBins[(lumByte * 31) ~/ 255]++;
      rBins[(rByte * 31) ~/ 255]++;
      gBins[(gByte * 31) ~/ 255]++;
      bBins[(bByte * 31) ~/ 255]++;
      if (lumByte >= 247) hi++;
      if (lumByte <= 8) lo++;
      samples++;
    }

    if (samples == 0 || !mounted) return;
    List<double> norm(List<int> bins) {
      final mx = bins.reduce(math.max).clamp(1, 1 << 30);
      return bins.map((v) => v / mx).toList();
    }

    setState(() {
      _liveHistogram = LiveHistogram(
        luma: norm(lumaBins),
        red: norm(rBins),
        green: norm(gBins),
        blue: norm(bBins),
        highlightClipPct: hi / samples,
        shadowClipPct: lo / samples,
      );
    });
  }

  static double _smoothstep(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _rollChannel(double c, double rolledDiv) {
    final clamped = c.clamp(0.0, 4.0);
    final rolled = (1.0 - math.exp(-clamped * 1.35)) / rolledDiv;
    final t = _smoothstep(0.65, 1.4, clamped);
    final base = clamped.clamp(0.0, 1.0);
    return (base + (rolled - base) * t).clamp(0.0, 1.0);
  }

  void _selectStyle(FilmStyle style) {
    unawaited(widget.controller.audioHaptics.playDialTick());
    _updateRecipe(
      _recipe.copyWith(
        styleId: style.id,
        styleName: style.name,
        lutIntensity: style.defaultIntensity,
        contrast: style.contrast,
        temperature: style.temperature,
        tint: style.tint,
        saturation: style.saturation,
        grainAmount: style.grainAmount,
        grainSize: style.grainSize,
        halation: style.halation,
        vignette: style.vignette,
      ),
      reloadLut: true,
    );
  }

  void _copyRecipe() {
    unawaited(widget.controller.audioHaptics.playSwitch(true));
    widget.controller.setCopiedLabRecipe(_recipe);
    _showToast('Film recipe copied (${_recipe.styleName})');
  }

  void _pasteRecipe() {
    final copied = widget.controller.copiedLabRecipe;
    if (copied == null) return;
    unawaited(widget.controller.audioHaptics.playSwitch(true));
    _updateRecipe(copied, reloadLut: true);
    _showToast('Pasted recipe (${copied.styleName})');
  }

  void _revertToOriginal() {
    unawaited(widget.controller.audioHaptics.playSwitch(false));
    _updateRecipe(_zeroRecipe, reloadLut: true);
    _showToast('Reverted to original negative');
  }

  Future<void> _save({required bool exportToGallery}) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
    });
    try {
      final updated = await widget.controller.saveLabEdits(
        _currentEntry,
        _recipe,
        exportToGallery: exportToGallery,
      );
      if (!mounted) return;
      if (updated != null) {
        setState(() {
          _currentEntry = updated;
        });
        unawaited(widget.controller.audioHaptics.playShutter());
        final exportedOk =
            exportToGallery && widget.controller.lastGalleryExportSucceeded;
        _showToast(
          exportToGallery
              ? (exportedOk
                  ? 'Exported full-res JPEG to Kinetik album'
                  : 'Saved to Film Roll, but Photos library export failed — check Photos permission')
              : 'Saved non-destructive edit to Film Roll',
        );
      } else {
        _showToast('Could not locate source image bytes for full-res export');
      }
    } catch (e) {
      if (mounted) {
        _showToast('Save failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _shareCurrent() async {
    if (_isSharing) return;
    setState(() {
      _isSharing = true;
    });
    try {
      var bytes = await FileStore.instance.readBytes(_currentEntry.originalPath);
      bytes ??= await FileStore.instance.readBytes(_currentEntry.renderedPath);
      if (bytes == null) {
        if (mounted) _showToast('No image data available to share');
        return;
      }

      final style = _resolveStyle(_recipe.styleId);
      final lut = await LutTextureCache.instance.getLut(style);
      Uint8List shareBytes;
      try {
        final processed = await PhotoProcessor.processAsync(
          PhotoProcessRequest(
            sourceBytes: bytes,
            recipe: _recipe,
            lutSize: lut.size,
            lutData: lut.data,
            embedExifRecipe: widget.controller.settings.embedExifRecipe,
          ),
        );
        shareBytes = processed.jpegBytes;
      } catch (_) {
        final fallbackBytes = await FileStore.instance.readBytes(_currentEntry.renderedPath);
        shareBytes = fallbackBytes ?? bytes;
      }

      final fileName = 'kinetik_${_currentEntry.id}.jpg';
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              shareBytes,
              name: fileName,
              mimeType: 'image/jpeg',
            ),
          ],
          fileNameOverrides: [fileName],
          subject: 'Kinetik Photo Lab — ${_recipe.styleName}',
        ),
      );
    } catch (_) {
      if (mounted) {
        _showToast('Share sheet is unavailable in this runtime');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSharing = false;
        });
      }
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
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 72),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  double? _cropAspectRatio(int w, int h) {
    final isLandscape = w >= h;
    double orient(double r) => isLandscape ? r : 1.0 / r;
    return switch (_recipe.cropAspectLabel) {
      '4:3' => orient(4.0 / 3.0),
      '3:2' => orient(3.0 / 2.0),
      '16:9' => orient(16.0 / 9.0),
      '1:1' => 1.0,
      '65:24' => orient(65.0 / 24.0),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final colorway = widget.controller.activeColorway;
        final accent = colorway.accentColor;
        final hasCopied = widget.controller.copiedLabRecipe != null;

        return Scaffold(
          backgroundColor: const Color(0xFF0A0B0E),
          appBar: AppBar(
            backgroundColor: const Color(0xFF111317),
            foregroundColor: const Color(0xFFF4F5F7),
            elevation: 0,
            titleSpacing: 0,
            title: Row(
              children: [
                const Flexible(
                  child: Text(
                    'PHOTO LAB',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B1E24),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x26FFFFFF)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _resolveStyle(_recipe.styleId).pipColor,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            _recipe.styleName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Copy Recipe',
                onPressed: _copyRecipe,
                icon: const Icon(Icons.copy_rounded, size: 20),
              ),
              IconButton(
                tooltip: hasCopied ? 'Paste Recipe' : 'Paste Recipe (empty)',
                onPressed: hasCopied ? _pasteRecipe : null,
                icon: Icon(
                  Icons.paste_rounded,
                  size: 20,
                  color: hasCopied ? accent : const Color(0x44FFFFFF),
                ),
              ),
              IconButton(
                tooltip: 'Revert to Original',
                onPressed: _revertToOriginal,
                icon: const Icon(Icons.restore_rounded, size: 21),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWideLandscape =
                    constraints.maxWidth >= 760 && constraints.maxWidth > constraints.maxHeight;

                if (isWideLandscape) {
                  return Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Column(
                          children: [
                            Expanded(child: _buildPreviewViewport(accent, colorway)),
                            _buildCompareAndWipeBar(accent),
                          ],
                        ),
                      ),
                      Container(width: 1, color: const Color(0x18FFFFFF)),
                      Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            _buildToolTabs(accent),
                            Expanded(child: _buildActiveToolContent(accent)),
                            _buildBottomActionBar(accent),
                          ],
                        ),
                      ),
                    ],
                  );
                }

                final deckMaxHeight = math.min(
                  285.0,
                  math.max(96.0, constraints.maxHeight * 0.44),
                );
                return Column(
                  children: [
                    Expanded(child: _buildPreviewViewport(accent, colorway)),
                    _buildCompareAndWipeBar(accent),
                    SizedBox(
                      height: math.min(deckMaxHeight, constraints.maxHeight * 0.50),
                      child: Column(
                        children: [
                          _buildToolTabs(accent),
                          Expanded(child: _buildActiveToolContent(accent)),
                        ],
                      ),
                    ),
                    _buildBottomActionBar(accent),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildPreviewViewport(Color accent, CameraColorway colorway) {
    if (_isLoadingImage) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.camera_roll_outlined, size: 32, color: accent),
            const SizedBox(height: 10),
            const Text(
              'Loading darkroom negative…',
              style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
            ),
          ],
        ),
      );
    }

    if (_loadError != null || _previewImage == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _loadError ?? 'Image unavailable',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 13),
          ),
        ),
      );
    }

    final img = _previewImage!;
    final turns = ((_recipe.quarterTurns % 4) + 4) % 4;
    final rawW = math.max(1, img.width);
    final rawH = math.max(1, img.height);
    final orientedW = turns.isOdd ? rawH : rawW;
    final orientedH = turns.isOdd ? rawW : rawH;
    final targetAspect = _cropAspectRatio(orientedW, orientedH) ?? (orientedW / orientedH);

    final effectiveRecipe = _isComparingOriginal ? _zeroRecipe : _recipe;
    final effectiveStyle =
        _isComparingOriginal ? _resolveStyle('zero') : _resolveStyle(_recipe.styleId);
    final effectiveSplit = (_splitWipeEnabled && !_isComparingOriginal) ? _splitX : 0.0;

    return Container(
      color: const Color(0xFF07080A),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: targetAspect,
              child: LayoutBuilder(
                builder: (context, box) {
                  return GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragUpdate: (_splitWipeEnabled && !_isComparingOriginal)
                        ? (details) {
                            final w = math.max(1.0, box.maxWidth);
                            setState(() {
                              _splitX = (_splitX + details.delta.dx / w).clamp(0.02, 0.98);
                            });
                          }
                        : null,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        PhotoLabShaderPreview(
                          image: img,
                          recipe: effectiveRecipe,
                          style: effectiveStyle,
                          splitX: effectiveSplit,
                        ),
                        if (_splitWipeEnabled && !_isComparingOriginal) ...[
                          Positioned(
                            top: 8,
                            left: 8,
                            child: _MicroPreviewPill(
                              text: 'ORIGINAL',
                              color: const Color(0xAA0C0D10),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: _MicroPreviewPill(
                              text: _recipe.styleName.toUpperCase(),
                              color: accent.withValues(alpha: 0.85),
                            ),
                          ),
                          Positioned(
                            left: (_splitX * box.maxWidth - 18).clamp(
                              0.0,
                              math.max(0.0, box.maxWidth - 36),
                            ),
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xDD14161A),
                                  border: Border.all(color: Colors.white, width: 1.5),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x88000000),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.compare_arrows_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          // Top-left live OLED histogram
          Positioned(
            top: 4,
            left: 4,
            child: IgnorePointer(
              child: HistogramWidget(
                histogram: _liveHistogram,
                width: 112,
                height: 44,
                colorway: colorway,
              ),
            ),
          ),
          // Active Hold-to-Compare badge
          if (_isComparingOriginal)
            Positioned(
              top: 6,
              right: 6,
              child: _MicroPreviewPill(
                text: 'ORIGINAL (ZERO)',
                color: accent,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompareAndWipeBar(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF0E1014),
        border: Border(
          top: BorderSide(color: Color(0x14FFFFFF)),
          bottom: BorderSide(color: Color(0x14FFFFFF)),
        ),
      ),
      child: Row(
        children: [
          Flexible(
            flex: 4,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Hold-to-Compare button
                  Listener(
                    onPointerDown: (_) {
                      setState(() => _isComparingOriginal = true);
                      _recomputeHistogram();
                    },
                    onPointerUp: (_) {
                      setState(() => _isComparingOriginal = false);
                      _recomputeHistogram();
                    },
                    onPointerCancel: (_) {
                      setState(() => _isComparingOriginal = false);
                      _recomputeHistogram();
                    },
                    child: GestureDetector(
                      onLongPressStart: (_) {
                        setState(() => _isComparingOriginal = true);
                        _recomputeHistogram();
                      },
                      onLongPressEnd: (_) {
                        setState(() => _isComparingOriginal = false);
                        _recomputeHistogram();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _isComparingOriginal ? accent : const Color(0xFF1A1D23),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _isComparingOriginal ? accent : const Color(0x28FFFFFF),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.visibility_outlined,
                              size: 15,
                              color: _isComparingOriginal ? Colors.black : const Color(0xFFE5E7EB),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              'Hold to Compare',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: _isComparingOriginal ? Colors.black : const Color(0xFFE5E7EB),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Split-Screen Wipe toggle
                  InkWell(
                    onTap: () {
                      unawaited(widget.controller.audioHaptics.playSwitch(!_splitWipeEnabled));
                      setState(() {
                        _splitWipeEnabled = !_splitWipeEnabled;
                        if (_splitWipeEnabled && (_splitX <= 0.02 || _splitX >= 0.98)) {
                          _splitX = 0.5;
                        }
                      });
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _splitWipeEnabled
                            ? accent.withValues(alpha: 0.18)
                            : const Color(0xFF1A1D23),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _splitWipeEnabled ? accent : const Color(0x28FFFFFF),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.splitscreen_rounded,
                            size: 15,
                            color: _splitWipeEnabled ? accent : const Color(0xFFE5E7EB),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Split Wipe',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _splitWipeEnabled ? accent : const Color(0xFFE5E7EB),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 1,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${_currentEntry.width}×${_currentEntry.height}',
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolTabs(Color accent) {
    const tabs = [
      (Icons.auto_awesome_rounded, 'Styles'),
      (Icons.tune_rounded, 'Light & Color'),
      (Icons.grain_rounded, 'Film FX'),
      (Icons.crop_rotate_rounded, 'Crop'),
    ];

    return Container(
      height: 44,
      color: const Color(0xFF111317),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: InkWell(
                onTap: () {
                  if (_activeTab != i) {
                    unawaited(widget.controller.audioHaptics.playDialTick());
                    setState(() => _activeTab = i);
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                  decoration: BoxDecoration(
                    color: _activeTab == i
                        ? accent.withValues(alpha: 0.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: _activeTab == i
                        ? Border.all(color: accent.withValues(alpha: 0.7))
                        : null,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            tabs[i].$1,
                            size: 14,
                            color: _activeTab == i ? accent : const Color(0xFF9CA3AF),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            tabs[i].$2,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight:
                                  _activeTab == i ? FontWeight.w700 : FontWeight.w500,
                              color: _activeTab == i ? accent : const Color(0xFF9CA3AF),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildActiveToolContent(Color accent) {
    return Container(
      color: const Color(0xFF0D0F13),
      child: switch (_activeTab) {
        0 => _buildStylesTab(accent),
        1 => _buildLightAndColorTab(accent),
        2 => _buildFilmFxTab(accent),
        _ => _buildCropAndGeometryTab(accent),
      },
    );
  }

  Widget _buildStylesTab(Color accent) {
    final dialStyles = widget.controller.dialStyles;
    final activeStyleObj = _resolveStyle(_recipe.styleId);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
          child: _PrecisionSliderRow(
            label: 'Style Intensity (${_recipe.styleName})',
            valueText: '${(_recipe.lutIntensity * 100).round()}%',
            value: _recipe.lutIntensity.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            accent: accent,
            onChanged: (v) => _updateRecipe(_recipe.copyWith(lutIntensity: v)),
            onReset: () => _updateRecipe(
              _recipe.copyWith(lutIntensity: activeStyleObj.defaultIntensity),
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: dialStyles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final style = dialStyles[index];
              final isSelected = style.id == _recipe.styleId;
              return GestureDetector(
                onTap: () => _selectStyle(style),
                child: SizedBox(
                  width: 78,
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected ? accent : const Color(0x28FFFFFF),
                              width: isSelected ? 2.0 : 1.0,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8.5),
                            child: _miniThumbImage != null &&
                                    !_miniThumbImage!.debugDisposed
                                ? ColorFiltered(
                                    colorFilter: LutTextureCache.instance
                                        .fallbackColorFilter(style, 1.0),
                                    child: RawImage(
                                      image: _miniThumbImage,
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      height: double.infinity,
                                      filterQuality: FilterQuality.low,
                                    ),
                                  )
                                : Container(
                                    color: const Color(0xFF1A1D24),
                                    child: Center(
                                      child: Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: style.pipColor,
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: style.pipColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              style.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight:
                                    isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected
                                    ? accent
                                    : const Color(0xFFD1D5DB),
                              ),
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
      ],
    );
  }

  Widget _buildLightAndColorTab(Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      children: [
        _PrecisionSliderRow(
          label: 'Exposure',
          valueText: '${_recipe.exposure >= 0 ? '+' : ''}${_recipe.exposure.toStringAsFixed(2)} EV',
          value: _recipe.exposure.clamp(-3.0, 3.0),
          min: -3.0,
          max: 3.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(exposure: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(exposure: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Contrast',
          valueText: _recipe.contrast.toStringAsFixed(2),
          value: _recipe.contrast.clamp(0.6, 1.4),
          min: 0.6,
          max: 1.4,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(contrast: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(contrast: 1.0)),
        ),
        _PrecisionSliderRow(
          label: 'Highlights',
          valueText:
              '${_recipe.highlights >= 0 ? '+' : ''}${_recipe.highlights.toStringAsFixed(2)}',
          value: _recipe.highlights.clamp(-1.0, 1.0),
          min: -1.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(highlights: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(highlights: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Shadows',
          valueText: '${_recipe.shadows >= 0 ? '+' : ''}${_recipe.shadows.toStringAsFixed(2)}',
          value: _recipe.shadows.clamp(-1.0, 1.0),
          min: -1.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(shadows: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(shadows: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Temperature',
          valueText:
              '${_recipe.temperature >= 0 ? '+' : ''}${_recipe.temperature.toStringAsFixed(2)}',
          value: _recipe.temperature.clamp(-1.0, 1.0),
          min: -1.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(temperature: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(temperature: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Tint',
          valueText: '${_recipe.tint >= 0 ? '+' : ''}${_recipe.tint.toStringAsFixed(2)}',
          value: _recipe.tint.clamp(-1.0, 1.0),
          min: -1.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(tint: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(tint: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Saturation',
          valueText: _recipe.saturation.toStringAsFixed(2),
          value: _recipe.saturation.clamp(0.0, 2.0),
          min: 0.0,
          max: 2.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(saturation: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(saturation: 1.0)),
        ),
        _PrecisionSliderRow(
          label: 'Vibrance',
          valueText: '${_recipe.vibrance >= 0 ? '+' : ''}${_recipe.vibrance.toStringAsFixed(2)}',
          value: _recipe.vibrance.clamp(-0.5, 0.8),
          min: -0.5,
          max: 0.8,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(vibrance: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(vibrance: 0.0)),
        ),
      ],
    );
  }

  Widget _buildFilmFxTab(Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      children: [
        _PrecisionSliderRow(
          label: 'Grain Amount',
          valueText: '${(_recipe.grainAmount * 100).round()}%',
          value: _recipe.grainAmount.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(grainAmount: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(grainAmount: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Grain Size',
          valueText: '${_recipe.grainSize.toStringAsFixed(2)}x',
          value: _recipe.grainSize.clamp(0.5, 2.5),
          min: 0.5,
          max: 2.5,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(grainSize: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(grainSize: 1.15)),
        ),
        _PrecisionSliderRow(
          label: 'Halation',
          valueText: '${(_recipe.halation * 100).round()}%',
          value: _recipe.halation.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(halation: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(halation: 0.0)),
        ),
        _PrecisionSliderRow(
          label: 'Vignette',
          valueText: '${(_recipe.vignette * 100).round()}%',
          value: _recipe.vignette.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(vignette: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(vignette: 0.0)),
        ),
      ],
    );
  }

  Widget _buildCropAndGeometryTab(Color accent) {
    final rotDeg = ((_recipe.quarterTurns % 4) + 4) % 4 * 90;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      children: [
        const Text(
          'ASPECT RATIO',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: Color(0xFF9CA3AF),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final aspect in _aspectChoices)
              ChoiceChip(
                label: Text(
                  aspect,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _recipe.cropAspectLabel == aspect
                        ? Colors.black
                        : const Color(0xFFE5E7EB),
                  ),
                ),
                selected: _recipe.cropAspectLabel == aspect,
                selectedColor: accent,
                backgroundColor: const Color(0xFF1A1D24),
                side: BorderSide(
                  color: _recipe.cropAspectLabel == aspect
                      ? accent
                      : const Color(0x28FFFFFF),
                ),
                onSelected: (_) {
                  unawaited(widget.controller.audioHaptics.playDialTick());
                  _updateRecipe(_recipe.copyWith(cropAspectLabel: aspect));
                },
              ),
          ],
        ),
        const SizedBox(height: 12),
        _PrecisionSliderRow(
          label: 'Straighten',
          valueText:
              '${_recipe.straightenDegrees >= 0 ? '+' : ''}${_recipe.straightenDegrees.toStringAsFixed(1)}°',
          value: _recipe.straightenDegrees.clamp(-45.0, 45.0),
          min: -45.0,
          max: 45.0,
          accent: accent,
          onChanged: (v) => _updateRecipe(_recipe.copyWith(straightenDegrees: v)),
          onReset: () => _updateRecipe(_recipe.copyWith(straightenDegrees: 0.0)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  unawaited(widget.controller.audioHaptics.playSwitch(true));
                  _updateRecipe(
                    _recipe.copyWith(quarterTurns: (_recipe.quarterTurns + 1) % 4),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFE5E7EB),
                  side: const BorderSide(color: Color(0x30FFFFFF)),
                  backgroundColor: const Color(0xFF171A20),
                ),
                icon: const Icon(Icons.rotate_90_degrees_cw_rounded, size: 17),
                label: Text(
                  'Rotate 90° ($rotDeg°)',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  final next = !_recipe.flipHorizontal;
                  unawaited(widget.controller.audioHaptics.playSwitch(next));
                  _updateRecipe(_recipe.copyWith(flipHorizontal: next));
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: _recipe.flipHorizontal ? accent : const Color(0xFFE5E7EB),
                  side: BorderSide(
                    color: _recipe.flipHorizontal ? accent : const Color(0x30FFFFFF),
                  ),
                  backgroundColor: _recipe.flipHorizontal
                      ? accent.withValues(alpha: 0.14)
                      : const Color(0xFF171A20),
                ),
                icon: const Icon(Icons.flip_rounded, size: 17),
                label: const Text(
                  'Flip Horizontal',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottomActionBar(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF111317),
        border: Border(top: BorderSide(color: Color(0x1CFFFFFF))),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _isSaving ? null : () => _save(exportToGallery: false),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFF3F4F6),
                side: const BorderSide(color: Color(0x33FFFFFF)),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded, size: 16),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('Save', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _isSaving ? null : () => _save(exportToGallery: true),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor:
                    accent.computeLuminance() > 0.55 ? Colors.black : Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
              icon: const Icon(Icons.photo_library_outlined, size: 16),
              label: const FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Export to Gallery',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Share',
            onPressed: _isSharing ? null : _shareCurrent,
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xFF1D2129),
              foregroundColor: const Color(0xFFF3F4F6),
            ),
            icon: _isSharing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _PrecisionSliderRow extends StatelessWidget {
  const _PrecisionSliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.accent,
    required this.onChanged,
    required this.onReset,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final Color accent;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: GestureDetector(
                onDoubleTap: onReset,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFE5E7EB),
                  ),
                ),
              ),
            ),
            GestureDetector(
              onTap: onReset,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF171A21),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: const Color(0x20FFFFFF)),
                ),
                child: Text(
                  valueText,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.0,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: accent,
            inactiveTrackColor: const Color(0xFF282C35),
            thumbColor: const Color(0xFFF9FAFB),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _MicroPreviewPill extends StatelessWidget {
  const _MicroPreviewPill({
    required this.text,
    required this.color,
  });

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isLight = color.computeLuminance() > 0.55;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: isLight ? Colors.black : Colors.white,
        ),
      ),
    );
  }
}
