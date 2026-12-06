import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import '../core/lut/lut_texture_cache.dart';
import '../core/models/camera_settings.dart';
import '../core/models/film_style.dart';
import '../core/models/photo_entry.dart';

class _ShaderProgramCache {
  static const liveAsset = 'shaders/live_camera_pipeline.frag';
  static const labAsset = 'shaders/photo_lab_pipeline.frag';

  static final Map<String, Future<ui.FragmentProgram?>> _loading = {};
  static final Map<String, ui.FragmentProgram?> _resolved = {};

  static ui.FragmentProgram? getCached(String asset) => _resolved[asset];

  static Future<ui.FragmentProgram?> load(String asset) {
    if (_resolved.containsKey(asset)) {
      return Future.value(_resolved[asset]);
    }
    return _loading.putIfAbsent(asset, () async {
      try {
        final program = await ui.FragmentProgram.fromAsset(asset);
        _resolved[asset] = program;
        return program;
      } catch (_) {
        _resolved[asset] = null;
        return null;
      } finally {
        _loading.remove(asset);
      }
    });
  }
}

/// Live camera viewfinder renderer supporting:
/// 1) Native platform camera [Texture] filtered via [ui.ImageFilter.shader]
///    (only when [ui.ImageFilter.isShaderFilterSupported] is `true` and
///    `shaders/live_camera_pipeline.frag` + LUT texture are loaded), falling back
///    cleanly to [ColorFiltered] with [LutTextureCache.fallbackColorFilter].
/// 2) Synthetic sensor [ui.Image] rendered via [CustomPaint] +
///    `shaders/photo_lab_pipeline.frag` (with graceful [RawImage] +
///    [ColorFiltered] fallback when shaders are unavailable e.g. in tests).
class LiveCameraShaderPreview extends StatefulWidget {
  const LiveCameraShaderPreview({
    super.key,
    this.textureId,
    this.syntheticImage,
    required this.style,
    this.styleIntensity = 1.0,
    this.exposure = 0.0,
    this.contrast,
    this.hdrMode = HdrMode.medium,
    this.highlights,
    this.shadows,
    this.kelvin = 5500,
    this.wbAuto = true,
    this.temperature,
    this.tint = 0.0,
    this.saturation,
    this.grainAmount,
    this.grainSize,
    this.halation,
    this.vignette,
    this.peakingEnabled = false,
    this.peakingColor = const Color(0xFFFFD60A),
    this.zebraEnabled = false,
    this.zebraHigh = 0.96,
    this.zebraLow = 0.03,
    this.timeSeconds = 0.0,
    this.fit = BoxFit.cover,
    this.mirrorHorizontally = false,
    this.digitalZoom = 1.0,
    this.previewWidth = 1080,
    this.previewHeight = 1440,
    this.useNativeLiveLook = false,
    this.placeholder,
  });

  final int? textureId;
  final ui.Image? syntheticImage;
  final FilmStyle style;
  final double styleIntensity;
  final double exposure;
  final double? contrast;
  final HdrMode hdrMode;
  final double? highlights;
  final double? shadows;
  final int kelvin;
  final bool wbAuto;
  final double? temperature;
  final double tint;
  final double? saturation;
  final double? grainAmount;
  final double? grainSize;
  final double? halation;
  final double? vignette;
  final bool peakingEnabled;
  final Color peakingColor;
  final bool zebraEnabled;
  final double zebraHigh;
  final double zebraLow;
  final double timeSeconds;
  final BoxFit fit;
  final bool mirrorHorizontally;
  final double digitalZoom;
  final int previewWidth;
  final int previewHeight;
  final bool useNativeLiveLook;
  final Widget? placeholder;

  @override
  State<LiveCameraShaderPreview> createState() =>
      _LiveCameraShaderPreviewState();
}

class _LiveCameraShaderPreviewState extends State<LiveCameraShaderPreview> {
  ui.FragmentProgram? _liveProgram;
  ui.FragmentShader? _liveShader;
  List<Object>? _liveShaderKey;
  final List<ui.FragmentShader> _retiredLiveShaders = [];
  bool _shaderDisposalScheduled = false;
  bool _loadingShaders = false;
  ui.FragmentShader? _labShader;
  ui.Image? _lutImage;
  String _requestedStyleKey = '';

  bool get _isNativeDirectOnly =>
      widget.textureId != null &&
      widget.textureId! >= 0 &&
      widget.useNativeLiveLook &&
      !widget.peakingEnabled &&
      !widget.zebraEnabled;

  String get _currentStyleKey =>
      '${widget.style.id}|${widget.style.builtInLutKey}|${widget.style.customLutFilePath ?? ""}';

  @override
  void initState() {
    super.initState();
    if (!_isNativeDirectOnly) {
      _initShaders();
      _loadLutTexture();
    }
  }

  @override
  void didUpdateWidget(covariant LiveCameraShaderPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isNativeDirectOnly) {
      if (_liveShader != null) {
        _scheduleShaderDisposal(_liveShader!);
        _liveShader = null;
        _liveShaderKey = null;
      }
      return;
    }

    if (_liveProgram == null || _labShader == null) {
      _initShaders();
    }

    final styleChanged = oldWidget.style.id != widget.style.id ||
        oldWidget.style.builtInLutKey != widget.style.builtInLutKey ||
        oldWidget.style.customLutFilePath != widget.style.customLutFilePath;
    if (styleChanged || _requestedStyleKey != _currentStyleKey) {
      _loadLutTexture();
    }
  }

  Future<void> _initShaders() async {
    if (_loadingShaders || _isNativeDirectOnly) return;
    _loadingShaders = true;
    try {
      final cachedLive =
          _ShaderProgramCache.getCached(_ShaderProgramCache.liveAsset);
      if (cachedLive != null && _liveProgram == null) {
        _liveProgram = cachedLive;
      }
      final cachedLab =
          _ShaderProgramCache.getCached(_ShaderProgramCache.labAsset);
      if (cachedLab != null && _labShader == null) {
        _labShader = cachedLab.fragmentShader();
      }

      final results = await Future.wait([
        _ShaderProgramCache.load(_ShaderProgramCache.liveAsset),
        _ShaderProgramCache.load(_ShaderProgramCache.labAsset),
      ]);
      if (!mounted || _isNativeDirectOnly) return;
      final nextLive = results[0];
      final nextLab = results[1];
      if ((nextLive != null && _liveProgram == null) ||
          (nextLab != null && _labShader == null)) {
        setState(() {
          _liveProgram ??= nextLive;
          if (nextLab != null && _labShader == null) {
            _labShader = nextLab.fragmentShader();
          }
        });
      }
    } finally {
      _loadingShaders = false;
    }
  }

  Future<void> _loadLutTexture() async {
    final key = _currentStyleKey;
    _requestedStyleKey = key;
    try {
      final img = await LutTextureCache.instance.getTexture(widget.style);
      if (!mounted || _requestedStyleKey != key || _isNativeDirectOnly) return;
      setState(() {
        _lutImage = img;
      });
    } catch (_) {
      // Fallback ColorFiltered mode remains active if LUT texture loading fails.
    }
  }

  void _scheduleShaderDisposal(ui.FragmentShader shader) {
    _retiredLiveShaders.add(shader);
    if (_shaderDisposalScheduled) return;
    _shaderDisposalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shaderDisposalScheduled = false;
      if (_retiredLiveShaders.isEmpty) return;
      final toDispose = List<ui.FragmentShader>.from(_retiredLiveShaders);
      _retiredLiveShaders.clear();
      for (final s in toDispose) {
        s.dispose();
      }
    });
  }

  @override
  void dispose() {
    _liveShader?.dispose();
    _liveShader = null;
    _liveShaderKey = null;
    for (final s in _retiredLiveShaders) {
      s.dispose();
    }
    _retiredLiveShaders.clear();
    _labShader?.dispose();
    _labShader = null;
    super.dispose();
  }

  double get _effectiveTemperature {
    if (widget.temperature != null) {
      return widget.temperature!.clamp(-1.0, 1.0);
    }
    final wbShift = widget.wbAuto ? 0.0 : ((widget.kelvin - 5500) / 3000.0);
    return (wbShift + widget.style.temperature).clamp(-1.0, 1.0);
  }

  double get _effectiveTint => (widget.tint + widget.style.tint).clamp(-1.0, 1.0);
  double get _effectiveContrast => widget.contrast ?? widget.style.contrast;
  double get _effectiveSaturation => widget.saturation ?? widget.style.saturation;
  double get _effectiveHighlights =>
      widget.highlights ?? widget.hdrMode.highlightRecovery;
  double get _effectiveShadows => widget.shadows ?? widget.hdrMode.shadowLift;
  double get _effectiveGrainAmount =>
      widget.grainAmount ?? (widget.style.grainAmount * widget.styleIntensity);
  double get _effectiveGrainSize => widget.grainSize ?? widget.style.grainSize;
  double get _effectiveHalation =>
      widget.halation ?? (widget.style.halation * widget.styleIntensity);
  double get _effectiveVignette =>
      widget.vignette ?? (widget.style.vignette * widget.styleIntensity);

  static bool _listEquals(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Returns an immutable-uniform [ui.FragmentShader] for the current build,
  /// allocating a fresh instance whenever uniforms or LUT change and deferring
  /// disposal of the previous shader until after the frame completes.
  ui.FragmentShader _obtainLiveShader(
    ui.FragmentProgram program,
    ui.Image lutImage,
  ) {
    final key = <Object>[
      identityHashCode(lutImage),
      widget.timeSeconds,
      widget.exposure,
      _effectiveContrast,
      _effectiveHighlights,
      _effectiveShadows,
      _effectiveTemperature,
      _effectiveTint,
      _effectiveSaturation,
      widget.styleIntensity.clamp(0.0, 1.0),
      _effectiveGrainAmount,
      _effectiveGrainSize,
      _effectiveHalation,
      _effectiveVignette,
      widget.peakingEnabled,
      widget.peakingColor.r,
      widget.peakingColor.g,
      widget.peakingColor.b,
      widget.zebraEnabled,
      widget.zebraHigh,
      widget.zebraLow,
    ];

    final current = _liveShader;
    final prevKey = _liveShaderKey;
    if (current != null && prevKey != null && _listEquals(prevKey, key)) {
      return current;
    }

    if (current != null) {
      _scheduleShaderDisposal(current);
    }
    final fresh = program.fragmentShader();
    _configureLiveShader(fresh, lutImage);
    _liveShader = fresh;
    _liveShaderKey = key;
    return fresh;
  }

  /// Populates float uniforms 0..20 of `shaders/live_camera_pipeline.frag`.
  void _configureLiveShader(ui.FragmentShader shader, ui.Image lutImage) {
    shader
      ..setFloat(0, 1080.0) // u_size.x (overwritten by ImageFilter.shader)
      ..setFloat(1, 1440.0) // u_size.y (overwritten by ImageFilter.shader)
      ..setFloat(2, widget.timeSeconds) // u_time
      ..setFloat(3, widget.exposure) // u_exposure
      ..setFloat(4, _effectiveContrast) // u_contrast
      ..setFloat(5, _effectiveHighlights) // u_highlights
      ..setFloat(6, _effectiveShadows) // u_shadows
      ..setFloat(7, _effectiveTemperature) // u_temperature
      ..setFloat(8, _effectiveTint) // u_tint
      ..setFloat(9, _effectiveSaturation) // u_saturation
      ..setFloat(10, widget.styleIntensity.clamp(0.0, 1.0)) // u_lutIntensity
      ..setFloat(11, _effectiveGrainAmount) // u_grainAmount
      ..setFloat(12, _effectiveGrainSize) // u_grainSize
      ..setFloat(13, _effectiveHalation) // u_halation
      ..setFloat(14, _effectiveVignette) // u_vignette
      ..setFloat(15, widget.peakingEnabled ? 1.0 : 0.0) // u_peakingEnabled
      ..setFloat(16, widget.peakingColor.r) // u_peakingColor.r
      ..setFloat(17, widget.peakingColor.g) // u_peakingColor.g
      ..setFloat(18, widget.peakingColor.b) // u_peakingColor.b
      ..setFloat(19, widget.zebraEnabled ? widget.zebraHigh : 2.0) // u_zebraHigh
      ..setFloat(20, widget.zebraEnabled ? widget.zebraLow : -1.0) // u_zebraLow
      ..setImageSampler(1, lutImage, filterQuality: FilterQuality.low);
  }

  Widget _wrapMirrorAndZoom(Widget child, {bool applyDigitalZoom = true}) {
    var current = child;
    if (applyDigitalZoom && widget.digitalZoom > 1.01) {
      current = Transform.scale(
        scale: widget.digitalZoom.clamp(1.0, 8.0),
        child: current,
      );
    }
    if (widget.mirrorHorizontally) {
      current = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: current,
      );
    }
    return ClipRect(child: current);
  }

  @override
  Widget build(BuildContext context) {
    final lut = _lutImage;
    final hasValidLut = lut != null && !lut.debugDisposed;

    // Mode 1: Native camera texture stream (AVCaptureDevice/Camera2 already
    // handles optical/digital zoom natively, so skip widget Transform.scale).
    if (widget.textureId != null && widget.textureId! >= 0) {
      final texW = math.max(1.0, widget.previewWidth.toDouble());
      final texH = math.max(1.0, widget.previewHeight.toDouble());
      final texWidget = RepaintBoundary(
        child: _wrapMirrorAndZoom(
          FittedBox(
            fit: widget.fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: texW,
              height: texH,
              child: Texture(
                textureId: widget.textureId!,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
          applyDigitalZoom: false,
        ),
      );

      if (widget.useNativeLiveLook &&
          !widget.peakingEnabled &&
          !widget.zebraEnabled) {
        return texWidget;
      }

      final liveProgram = _liveProgram;
      if (ui.ImageFilter.isShaderFilterSupported &&
          liveProgram != null &&
          hasValidLut) {
        final liveShader = _obtainLiveShader(liveProgram, lut);
        return ImageFiltered(
          imageFilter: ui.ImageFilter.shader(
            liveShader,
            filterQuality: FilterQuality.low,
          ),
          child: texWidget,
        );
      }

      return ColorFiltered(
        colorFilter: LutTextureCache.instance.fallbackColorFilter(
          widget.style,
          widget.styleIntensity,
        ),
        child: texWidget,
      );
    }

    // Mode 2: Synthetic sensor frame (web / desktop / tests)
    final synth = widget.syntheticImage;
    if (synth != null && !synth.debugDisposed) {
      final labShader = _labShader;
      if (labShader != null && hasValidLut) {
        final recipe = PhotoEditRecipe(
          styleId: widget.style.id,
          styleName: widget.style.name,
          lutIntensity: widget.styleIntensity,
          exposure: widget.exposure,
          contrast: _effectiveContrast,
          highlights: _effectiveHighlights,
          shadows: _effectiveShadows,
          temperature: _effectiveTemperature,
          tint: _effectiveTint,
          saturation: _effectiveSaturation,
          vibrance: 0.0,
          grainAmount: _effectiveGrainAmount,
          grainSize: _effectiveGrainSize,
          halation: _effectiveHalation,
          vignette: _effectiveVignette,
        );

        return _wrapMirrorAndZoom(
          FittedBox(
            fit: widget.fit,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: math.max(1.0, synth.width.toDouble()),
              height: math.max(1.0, synth.height.toDouble()),
              child: CustomPaint(
                painter: _PhotoLabShaderPainter(
                  shader: labShader,
                  inputImage: synth,
                  lutImage: lut,
                  recipe: recipe,
                  splitX: 0.0,
                  peakingEnabled: widget.peakingEnabled,
                  peakingColor: widget.peakingColor,
                  zebraEnabled: widget.zebraEnabled,
                  zebraHigh: widget.zebraHigh,
                  zebraLow: widget.zebraLow,
                  timeSeconds: widget.timeSeconds,
                ),
              ),
            ),
          ),
        );
      }

      // Graceful fallback when shader asset isn't loaded (e.g., widget tests)
      return _wrapMirrorAndZoom(
        ColorFiltered(
          colorFilter: LutTextureCache.instance.fallbackColorFilter(
            widget.style,
            widget.styleIntensity,
          ),
          child: RawImage(
            image: synth,
            fit: widget.fit,
            filterQuality: FilterQuality.low,
          ),
        ),
      );
    }

    // Mode 3: Placeholder while sensor initializes
    return widget.placeholder ??
        const ColoredBox(
          color: Color(0xFF0A0B0E),
        );
  }
}

/// Non-destructive Photo Lab image preview backed by `photo_lab_pipeline.frag`,
/// supporting full [PhotoEditRecipe], [splitX] before/after wipe, focus
/// peaking, zebra exposure warnings, and geometric transforms, with graceful
/// fallback when shaders are unavailable in tests.
class PhotoLabShaderPreview extends StatefulWidget {
  const PhotoLabShaderPreview({
    super.key,
    required this.image,
    required this.recipe,
    this.style,
    this.splitX = 0.0,
    this.peakingEnabled = false,
    this.peakingColor = const Color(0xFFFFD60A),
    this.zebraEnabled = false,
    this.zebraHigh = 0.96,
    this.zebraLow = 0.03,
    this.timeSeconds = 0.0,
    this.fit = BoxFit.contain,
  });

  final ui.Image image;
  final PhotoEditRecipe recipe;
  final FilmStyle? style;
  final double splitX;
  final bool peakingEnabled;
  final Color peakingColor;
  final bool zebraEnabled;
  final double zebraHigh;
  final double zebraLow;
  final double timeSeconds;
  final BoxFit fit;

  @override
  State<PhotoLabShaderPreview> createState() => _PhotoLabShaderPreviewState();
}

class _PhotoLabShaderPreviewState extends State<PhotoLabShaderPreview> {
  ui.FragmentShader? _labShader;
  ui.Image? _lutImage;
  String _requestedStyleKey = '';

  FilmStyle get _resolvedStyle {
    if (widget.style != null) return widget.style!;
    for (final s in FilmStyle.defaults) {
      if (s.id == widget.recipe.styleId) return s;
    }
    return FilmStyle(
      id: widget.recipe.styleId,
      name: widget.recipe.styleName,
      subtitle: '',
      category: StyleCategory.creative,
      pipColorValue: 0xFFFF6B2B,
      builtInLutKey: widget.recipe.styleId,
    );
  }

  @override
  void initState() {
    super.initState();
    _initShader();
    _loadLutTexture();
  }

  @override
  void didUpdateWidget(covariant PhotoLabShaderPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recipe.styleId != widget.recipe.styleId ||
        oldWidget.style?.id != widget.style?.id ||
        oldWidget.style?.customLutFilePath != widget.style?.customLutFilePath) {
      _loadLutTexture();
    }
  }

  Future<void> _initShader() async {
    final cached = _ShaderProgramCache.getCached(_ShaderProgramCache.labAsset);
    if (cached != null && _labShader == null) {
      _labShader = cached.fragmentShader();
    }
    final program = await _ShaderProgramCache.load(_ShaderProgramCache.labAsset);
    if (!mounted || program == null) return;
    setState(() {
      _labShader ??= program.fragmentShader();
    });
  }

  Future<void> _loadLutTexture() async {
    final style = _resolvedStyle;
    final key =
        '${style.id}|${style.builtInLutKey}|${style.customLutFilePath ?? ""}';
    _requestedStyleKey = key;
    try {
      final img = await LutTextureCache.instance.getTexture(style);
      if (!mounted || _requestedStyleKey != key) return;
      setState(() {
        _lutImage = img;
      });
    } catch (_) {
      // Fallback ColorFiltered mode stays active if LUT fails to decode.
    }
  }

  @override
  void dispose() {
    _labShader?.dispose();
    super.dispose();
  }

  double? _cropAspectRatio(int w, int h) {
    final isLandscape = w >= h;
    double orient(double r) => isLandscape ? r : 1.0 / r;
    return switch (widget.recipe.cropAspectLabel) {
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
    if (widget.image.debugDisposed) {
      return const ColoredBox(color: Color(0xFF0A0B0E));
    }

    final rawW = math.max(1, widget.image.width);
    final rawH = math.max(1, widget.image.height);
    final turns = ((widget.recipe.quarterTurns % 4) + 4) % 4;
    final orientedW = turns.isOdd ? rawH : rawW;
    final orientedH = turns.isOdd ? rawW : rawH;
    final targetAspect =
        _cropAspectRatio(orientedW, orientedH) ?? (orientedW / orientedH);

    final labShader = _labShader;
    final lut = _lutImage;
    final useShader =
        labShader != null && lut != null && !lut.debugDisposed;

    Widget surface;
    if (useShader) {
      surface = AspectRatio(
        aspectRatio: rawW / rawH,
        child: CustomPaint(
          painter: _PhotoLabShaderPainter(
            shader: labShader,
            inputImage: widget.image,
            lutImage: lut,
            recipe: widget.recipe,
            splitX: widget.splitX.clamp(0.0, 1.0),
            peakingEnabled: widget.peakingEnabled,
            peakingColor: widget.peakingColor,
            zebraEnabled: widget.zebraEnabled,
            zebraHigh: widget.zebraHigh,
            zebraLow: widget.zebraLow,
            timeSeconds: widget.timeSeconds,
          ),
        ),
      );
    } else {
      // Graceful fallback for non-shader environments / widget tests
      surface = AspectRatio(
        aspectRatio: rawW / rawH,
        child: _FallbackLabPreview(
          image: widget.image,
          style: _resolvedStyle,
          recipe: widget.recipe,
          splitX: widget.splitX.clamp(0.0, 1.0),
        ),
      );
    }

    if (widget.recipe.flipHorizontal) {
      surface = Transform(
        alignment: Alignment.center,
        transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
        child: surface,
      );
    }
    if (turns != 0) {
      surface = RotatedBox(
        quarterTurns: turns,
        child: surface,
      );
    }
    if (widget.recipe.straightenDegrees.abs() > 0.05) {
      final rad = widget.recipe.straightenDegrees * math.pi / 180.0;
      final fillScale = (math.cos(rad.abs()) + math.sin(rad.abs())).clamp(1.0, 1.5);
      surface = Transform.rotate(
        angle: rad,
        child: Transform.scale(
          scale: fillScale,
          child: surface,
        ),
      );
    }

    return Center(
      child: AspectRatio(
        aspectRatio: targetAspect,
        child: ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: orientedW.toDouble(),
              height: orientedH.toDouble(),
              child: Center(child: surface),
            ),
          ),
        ),
      ),
    );
  }
}

class _FallbackLabPreview extends StatelessWidget {
  const _FallbackLabPreview({
    required this.image,
    required this.style,
    required this.recipe,
    required this.splitX,
  });

  final ui.Image image;
  final FilmStyle style;
  final PhotoEditRecipe recipe;
  final double splitX;

  @override
  Widget build(BuildContext context) {
    final graded = ColorFiltered(
      colorFilter: LutTextureCache.instance.fallbackColorFilter(
        style,
        recipe.lutIntensity,
      ),
      child: RawImage(
        image: image,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.low,
      ),
    );

    if (splitX <= 0.001) {
      return graded;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        graded,
        ClipRect(
          clipper: _LeftSplitClipper(splitX),
          child: RawImage(
            image: image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.low,
          ),
        ),
        Align(
          alignment: Alignment(splitX * 2.0 - 1.0, 0),
          child: Container(
            width: 2.0,
            color: const Color(0xFFFFFFFF),
          ),
        ),
      ],
    );
  }
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper(this.splitX);
  final double splitX;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * splitX.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) =>
      oldClipper.splitX != splitX;
}

class _PhotoLabShaderPainter extends CustomPainter {
  const _PhotoLabShaderPainter({
    required this.shader,
    required this.inputImage,
    required this.lutImage,
    required this.recipe,
    required this.splitX,
    required this.peakingEnabled,
    required this.peakingColor,
    required this.zebraEnabled,
    required this.zebraHigh,
    required this.zebraLow,
    required this.timeSeconds,
  });

  final ui.FragmentShader shader;
  final ui.Image inputImage;
  final ui.Image lutImage;
  final PhotoEditRecipe recipe;
  final double splitX;
  final bool peakingEnabled;
  final Color peakingColor;
  final bool zebraEnabled;
  final double zebraHigh;
  final double zebraLow;
  final double timeSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty ||
        inputImage.debugDisposed ||
        lutImage.debugDisposed) {
      return;
    }

    // Exact float uniform indices 0..22 matching shaders/photo_lab_pipeline.frag
    shader
      ..setFloat(0, size.width) // u_size.x
      ..setFloat(1, size.height) // u_size.y
      ..setFloat(2, timeSeconds) // u_time
      ..setFloat(3, recipe.exposure) // u_exposure
      ..setFloat(4, recipe.contrast) // u_contrast
      ..setFloat(5, recipe.highlights) // u_highlights
      ..setFloat(6, recipe.shadows) // u_shadows
      ..setFloat(7, recipe.temperature) // u_temperature
      ..setFloat(8, recipe.tint) // u_tint
      ..setFloat(9, recipe.saturation) // u_saturation
      ..setFloat(10, recipe.vibrance) // u_vibrance
      ..setFloat(11, recipe.lutIntensity.clamp(0.0, 1.0)) // u_lutIntensity
      ..setFloat(12, recipe.grainAmount) // u_grainAmount
      ..setFloat(13, recipe.grainSize) // u_grainSize
      ..setFloat(14, recipe.halation) // u_halation
      ..setFloat(15, recipe.vignette) // u_vignette
      ..setFloat(16, splitX) // u_splitX
      ..setFloat(17, peakingEnabled ? 1.0 : 0.0) // u_peakingEnabled
      ..setFloat(18, peakingColor.r) // u_peakingColor.r
      ..setFloat(19, peakingColor.g) // u_peakingColor.g
      ..setFloat(20, peakingColor.b) // u_peakingColor.b
      ..setFloat(21, zebraEnabled ? zebraHigh : 2.0) // u_zebraHigh
      ..setFloat(22, zebraEnabled ? zebraLow : -1.0) // u_zebraLow
      ..setImageSampler(0, inputImage, filterQuality: FilterQuality.low)
      ..setImageSampler(1, lutImage, filterQuality: FilterQuality.low);

    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _PhotoLabShaderPainter oldDelegate) => true;
}
