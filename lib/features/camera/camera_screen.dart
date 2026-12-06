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
import '../../core/models/camera_settings.dart';
import '../../core/models/colorway.dart';
import '../../core/models/film_style.dart';
import '../../core/models/shooting_state.dart';
import '../../widgets/histogram_widget.dart';
import '../../widgets/knurled_dial.dart';
import '../../widgets/precision_focus_ring.dart';
import '../../widgets/shader_preview.dart';
import '../../widgets/shutter_button.dart';
import '../../widgets/tactile_chassis.dart';
import '../../widgets/tactile_switch.dart';
import '../../widgets/viewfinder_overlays.dart';
import 'photo_review_overlay.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.controller});

  final KinetikCameraController controller;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  bool _showStylePopover = false;
  bool _focusRingVisible = false;
  Timer? _focusRingHideTimer;

  double _pinchStartZoom = 1.0;
  bool _isFocusDragging = false;
  bool _hasTriggeredFocusDrag = false;
  bool _twoFingerScaleStart = false;
  bool _didPinchZoom = false;

  @override
  void dispose() {
    _focusRingHideTimer?.cancel();
    super.dispose();
  }

  void _scheduleFocusRingHide() {
    _focusRingHideTimer?.cancel();
    _focusRingHideTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _focusRingVisible = false);
      }
    });
  }

  void _stepStyle(int delta) {
    final ctrl = widget.controller;
    final list = ctrl.dialStyles.isNotEmpty ? ctrl.dialStyles : ctrl.styles;
    if (list.isEmpty) return;
    var idx = list.indexWhere((s) => s.id == ctrl.activeStyle.id);
    if (idx < 0) idx = 0;
    final nextIdx = ((idx + delta) % list.length + list.length) % list.length;
    ctrl.selectStyle(list[nextIdx].id);
  }

  void _openGallery() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GalleryScreen(controller: widget.controller),
      ),
    );
  }

  void _openStylesManager() {
    if (_showStylePopover) {
      setState(() => _showStylePopover = false);
    }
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

  void _cyclePipeline() {
    final settings = widget.controller.settings;
    const values = ProcessingPipeline.values;
    final next = values[(values.indexOf(settings.pipeline) + 1) % values.length];
    widget.controller.audioHaptics.playSwitch(true);
    widget.controller.updateSettings(settings.copyWith(pipeline: next));
  }

  void _cycleHdr() {
    final settings = widget.controller.settings;
    const values = HdrMode.values;
    final next = values[(values.indexOf(settings.hdrMode) + 1) % values.length];
    widget.controller.audioHaptics.playSwitch(next != HdrMode.off);
    widget.controller.updateSettings(settings.copyWith(hdrMode: next));
  }

  void _cycleAspectRatio() {
    final settings = widget.controller.settings;
    const values = CaptureAspectRatio.values;
    final next =
        values[(values.indexOf(settings.aspectRatio) + 1) % values.length];
    widget.controller.audioHaptics.playDialTick();
    widget.controller.updateSettings(settings.copyWith(aspectRatio: next));
  }

  void _cycleVideoFps() {
    final settings = widget.controller.settings;
    const fpsOptions = [24, 30, 60];
    final idx = fpsOptions.indexOf(settings.videoFps);
    final next = fpsOptions[(idx + 1) % fpsOptions.length];
    widget.controller.audioHaptics.playDialTick();
    widget.controller.updateSettings(settings.copyWith(videoFps: next));
  }

  String _activeDialValueLabel(ShootingState state) {
    return switch (state.activeDialParam) {
      ActiveDialParam.ev =>
        '${state.evBias >= 0 ? '+' : ''}${state.evBias.toStringAsFixed(1)}',
      ActiveDialParam.shutter => state.shutterFormatted,
      ActiveDialParam.iso =>
        '${state.exposureMode == ExposureMode.auto || state.exposureMode == ExposureMode.shutterPriority ? state.liveIso : state.iso}',
      ActiveDialParam.wb => state.wbAuto ? 'AUTO' : '${state.kelvin}K',
      ActiveDialParam.tint =>
        '${state.tint >= 0 ? '+' : ''}${(state.tint * 100).round()}',
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.controller,
        widget.controller.tiltLighting,
      ]),
      builder: (context, _) {
        final ctrl = widget.controller;
        final colorway = ctrl.activeColorway;
        final tilt = ctrl.tiltLighting;
        final state = ctrl.state;
        final settings = ctrl.settings;
        final style = ctrl.activeStyle;

        return Scaffold(
          backgroundColor: const Color(0xFF060709),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, viewport) {
                final isShort = viewport.maxHeight < 650;
                final isWide = viewport.maxWidth >= 660;
                final bottomStickerPad = ctrl.activeStickers.isNotEmpty ? 28.0 : 10.0;
                final outerPad = viewport.maxWidth < 360 ? 4.0 : 8.0;

                return Padding(
                  padding: EdgeInsets.all(outerPad),
                  child: TactileChassis(
                    colorway: colorway,
                    lightX: tilt.lightX,
                    lightY: tilt.lightY,
                    stickers: ctrl.activeStickers,
                    onStickerTap: (_) => _openStudio(),
                    borderRadius: 24,
                    topPlateFraction: isShort ? 0.14 : 0.13,
                    padding: EdgeInsets.fromLTRB(
                      10,
                      isShort ? 21 : 24,
                      10,
                      bottomStickerPad,
                    ),
                    child: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopHardwareDeck(
                              colorway: colorway,
                              state: state,
                              style: style,
                              lightX: tilt.lightX,
                              lightY: tilt.lightY,
                              isWide: isWide,
                              isShort: isShort,
                            ),
                            SizedBox(height: isShort ? 6 : 8),
                            Expanded(
                              child: _buildViewfinderBezel(
                                colorway: colorway,
                                state: state,
                                settings: settings,
                                style: style,
                                lightX: tilt.lightX,
                                lightY: tilt.lightY,
                                rollDegrees: tilt.rollDegrees,
                                pitchDegrees: tilt.pitchDegrees,
                              ),
                            ),
                            SizedBox(height: isShort ? 6 : 8),
                            _buildOledTelemetryStrip(
                              colorway: colorway,
                              state: state,
                              settings: settings,
                              isShort: isShort,
                            ),
                            SizedBox(height: isShort ? 6 : 8),
                            _buildBottomHardwareDeck(
                              colorway: colorway,
                              state: state,
                              lightX: tilt.lightX,
                              lightY: tilt.lightY,
                              isShort: isShort,
                            ),
                          ],
                        ),
                        if (_showStylePopover)
                          Positioned(
                            top: isWide ? 48 : (isShort ? 82 : 94),
                            left: 4,
                            right: 4,
                            child: _buildStylePopover(
                              colorway: colorway,
                              style: style,
                              state: state,
                              maxHeight: math.max(
                                120.0,
                                viewport.maxHeight - (isWide ? 90.0 : 140.0),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopHardwareDeck({
    required CameraColorway colorway,
    required ShootingState state,
    required FilmStyle style,
    required double lightX,
    required double lightY,
    required bool isWide,
    required bool isShort,
  }) {
    final flashSwitch = GestureDetector(
      onLongPress: () {
        widget.controller.setFlashMode(
          state.flashMode == FlashMode.torch
              ? FlashMode.off
              : FlashMode.torch,
        );
      },
      child: TactileToggleSwitch(
        labels: const ['OFF', 'AUTO', 'ON', 'TORCH'],
        selectedIndex: state.flashMode.index,
        onChanged: (idx) =>
            widget.controller.setFlashMode(FlashMode.values[idx]),
        colorway: colorway,
        lightX: lightX,
        lightY: lightY,
        compact: true,
        height: isShort ? 28 : 30,
        showTallyLed: state.flashMode == FlashMode.torch,
        tallyLedActive: state.flashMode == FlashMode.torch,
        tallyLedColor: const Color(0xFFFFB703),
      ),
    );

    final modeRocker = TactileToggleSwitch(
      labels: const ['PHOTO', 'VIDEO'],
      selectedIndex: state.captureMode == CaptureMode.photo ? 0 : 1,
      onChanged: (idx) => widget.controller.setCaptureMode(
        idx == 0 ? CaptureMode.photo : CaptureMode.video,
      ),
      colorway: colorway,
      lightX: lightX,
      lightY: lightY,
      compact: true,
      height: isShort ? 28 : 30,
      showTallyLed: true,
      tallyLedActive: state.isRecording,
      tallyLedColor: const Color(0xFFFF2D3A),
    );

    final actionIcons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _HardwareIconButton(
          icon: Icons.palette_outlined,
          tooltip: 'Colorway Studio',
          colorway: colorway,
          onTap: _openStudio,
        ),
        const SizedBox(width: 4),
        _HardwareIconButton(
          icon: Icons.calendar_view_month_rounded,
          tooltip: 'Activity Heatmap',
          colorway: colorway,
          onTap: _openActivity,
        ),
        const SizedBox(width: 4),
        _HardwareIconButton(
          icon: Icons.settings_outlined,
          tooltip: 'Settings',
          colorway: colorway,
          onTap: _openSettings,
        ),
      ],
    );

    final styleDialRow = Row(
      children: [
        Expanded(
          child: KnurledDial(
            axis: Axis.horizontal,
            height: isShort ? 34 : 38,
            colorway: colorway,
            lightX: lightX,
            lightY: lightY,
            label: 'STYLE',
            valueLabel: style.name.toUpperCase(),
            onStep: _stepStyle,
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () {
            widget.controller.audioHaptics.playSwitch(!_showStylePopover);
            setState(() => _showStylePopover = !_showStylePopover);
          },
          child: Container(
            height: isShort ? 34 : 38,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: colorway.bezelColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _showStylePopover
                    ? colorway.accentColor
                    : const Color(0x33FFFFFF),
                width: _showStylePopover ? 1.3 : 0.9,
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
                    boxShadow: [
                      BoxShadow(
                        color: style.pipColor.withValues(alpha: 0.7),
                        blurRadius: 5,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 104),
                  child: Text(
                    style.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFF5F6F8),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '${(state.styleIntensity * 100).round()}%',
                  style: TextStyle(
                    color: colorway.accentColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  _showStylePopover
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.tune_rounded,
                  size: 13,
                  color: const Color(0xFFB7BCC6),
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (isWide) {
      return Row(
        children: [
          Flexible(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: flashSwitch,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: 5, child: styleDialRow),
          const SizedBox(width: 8),
          Flexible(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  modeRocker,
                  const SizedBox(width: 6),
                  actionIcons,
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: flashSwitch,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: modeRocker,
              ),
            ),
            const SizedBox(width: 6),
            actionIcons,
          ],
        ),
        SizedBox(height: isShort ? 5 : 7),
        styleDialRow,
      ],
    );
  }

  Widget _buildStylePopover({
    required CameraColorway colorway,
    required FilmStyle style,
    required ShootingState state,
    required double maxHeight,
  }) {
    final ctrl = widget.controller;
    final dialList = ctrl.dialStyles.isNotEmpty ? ctrl.dialStyles : ctrl.styles;

    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xF5121418),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorway.accentColor.withValues(alpha: 0.7),
              width: 1.2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0xCC000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: style.pipColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        style.name,
                        style: const TextStyle(
                          color: Color(0xFFF6F7F9),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (style.subtitle.isNotEmpty)
                        Text(
                          style.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF98A0AD),
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${(state.styleIntensity * 100).round()}%',
                  style: TextStyle(
                    color: colorway.accentColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => setState(() => _showStylePopover = false),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: Color(0xFF98A0AD),
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: colorway.accentColor,
                inactiveTrackColor: const Color(0xFF282C34),
                thumbColor: colorway.accentColor,
                overlayColor: colorway.accentColor.withValues(alpha: 0.18),
              ),
              child: Slider(
                value: state.styleIntensity.clamp(0.0, 1.0),
                min: 0.0,
                max: 1.0,
                onChanged: ctrl.setStyleIntensity,
              ),
            ),
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: dialList.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final item = dialList[index];
                  final selected = item.id == style.id;
                  return GestureDetector(
                    onTap: () => ctrl.selectStyle(item.id),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colorway.accentColor.withValues(alpha: 0.2)
                            : const Color(0xFF1A1D24),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? colorway.accentColor
                              : const Color(0x28FFFFFF),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: item.pipColor,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            item.name,
                            style: TextStyle(
                              color: selected
                                  ? const Color(0xFFFFFFFF)
                                  : const Color(0xFFC5CBD4),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _openStylesManager,
              style: OutlinedButton.styleFrom(
                foregroundColor: colorway.accentColor,
                side: BorderSide(
                  color: colorway.accentColor.withValues(alpha: 0.5),
                ),
                padding: const EdgeInsets.symmetric(vertical: 9),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.layers_outlined, size: 16),
              label: const Text(
                'Styles Manager & Import .cube LUT',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildViewfinderBezel({
    required CameraColorway colorway,
    required ShootingState state,
    required CameraSettings settings,
    required FilmStyle style,
    required double lightX,
    required double lightY,
    required double rollDegrees,
    required double pitchDegrees,
  }) {
    final ctrl = widget.controller;
    final lens = ctrl.activeLens;
    final reviewEntry = ctrl.lastCapturedForReview;

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colorway.bezelColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x30FFFFFF), width: 1.0),
        boxShadow: const [
          BoxShadow(
            color: Color(0xAA000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: ColoredBox(
          color: const Color(0xFF07080A),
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
                    colorway: colorway,
                    isVisible: _focusRingVisible,
                    enableDragToSummon: false,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) {
                        if (_showStylePopover) {
                          setState(() => _showStylePopover = false);
                        }
                        final norm = Offset(
                          (details.localPosition.dx / vfW).clamp(0.0, 1.0),
                          (details.localPosition.dy / vfH).clamp(0.0, 1.0),
                        );
                        ctrl.tapToFocus(norm);
                      },
                      onDoubleTap: () => ctrl.toggleGridOverlay(),
                      onScaleStart: (details) {
                        _pinchStartZoom = state.digitalZoom;
                        _isFocusDragging = false;
                        _hasTriggeredFocusDrag = false;
                        _didPinchZoom = false;
                        _twoFingerScaleStart = details.pointerCount >= 2;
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
                        if (!_isFocusDragging &&
                            (dx.abs() > 1.2 || dy.abs() > 1.2)) {
                          _isFocusDragging = true;
                          _hasTriggeredFocusDrag = true;
                          _focusRingHideTimer?.cancel();
                          setState(() => _focusRingVisible = true);
                        }
                        if (_isFocusDragging) {
                          final span = math.max(
                            160.0,
                            math.min(vfW, vfH) * 0.72,
                          );
                          final delta = dx.abs() >= dy.abs() ? dx : -dy;
                          final next = (ctrl.state.focusNormalized +
                                  delta / span)
                              .clamp(0.0, 1.0);
                          ctrl.setManualFocus(next);
                        }
                      },
                      onScaleEnd: (_) {
                        if (_hasTriggeredFocusDrag) {
                          _isFocusDragging = false;
                          _scheduleFocusRingHide();
                        } else if (_twoFingerScaleStart && !_didPinchZoom) {
                          ctrl.toggleGridOverlay();
                        }
                        _twoFingerScaleStart = false;
                        _didPinchZoom = false;
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          LiveCameraShaderPreview(
                            textureId: ctrl.nativeTextureId,
                            syntheticImage: ctrl.syntheticFrame,
                            style: style,
                            styleIntensity: state.styleIntensity,
                            exposure: state.evBias,
                            hdrMode: settings.hdrMode,
                            kelvin: state.kelvin,
                            wbAuto: state.wbAuto,
                            tint: state.tint,
                            peakingEnabled: settings.focusPeakingEnabled,
                            peakingColor: Color(settings.peakingColorHex),
                            zebraEnabled: settings.zebraEnabled,
                            zebraHigh: settings.zebraHighlightThreshold,
                            zebraLow: settings.zebraShadowThreshold,
                            mirrorHorizontally:
                                lens.facing == 'front' &&
                                settings.mirrorFrontCamera,
                            digitalZoom: state.digitalZoom,
                            previewWidth: ctrl.previewWidth,
                            previewHeight: ctrl.previewHeight,
                            fit: BoxFit.cover,
                            placeholder: _SensorPlaceholder(
                              lens: lens,
                              style: style,
                              accent: colorway.accentColor,
                            ),
                          ),
                          ViewfinderOverlays(
                            gridType: settings.gridType,
                            showHorizonLevel: settings.showHorizonLevel,
                            rollDegrees: rollDegrees,
                            pitchDegrees: pitchDegrees,
                            aspectRatio: settings.aspectRatio,
                            focusReticleNormalized: ctrl.focusPointNormalized,
                            focusTriggerId: ctrl.focusPulseId,
                            focusLocked: !state.focusAuto,
                            countdownRemaining: state.countdownRemaining,
                            burstCount: state.burstCount,
                            isRecording: state.isRecording,
                            recordingDurationMs: state.recordingDurationMs,
                            audioPeakLevel: state.audioPeakLevel,
                            recordAudio: settings.videoRecordAudio,
                            accentColor: colorway.accentColor,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Quick translucent control pill bar inside viewfinder
                  if (reviewEntry == null && vfH >= 90)
                    Positioned(
                      top: state.isRecording ? 44 : 8,
                      left: 8,
                      right: 8,
                      child: _buildViewfinderPillBar(
                        colorway: colorway,
                        state: state,
                        settings: settings,
                      ),
                    ),

                  // Digital zoom pill badge when zoomed > 1.0x
                  if (state.digitalZoom > 1.05 &&
                      reviewEntry == null &&
                      vfH >= 140)
                    Positioned(
                      bottom: 10,
                      left: 10,
                      child: GestureDetector(
                        onTap: () => ctrl.setDigitalZoom(1.0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xBB0A0B0E),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: colorway.accentColor.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Text(
                            '${state.digitalZoom.toStringAsFixed(1)}×',
                            style: TextStyle(
                              color: colorway.accentColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Post-capture Photo Review Overlay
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
      ),
    );
  }

  Widget _buildViewfinderPillBar({
    required CameraColorway colorway,
    required ShootingState state,
    required CameraSettings settings,
  }) {
    final ctrl = widget.controller;
    final accent = colorway.accentColor;

    final pipelineShort = switch (settings.pipeline) {
      ProcessingPipeline.superRaw => 'NAT',
      ProcessingPipeline.proRaw => 'PRO',
      ProcessingPipeline.basic => 'STD',
    };

    final hdrLabel = settings.hdrMode == HdrMode.off
        ? 'HDR OFF'
        : 'HDR ${settings.hdrMode.label.toUpperCase()}';

    return Wrap(
      spacing: 5,
      runSpacing: 5,
      alignment: WrapAlignment.start,
      children: [
        _VfPill(
          label: pipelineShort,
          active: settings.pipeline == ProcessingPipeline.superRaw,
          accent: accent,
          onTap: _cyclePipeline,
        ),
        _VfPill(
          label: 'RAW',
          active: settings.saveRawCopy,
          accent: const Color(0xFF5AC8FA),
          onTap: () {
            ctrl.audioHaptics.playSwitch(!settings.saveRawCopy);
            ctrl.updateSettings(
              settings.copyWith(saveRawCopy: !settings.saveRawCopy),
            );
          },
        ),
        _VfPill(
          label: hdrLabel,
          active: settings.hdrMode != HdrMode.off,
          accent: accent,
          onTap: _cycleHdr,
        ),
        _VfPill(
          label: settings.aspectRatio.label,
          active: settings.aspectRatio != CaptureAspectRatio.ratio4x3,
          accent: accent,
          onTap: _cycleAspectRatio,
        ),
        _VfPill(
          label: '⏱ ${state.timerMode.label}',
          active: state.timerMode != TimerMode.off,
          accent: accent,
          onTap: ctrl.cycleTimerMode,
        ),
        _VfPill(
          label: state.bracketMode == BracketMode.off
              ? 'AEB'
              : state.bracketMode.label,
          active: state.bracketMode != BracketMode.off,
          accent: accent,
          onTap: ctrl.cycleBracketMode,
        ),
        _VfPill(
          label: 'MACRO',
          active: state.macroEnabled,
          accent: const Color(0xFFFFD60A),
          onTap: ctrl.toggleMacro,
        ),
        _VfPill(
          label: 'PEAK',
          active: settings.focusPeakingEnabled,
          accent: Color(settings.peakingColorHex),
          onTap: () {
            ctrl.audioHaptics.playSwitch(!settings.focusPeakingEnabled);
            ctrl.updateSettings(
              settings.copyWith(
                focusPeakingEnabled: !settings.focusPeakingEnabled,
              ),
            );
          },
        ),
        _VfPill(
          label: 'ZEBRA',
          active: settings.zebraEnabled,
          accent: const Color(0xFFFF453A),
          onTap: () {
            ctrl.audioHaptics.playSwitch(!settings.zebraEnabled);
            ctrl.updateSettings(
              settings.copyWith(zebraEnabled: !settings.zebraEnabled),
            );
          },
        ),
        if (state.captureMode == CaptureMode.video) ...[
          _VfPill(
            label: settings.video4k ? '4K' : '1080p',
            active: settings.video4k,
            accent: const Color(0xFFFF2D3A),
            onTap: () {
              ctrl.audioHaptics.playSwitch(!settings.video4k);
              ctrl.updateSettings(
                settings.copyWith(video4k: !settings.video4k),
              );
            },
          ),
          _VfPill(
            label: '${settings.videoFps}p',
            active: true,
            accent: const Color(0xFFFF2D3A),
            onTap: _cycleVideoFps,
          ),
        ],
      ],
    );
  }

  Widget _buildOledTelemetryStrip({
    required CameraColorway colorway,
    required ShootingState state,
    required CameraSettings settings,
    required bool isShort,
  }) {
    final ctrl = widget.controller;
    final accent = colorway.accentColor;

    final isAuto = state.exposureMode == ExposureMode.auto;
    final isTv = state.exposureMode == ExposureMode.shutterPriority;
    final isSv = state.exposureMode == ExposureMode.isoPriority;

    final shutterDisplay = state.shutterFormatted;
    final isoValue = (isAuto || isTv) ? state.liveIso : state.iso;

    final pills = <Widget>[];
    if (isAuto) {
      pills.add(
        _OledParamPill(
          label: 'EV',
          value:
              '${state.evBias >= 0 ? '+' : ''}${state.evBias.toStringAsFixed(1)}',
          selected: state.activeDialParam == ActiveDialParam.ev,
          accent: accent,
          onTap: () => ctrl.setActiveDialParam(ActiveDialParam.ev),
        ),
      );
      pills.add(const SizedBox(width: 5));
      pills.add(
        _OledParamPill(
          label: 'SHUTTER',
          value: shutterDisplay,
          isAuto: true,
          selected: state.activeDialParam == ActiveDialParam.shutter,
          accent: accent,
          onTap: () => ctrl.setActiveDialParam(ActiveDialParam.shutter),
        ),
      );
      pills.add(const SizedBox(width: 5));
      pills.add(
        _OledParamPill(
          label: 'ISO',
          value: '$isoValue',
          isAuto: true,
          selected: state.activeDialParam == ActiveDialParam.iso,
          accent: accent,
          onTap: () => ctrl.setActiveDialParam(ActiveDialParam.iso),
        ),
      );
    } else {
      pills.add(
        _OledParamPill(
          label: 'SHUTTER',
          value: shutterDisplay,
          isAuto: isSv,
          selected: state.activeDialParam == ActiveDialParam.shutter,
          accent: accent,
          onTap: () => ctrl.setActiveDialParam(ActiveDialParam.shutter),
        ),
      );
      pills.add(const SizedBox(width: 5));
      pills.add(
        _OledParamPill(
          label: 'ISO',
          value: '$isoValue',
          isAuto: isTv,
          selected: state.activeDialParam == ActiveDialParam.iso,
          accent: accent,
          onTap: () => ctrl.setActiveDialParam(ActiveDialParam.iso),
        ),
      );
    }

    pills.addAll([
      const SizedBox(width: 5),
      _OledParamPill(
        label: 'WB',
        value: state.wbAuto ? 'AUTO' : '${state.kelvin}K',
        isAuto: state.wbAuto,
        selected: state.activeDialParam == ActiveDialParam.wb,
        accent: accent,
        onTap: () => ctrl.setActiveDialParam(ActiveDialParam.wb),
        onLongPress: () => ctrl.setWhiteBalance(auto: true),
      ),
      const SizedBox(width: 5),
      _OledParamPill(
        label: 'TINT',
        value:
            '${state.tint >= 0 ? '+' : ''}${(state.tint * 100).round()}',
        selected: state.activeDialParam == ActiveDialParam.tint,
        accent: accent,
        onTap: () => ctrl.setActiveDialParam(ActiveDialParam.tint),
      ),
    ]);

    return Container(
      height: isShort ? 48 : 54,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF07080B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x2EFFFFFF), width: 0.9),
      ),
      child: Row(
        children: [
          if (settings.showHistogram) ...[
            HistogramWidget(
              histogram: ctrl.histogram,
              width: isShort ? 84 : 98,
              height: isShort ? 38 : 44,
              colorway: colorway,
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(children: pills),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomHardwareDeck({
    required CameraColorway colorway,
    required ShootingState state,
    required double lightX,
    required double lightY,
    required bool isShort,
  }) {
    final ctrl = widget.controller;
    final lenses = ctrl.lenses;
    final activeLensIdx = math.max(
      0,
      lenses.indexWhere((l) => l.id == ctrl.activeLens.id),
    );

    final shutterSize = isShort ? 64.0 : 74.0;
    final dialHeight = isShort ? 78.0 : 90.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: TactileToggleSwitch(
                  labels: const ['A', 'M', 'Tv', 'Sv'],
                  selectedIndex: state.exposureMode.index,
                  onChanged: (idx) =>
                      ctrl.setExposureMode(ExposureMode.values[idx]),
                  colorway: colorway,
                  lightX: lightX,
                  lightY: lightY,
                  compact: true,
                  height: isShort ? 28 : 32,
                ),
              ),
              SizedBox(height: isShort ? 6 : 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FilmRollThumbnailWindow(
                      entriesCount: ctrl.filmRoll.length,
                      latestPath: ctrl.filmRoll.isNotEmpty
                          ? ctrl.filmRoll.first.renderedPath
                          : null,
                      colorway: colorway,
                      onTap: _openGallery,
                    ),
                    const SizedBox(width: 8),
                    LensCounterDial(
                      labels: lenses.map((l) => l.label).toList(),
                      subtitles: lenses.map((l) => '${l.equiv35mm}').toList(),
                      selectedIndex: activeLensIdx,
                      onSelected: (idx) => ctrl.switchLens(lenses[idx].id),
                      colorway: colorway,
                      lightX: lightX,
                      lightY: lightY,
                      width: 72,
                      height: isShort ? 40 : 44,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        TactileShutterButton(
          size: shutterSize,
          isVideoMode: state.captureMode == CaptureMode.video,
          isRecording: state.isRecording,
          isCapturing: state.isCapturing,
          burstCount: state.burstCount,
          colorway: colorway,
          lightX: lightX,
          lightY: lightY,
          onPressed: ctrl.capturePhotoOrToggleVideo,
          onLongPressStart: ctrl.startBurst,
          onLongPressEnd: ctrl.stopBurst,
        ),
        const SizedBox(width: 10),
        KnurledDial(
          axis: Axis.vertical,
          width: isShort ? 50 : 56,
          height: dialHeight,
          colorway: colorway,
          lightX: lightX,
          lightY: lightY,
          label: state.activeDialParam.label,
          valueLabel: _activeDialValueLabel(state),
          onStep: ctrl.stepActionDial,
        ),
      ],
    );
  }
}

class _HardwareIconButton extends StatelessWidget {
  const _HardwareIconButton({
    required this.icon,
    required this.tooltip,
    required this.colorway,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final CameraColorway colorway;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: colorway.bezelColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0x30FFFFFF), width: 0.9),
            boxShadow: const [
              BoxShadow(
                color: Color(0x88000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: Icon(
            icon,
            size: 15,
            color: const Color(0xFFEAECEF),
          ),
        ),
      ),
    );
  }
}

class _VfPill extends StatelessWidget {
  const _VfPill({
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.22)
              : const Color(0x9E0B0C0F),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active
                ? accent.withValues(alpha: 0.85)
                : const Color(0x30FFFFFF),
            width: 0.9,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: active ? accent : const Color(0xFFDDE1E8),
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

class _OledParamPill extends StatelessWidget {
  const _OledParamPill({
    required this.label,
    required this.value,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.isAuto = false,
    this.onLongPress,
  });

  final String label;
  final String value;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final bool isAuto;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.16)
              : const Color(0xFF101319),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? accent : const Color(0x26FFFFFF),
            width: selected ? 1.2 : 0.8,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? accent : const Color(0xFF8B929E),
                    fontSize: 8.0,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                if (isAuto) ...[
                  const SizedBox(width: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 0.5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF252A34),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: const Text(
                      'AUTO',
                      style: TextStyle(
                        color: Color(0xFF34C759),
                        fontSize: 6.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 1),
            Text(
              value,
              style: TextStyle(
                color: selected ? const Color(0xFFFFFFFF) : const Color(0xFFE4E7EE),
                fontSize: 11.0,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilmRollThumbnailWindow extends StatelessWidget {
  const _FilmRollThumbnailWindow({
    required this.entriesCount,
    required this.latestPath,
    required this.colorway,
    required this.onTap,
  });

  final int entriesCount;
  final String? latestPath;
  final CameraColorway colorway;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final provider =
        latestPath != null ? FileStore.instance.imageProviderForPath(latestPath!) : null;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 44,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: colorway.bezelColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 5,
              offset: Offset(0, 1.5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: const Color(0xFF121419),
                child: provider != null
                    ? Image(
                        image: provider,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.photo_library_outlined,
                          size: 18,
                          color: Color(0xFF8C93A0),
                        ),
                      )
                    : const Icon(
                        Icons.photo_library_outlined,
                        size: 18,
                        color: Color(0xFF8C93A0),
                      ),
              ),
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xCC0A0B0E),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: colorway.accentColor.withValues(alpha: 0.7),
                      width: 0.7,
                    ),
                  ),
                  child: Text(
                    '$entriesCount',
                    style: TextStyle(
                      color: colorway.accentColor,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w800,
                    ),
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

class _SensorPlaceholder extends StatelessWidget {
  const _SensorPlaceholder({
    required this.lens,
    required this.style,
    required this.accent,
  });

  final CameraLensInfo lens;
  final FilmStyle style;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF0A0B0E),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.camera_outlined,
              size: 30,
              color: accent.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 6),
            Text(
              '${lens.equiv35mm}mm • ${style.name}',
              style: const TextStyle(
                color: Color(0xFF8E95A3),
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
