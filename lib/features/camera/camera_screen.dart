import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:kinetik_camera/features/activity/activity_heatmap_screen.dart';
import 'package:kinetik_camera/features/gallery/gallery_screen.dart';
import 'package:kinetik_camera/features/settings/settings_screen.dart';
import 'package:kinetik_camera/features/studio/colorway_studio_screen.dart';
import 'package:kinetik_camera/features/styles/styles_manager_screen.dart';
import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/lut/filter_thumbnail_cache.dart';
import '../../core/models/camera_settings.dart';
import '../../core/models/film_style.dart';
import '../../core/models/shooting_state.dart';
import '../../widgets/filter_preset_strip.dart';
import '../../widgets/precision_focus_ring.dart';
import '../../widgets/pro_control_tray.dart';
import '../../widgets/shader_preview.dart';
import '../../widgets/viewfinder_overlays.dart';
import 'photo_review_overlay.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.controller});

  final KinetikCameraController controller;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _recPulseController;

  bool _focusRingVisible = false;
  Timer? _focusRingHideTimer;

  bool _evBadgeVisible = false;
  Timer? _evBadgeHideTimer;

  double _pinchStartZoom = 1.0;
  bool _twoFingerScaleStart = false;
  bool _didPinchZoom = false;
  bool _isVerticalEvDrag = false;
  double _evDragAccumPx = 0.0;
  ActiveDialParam? _savedDialParam;

  String? _lastRearLensId;
  bool _shutterPressed = false;
  bool _prewarmedAfterInit = false;

  @override
  void initState() {
    super.initState();
    _recPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    if (widget.controller.state.isRecording) {
      _recPulseController.repeat(reverse: true);
    }
    if (widget.controller.activeLens.facing == 'back') {
      _lastRearLensId = widget.controller.activeLens.id;
    }
    if (widget.controller.isInitialized) {
      _schedulePrewarm();
    }
  }

  void _schedulePrewarm() {
    if (_prewarmedAfterInit) return;
    _prewarmedAfterInit = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        FilterThumbnailCache.instance.prewarm(widget.controller.styles);
      }
    });
  }

  @override
  void dispose() {
    _recPulseController.dispose();
    _focusRingHideTimer?.cancel();
    _evBadgeHideTimer?.cancel();
    super.dispose();
  }

  void _syncAnimationAndCache(KinetikCameraController ctrl) {
    if (ctrl.state.isRecording && !_recPulseController.isAnimating) {
      _recPulseController.repeat(reverse: true);
    } else if (!ctrl.state.isRecording && _recPulseController.isAnimating) {
      _recPulseController.stop();
      _recPulseController.reset();
    }

    if (ctrl.activeLens.facing == 'back') {
      _lastRearLensId = ctrl.activeLens.id;
    }

    if (!_prewarmedAfterInit && ctrl.isInitialized) {
      _schedulePrewarm();
    }
  }

  void _scheduleFocusRingHide() {
    _focusRingHideTimer?.cancel();
    _focusRingHideTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _focusRingVisible = false);
      }
    });
  }

  void _scheduleEvBadgeHide() {
    _evBadgeHideTimer?.cancel();
    _evBadgeHideTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() => _evBadgeVisible = false);
      }
    });
  }

  void _openGallery() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GalleryScreen(controller: widget.controller),
      ),
    );
  }

  void _openStylesManager() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StylesManagerScreen(controller: widget.controller),
      ),
    );
  }

  void _openStudio() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ColorwayStudioScreen(controller: widget.controller),
      ),
    );
  }

  void _openActivity() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ActivityHeatmapScreen(controller: widget.controller),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(controller: widget.controller),
      ),
    );
  }

  void _toggleProMode() {
    final ctrl = widget.controller;
    final next = !ctrl.settings.proModeEnabled;
    unawaited(ctrl.audioHaptics.playSwitch(next));
    unawaited(ctrl.updateSettings(ctrl.settings.copyWith(proModeEnabled: next)));
  }

  void _toggleFiltersStrip() {
    final ctrl = widget.controller;
    final next = !ctrl.settings.showFiltersStrip;
    unawaited(ctrl.audioHaptics.playSwitch(next));
    unawaited(
      ctrl.updateSettings(ctrl.settings.copyWith(showFiltersStrip: next)),
    );
  }

  Future<void> _flipCamera() async {
    final ctrl = widget.controller;
    final lenses = ctrl.lenses;
    if (lenses.isEmpty) return;

    if (ctrl.activeLens.facing == 'back') {
      final front = lenses.where((l) => l.facing == 'front').toList();
      if (front.isNotEmpty) {
        await ctrl.switchLens(front.first.id);
      }
    } else {
      final rearList = lenses.where((l) => l.facing == 'back').toList();
      if (rearList.isNotEmpty) {
        final target = rearList.firstWhere(
          (l) => l.id == _lastRearLensId,
          orElse: () => rearList.firstWhere(
            (l) => l.role == 'wide',
            orElse: () => rearList.first,
          ),
        );
        await ctrl.switchLens(target.id);
      }
    }
  }

  IconData _flashIcon(FlashMode mode) {
    return switch (mode) {
      FlashMode.off => Icons.flash_off_rounded,
      FlashMode.auto => Icons.flash_auto_rounded,
      FlashMode.on => Icons.flash_on_rounded,
      FlashMode.torch => Icons.flashlight_on_rounded,
    };
  }

  String _formatDuration(int ms) {
    final totalSec = math.max(0, ms ~/ 1000);
    final mins = (totalSec ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSec % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        _syncAnimationAndCache(ctrl);

        final state = ctrl.state;
        final settings = ctrl.settings;
        final style = ctrl.activeStyle;
        final accent = ctrl.activeColorway.accentColor;
        final reviewEntry = ctrl.lastCapturedForReview;

        final visibleStyles =
            ctrl.dialStyles.isNotEmpty ? ctrl.dialStyles : ctrl.styles;
        final stripStyles = visibleStyles.any((s) => s.id == style.id)
            ? visibleStyles
            : <FilmStyle>[style, ...visibleStyles];

        return Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, viewport) {
                final isShort = viewport.maxHeight < 650;
                final horizontalPad = viewport.maxWidth < 360 ? 8.0 : 12.0;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        isShort ? 2 : 4,
                        horizontalPad,
                        isShort ? 6 : 10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTopBar(
                            ctrl: ctrl,
                            state: state,
                            settings: settings,
                            style: style,
                            accent: accent,
                          ),
                          SizedBox(height: isShort ? 4 : 6),
                          Expanded(
                            child: _buildViewfinder(
                              ctrl: ctrl,
                              state: state,
                              settings: settings,
                              style: style,
                              accent: accent,
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: settings.showFiltersStrip
                                ? Padding(
                                    padding:
                                        EdgeInsets.only(top: isShort ? 6 : 8),
                                    child: FilterPresetStrip(
                                      styles: stripStyles,
                                      activeStyle: style,
                                      intensity: state.styleIntensity,
                                      onSelectStyle: (selected) =>
                                          ctrl.selectStyle(selected.id),
                                      onIntensityChanged: ctrl.setStyleIntensity,
                                      onManageTap: _openStylesManager,
                                      accentColor: accent,
                                      showHeaderDetails: !isShort,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: settings.proModeEnabled
                                ? Padding(
                                    padding:
                                        EdgeInsets.only(top: isShort ? 6 : 8),
                                    child: ProControlTray(
                                      controller: ctrl,
                                      compact: isShort,
                                      onOpenStudio: _openStudio,
                                      onOpenActivity: _openActivity,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          SizedBox(height: isShort ? 6 : 10),
                          _buildBottomCaptureDock(
                            ctrl: ctrl,
                            state: state,
                            settings: settings,
                            accent: accent,
                            isShort: isShort,
                          ),
                        ],
                      ),
                    ),
                    if (reviewEntry != null)
                      Positioned.fill(
                        child: PhotoReviewOverlay(
                          controller: ctrl,
                          entry: reviewEntry,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar({
    required KinetikCameraController ctrl,
    required ShootingState state,
    required CameraSettings settings,
    required FilmStyle style,
    required Color accent,
  }) {
    final flashActive = state.flashMode != FlashMode.off;

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          GestureDetector(
            onLongPress: () => ctrl.setFlashMode(
              state.flashMode == FlashMode.torch
                  ? FlashMode.off
                  : FlashMode.torch,
            ),
            child: IconButton(
              onPressed: ctrl.cycleFlashMode,
              tooltip: 'Flash',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              icon: Icon(
                _flashIcon(state.flashMode),
                size: 22,
                color: flashActive
                    ? const Color(0xFFFFD60A)
                    : const Color(0xFFF5F5F7),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Center(
              child: state.isRecording
                  ? _RecordingTimerPill(
                      pulseAnimation: _recPulseController,
                      timecode: _formatDuration(state.recordingDurationMs),
                      audioPeakLevel: state.audioPeakLevel,
                      recordAudio: settings.videoRecordAudio,
                    )
                  : GestureDetector(
                      onTap: _toggleFiltersStrip,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141518),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: settings.showFiltersStrip
                                ? style.pipColor.withValues(alpha: 0.55)
                                : const Color(0x1EFFFFFF),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: style.pipColor,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                style.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFF5F5F7),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              settings.showFiltersStrip
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: const Color(0xFF8E8E93),
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            key: const Key('camera_pro_toggle'),
            onTap: _toggleProMode,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: settings.proModeEnabled
                    ? const Color(0xFFFFD60A)
                    : const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: settings.proModeEnabled
                      ? const Color(0xFFFFD60A)
                      : const Color(0x24FFFFFF),
                ),
              ),
              child: Text(
                'PRO',
                style: TextStyle(
                  color: settings.proModeEnabled
                      ? const Color(0xFF000000)
                      : const Color(0xFFF5F5F7),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: _openSettings,
            tooltip: 'Settings',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            icon: Icon(
              Icons.settings_rounded,
              size: 21,
              color: settings.proModeEnabled
                  ? accent
                  : const Color(0xFFF5F5F7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewfinder({
    required KinetikCameraController ctrl,
    required ShootingState state,
    required CameraSettings settings,
    required FilmStyle style,
    required Color accent,
  }) {
    final lens = ctrl.activeLens;

    Widget buildOverlays(double rollDeg, double pitchDeg) => ViewfinderOverlays(
          gridType: settings.gridType,
          showHorizonLevel: settings.showHorizonLevel,
          rollDegrees: rollDeg,
          pitchDegrees: pitchDeg,
          aspectRatio: settings.aspectRatio,
          focusReticleNormalized: ctrl.focusPointNormalized,
          focusTriggerId: ctrl.focusPulseId,
          focusLocked: !state.focusAuto,
          countdownRemaining: state.countdownRemaining,
          burstCount: state.burstCount,
          isRecording: false,
          recordingDurationMs: state.recordingDurationMs,
          audioPeakLevel: state.audioPeakLevel,
          recordAudio: settings.videoRecordAudio,
          accentColor: const Color(0xFFFFD60A),
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: const Color(0xFF090A0C),
        child: LayoutBuilder(
          builder: (context, vfBox) {
            final vfW = math.max(1.0, vfBox.maxWidth);
            final vfH = math.max(1.0, vfBox.maxHeight);

            return Stack(
              fit: StackFit.expand,
              children: [
                PrecisionFocusRingOverlay(
                  focusNormalized: state.focusNormalized,
                  onFocusChanged: ctrl.setManualFocus,
                  onFocusEnd: _scheduleFocusRingHide,
                  onToggleMacro: () {
                    ctrl.toggleMacro();
                    _scheduleFocusRingHide();
                  },
                  onResetAutoFocus: () {
                    ctrl.tapToFocus(
                      ctrl.focusPointNormalized ?? const Offset(0.5, 0.5),
                    );
                    _scheduleFocusRingHide();
                  },
                  focusAuto: state.focusAuto,
                  macroEnabled: state.macroEnabled,
                  activeLens: lens,
                  focusPointNormalized:
                      ctrl.focusPointNormalized ?? const Offset(0.5, 0.5),
                  showMagnifierLoupe: settings.showMagnifierLoupe,
                  loupeImage: ctrl.syntheticFrame,
                  colorway: ctrl.activeColorway,
                  accentColor: const Color(0xFFFFD60A),
                  isVisible: _focusRingVisible,
                  enableDragToSummon: false,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      final norm = Offset(
                        (details.localPosition.dx / vfW).clamp(0.0, 1.0),
                        (details.localPosition.dy / vfH).clamp(0.0, 1.0),
                      );
                      ctrl.tapToFocus(norm);
                    },
                    onDoubleTap: () => unawaited(ctrl.toggleGridOverlay()),
                    onScaleStart: (details) {
                      _pinchStartZoom = state.digitalZoom;
                      _twoFingerScaleStart = details.pointerCount >= 2;
                      _didPinchZoom = false;
                      _isVerticalEvDrag = false;
                      _evDragAccumPx = 0.0;
                      _savedDialParam = null;
                    },
                    onScaleUpdate: (details) {
                      if (details.pointerCount >= 2) {
                        if ((details.scale - 1.0).abs() >= 0.03) {
                          _didPinchZoom = true;
                          ctrl.setDigitalZoom(
                            (_pinchStartZoom * details.scale)
                                .clamp(1.0, ctrl.maxZoom),
                          );
                        }
                        return;
                      }

                      final dx = details.focalPointDelta.dx;
                      final dy = details.focalPointDelta.dy;
                      if (!_isVerticalEvDrag &&
                          dy.abs() > 1.5 &&
                          dy.abs() >= dx.abs()) {
                        _isVerticalEvDrag = true;
                        _savedDialParam = ctrl.state.activeDialParam;
                        if (_savedDialParam != ActiveDialParam.ev) {
                          ctrl.setActiveDialParam(ActiveDialParam.ev);
                        }
                        _evBadgeHideTimer?.cancel();
                        setState(() => _evBadgeVisible = true);
                      }

                      if (_isVerticalEvDrag) {
                        _evDragAccumPx += -dy;
                        const stepPx = 16.0;
                        final steps = (_evDragAccumPx / stepPx).truncate();
                        if (steps != 0) {
                          _evDragAccumPx -= steps * stepPx;
                          ctrl.stepActionDial(steps);
                        }
                      }
                    },
                    onScaleEnd: (_) {
                      if (_isVerticalEvDrag) {
                        if (_savedDialParam != null &&
                            _savedDialParam != ActiveDialParam.ev) {
                          ctrl.setActiveDialParam(_savedDialParam!);
                        }
                        _scheduleEvBadgeHide();
                      } else if (_twoFingerScaleStart && !_didPinchZoom) {
                        unawaited(ctrl.toggleGridOverlay());
                      }
                      _isVerticalEvDrag = false;
                      _savedDialParam = null;
                      _twoFingerScaleStart = false;
                      _didPinchZoom = false;
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(
                          child: LiveCameraShaderPreview(
                            textureId: ctrl.nativeTextureId,
                            syntheticImage: ctrl.syntheticFrame,
                            useNativeLiveLook: ctrl.usesNativeLiveLook,
                            style: style,
                            styleIntensity: state.styleIntensity,
                            exposure: state.evBias,
                            hdrMode: settings.hdrMode,
                            kelvin: state.kelvin,
                            wbAuto: state.wbAuto,
                            tint: state.tint,
                            peakingEnabled: settings.proModeEnabled &&
                                settings.focusPeakingEnabled,
                            peakingColor: Color(settings.peakingColorHex),
                            zebraEnabled: settings.proModeEnabled &&
                                settings.zebraEnabled,
                            zebraHigh: settings.zebraHighlightThreshold,
                            zebraLow: settings.zebraShadowThreshold,
                            mirrorHorizontally: lens.facing == 'front' &&
                                settings.mirrorFrontCamera,
                            digitalZoom: state.digitalZoom,
                            previewWidth: ctrl.previewWidth,
                            previewHeight: ctrl.previewHeight,
                            fit: BoxFit.cover,
                            placeholder: _ViewfinderPlaceholder(
                              lens: lens,
                              style: style,
                            ),
                          ),
                        ),
                        if (settings.showHorizonLevel)
                          AnimatedBuilder(
                            animation: ctrl.tiltLighting,
                            builder: (context, _) => buildOverlays(
                              ctrl.tiltLighting.rollDegrees,
                              ctrl.tiltLighting.pitchDegrees,
                            ),
                          )
                        else
                          buildOverlays(0.0, 0.0),
                      ],
                    ),
                  ),
                ),

                // Floating vertical exposure indicator
                if (_evBadgeVisible || state.evBias.abs() > 0.05)
                  if (vfH >= 120)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xA6000000),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: const Color(0x66FFD60A),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.wb_sunny_rounded,
                              size: 13,
                              color: Color(0xFFFFD60A),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${state.evBias >= 0 ? '+' : ''}${state.evBias.toStringAsFixed(1)}',
                              style: const TextStyle(
                                color: Color(0xFFFFD60A),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                // Floating Lens Selector Pill at bottom-center
                if (vfH >= 110)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Center(
                      child: _LensSelectorPill(
                        lenses: ctrl.lenses,
                        activeLens: lens,
                        digitalZoom: state.digitalZoom,
                        onSelectLens: ctrl.switchLens,
                        onResetDigitalZoom: () => ctrl.setDigitalZoom(1.0),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBottomCaptureDock({
    required KinetikCameraController ctrl,
    required ShootingState state,
    required CameraSettings settings,
    required Color accent,
    required bool isShort,
  }) {
    final isVideo = state.captureMode == CaptureMode.video;
    final shutterOuter = isShort ? 64.0 : 74.0;
    final sideBtnSize = isShort ? 46.0 : 52.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Mode row: PHOTO | VIDEO + Filter strip toggle
        SizedBox(
          width: double.infinity,
          height: 34,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ModeTab(
                    label: 'PHOTO',
                    selected: !isVideo,
                    accent: const Color(0xFFFFD60A),
                    onTap: () => ctrl.setCaptureMode(CaptureMode.photo),
                  ),
                  const SizedBox(width: 14),
                  _ModeTab(
                    label: 'VIDEO',
                    selected: isVideo,
                    accent: const Color(0xFFFF453A),
                    onTap: () => ctrl.setCaptureMode(CaptureMode.video),
                  ),
                ],
              ),
              Positioned(
                right: 0,
                child: Tooltip(
                  message: 'Filters',
                  child: GestureDetector(
                    onTap: _toggleFiltersStrip,
                    child: Container(
                      width: 32,
                      height: 28,
                      decoration: BoxDecoration(
                        color: settings.showFiltersStrip
                            ? accent.withValues(alpha: 0.22)
                            : const Color(0xFF1C1C1E),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: settings.showFiltersStrip
                              ? accent.withValues(alpha: 0.75)
                              : const Color(0x1EFFFFFF),
                        ),
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: settings.showFiltersStrip
                            ? accent
                            : const Color(0xFFB4BAC5),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: isShort ? 6 : 10),
        // Classic 3-item primary dock: Gallery | Shutter | Flip Camera
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _GalleryDockButton(
              size: sideBtnSize,
              count: ctrl.filmRoll.length,
              latestPath: ctrl.filmRoll.isNotEmpty
                  ? ctrl.filmRoll.first.renderedPath
                  : null,
              onTap: _openGallery,
            ),
            _AppleShutterButton(
              key: const Key('camera_shutter_button'),
              size: shutterOuter,
              isVideo: isVideo,
              isRecording: state.isRecording,
              isCapturing: state.isCapturing,
              isPressed: _shutterPressed,
              burstCount: state.burstCount,
              onTapDown: () => setState(() => _shutterPressed = true),
              onTapCancel: () => setState(() => _shutterPressed = false),
              onPressed: () {
                setState(() => _shutterPressed = false);
                unawaited(ctrl.capturePhotoOrToggleVideo());
              },
              onLongPressStart: isVideo
                  ? null
                  : () {
                      setState(() => _shutterPressed = true);
                      ctrl.startBurst();
                    },
              onLongPressEnd: isVideo
                  ? null
                  : () {
                      setState(() => _shutterPressed = false);
                      ctrl.stopBurst();
                    },
            ),
            Tooltip(
              message: 'Flip Camera',
              child: GestureDetector(
                onTap: _flipCamera,
                child: Container(
                  width: sideBtnSize,
                  height: sideBtnSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1C1C1E),
                    border: Border.all(color: const Color(0x1EFFFFFF)),
                  ),
                  child: const Icon(
                    Icons.flip_camera_ios_rounded,
                    size: 22,
                    color: Color(0xFFF5F5F7),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecordingTimerPill extends StatelessWidget {
  const _RecordingTimerPill({
    required this.pulseAnimation,
    required this.timecode,
    required this.audioPeakLevel,
    required this.recordAudio,
  });

  final Animation<double> pulseAnimation;
  final String timecode;
  final double audioPeakLevel;
  final bool recordAudio;

  @override
  Widget build(BuildContext context) {
    final level = audioPeakLevel.clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF2B1012),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x88FF3B30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: pulseAnimation,
            builder: (context, _) {
              final alpha = 0.45 + 0.55 * pulseAnimation.value;
              return Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFF3B30).withValues(alpha: alpha),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          Text(
            timecode,
            style: const TextStyle(
              color: Color(0xFFFFFFFF),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (recordAudio) ...[
            const SizedBox(width: 8),
            Container(
              width: 26,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x44FFFFFF),
                borderRadius: BorderRadius.circular(2),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: math.max(0.08, level),
                child: Container(
                  decoration: BoxDecoration(
                    color: level > 0.85
                        ? const Color(0xFFFF3B30)
                        : const Color(0xFF34C759),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LensSelectorPill extends StatelessWidget {
  const _LensSelectorPill({
    required this.lenses,
    required this.activeLens,
    required this.digitalZoom,
    required this.onSelectLens,
    required this.onResetDigitalZoom,
  });

  final List<CameraLensInfo> lenses;
  final CameraLensInfo activeLens;
  final double digitalZoom;
  final ValueChanged<String> onSelectLens;
  final VoidCallback onResetDigitalZoom;

  @override
  Widget build(BuildContext context) {
    final rearLenses = lenses.where((l) => l.facing == 'back').toList();
    final showZoomOverride = digitalZoom > 1.05;

    if (activeLens.facing == 'front' || rearLenses.isEmpty) {
      final zoomLabel = showZoomOverride
          ? '${digitalZoom.toStringAsFixed(1)}×'
          : '1×';
      return GestureDetector(
        onTap: showZoomOverride ? onResetDigitalZoom : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0x99000000),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0x24FFFFFF)),
          ),
          child: Text(
            zoomLabel,
            style: const TextStyle(
              color: Color(0xFFFFD60A),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0x99000000),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final lens in rearLenses)
            GestureDetector(
              onTap: () {
                if (lens.id == activeLens.id && showZoomOverride) {
                  onResetDigitalZoom();
                } else {
                  onSelectLens(lens.id);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: lens.id == activeLens.id
                      ? const Color(0x38FFFFFF)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  lens.id == activeLens.id && showZoomOverride
                      ? '${(lens.zoomFactor * digitalZoom).toStringAsFixed(1)}×'
                      : lens.label.replaceAll('x', '×'),
                  style: TextStyle(
                    color: lens.id == activeLens.id
                        ? const Color(0xFFFFD60A)
                        : const Color(0xFFE5E5EA),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? accent : const Color(0xFF8E8E93),
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }
}

class _GalleryDockButton extends StatelessWidget {
  const _GalleryDockButton({
    required this.size,
    required this.count,
    required this.latestPath,
    required this.onTap,
  });

  final double size;
  final int count;
  final String? latestPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final provider =
        latestPath != null ? FileStore.instance.imageProviderForPath(latestPath!) : null;

    return Tooltip(
      message: 'Gallery',
      child: GestureDetector(
        key: const Key('camera_gallery_button'),
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x24FFFFFF), width: 1.0),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (provider != null)
                  Image(
                    image: provider,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.photo_library_rounded,
                      size: 22,
                      color: Color(0xFFB4BAC5),
                    ),
                  )
                else
                  const Icon(
                    Icons.photo_library_rounded,
                    size: 22,
                    color: Color(0xFFB4BAC5),
                  ),
                if (count > 0)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC000000),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          color: Color(0xFFF5F5F7),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AppleShutterButton extends StatelessWidget {
  const _AppleShutterButton({
    super.key,
    required this.size,
    required this.isVideo,
    required this.isRecording,
    required this.isCapturing,
    required this.isPressed,
    required this.burstCount,
    required this.onTapDown,
    required this.onTapCancel,
    required this.onPressed,
    this.onLongPressStart,
    this.onLongPressEnd,
  });

  final double size;
  final bool isVideo;
  final bool isRecording;
  final bool isCapturing;
  final bool isPressed;
  final int burstCount;
  final VoidCallback onTapDown;
  final VoidCallback onTapCancel;
  final VoidCallback onPressed;
  final VoidCallback? onLongPressStart;
  final VoidCallback? onLongPressEnd;

  @override
  Widget build(BuildContext context) {
    final innerDiameter = size - 12;
    final stopSquareSize = size * 0.38;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => onTapDown(),
      onTapCancel: onTapCancel,
      onTap: onPressed,
      onLongPressStart:
          onLongPressStart == null ? null : (_) => onLongPressStart!(),
      onLongPressEnd:
          onLongPressEnd == null ? null : (_) => onLongPressEnd!(),
      child: AnimatedScale(
        scale: isPressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: const Color(0xFFFFFFFF),
                    width: 3.5,
                  ),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                width: isRecording ? stopSquareSize : innerDiameter,
                height: isRecording ? stopSquareSize : innerDiameter,
                decoration: BoxDecoration(
                  color: isVideo
                      ? const Color(0xFFFF3B30)
                      : (isCapturing
                          ? const Color(0xFFD1D1D6)
                          : const Color(0xFFFFFFFF)),
                  borderRadius: BorderRadius.circular(
                    isRecording ? 7 : innerDiameter * 0.5,
                  ),
                ),
              ),
              if (burstCount > 0)
                Text(
                  '$burstCount',
                  style: const TextStyle(
                    color: Color(0xFF000000),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewfinderPlaceholder extends StatelessWidget {
  const _ViewfinderPlaceholder({
    required this.lens,
    required this.style,
  });

  final CameraLensInfo lens;
  final FilmStyle style;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0A0B0E),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.camera_alt_outlined,
              size: 30,
              color: style.pipColor.withValues(alpha: 0.75),
            ),
            const SizedBox(height: 6),
            Text(
              '${lens.equiv35mm}mm · ${style.name}',
              style: const TextStyle(
                color: Color(0xFF8E8E93),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
