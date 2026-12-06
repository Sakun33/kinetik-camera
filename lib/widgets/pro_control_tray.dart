import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/engine/camera_controller.dart';
import '../core/models/camera_settings.dart';
import '../core/models/shooting_state.dart';
import 'histogram_widget.dart';

/// Halide Mark III–inspired Pro Control Tray shown only when
/// [CameraSettings.proModeEnabled] is enabled.
class ProControlTray extends StatefulWidget {
  const ProControlTray({
    super.key,
    required this.controller,
    this.compact = false,
    this.onOpenStudio,
    this.onOpenActivity,
  });

  final KinetikCameraController controller;
  final bool compact;
  final VoidCallback? onOpenStudio;
  final VoidCallback? onOpenActivity;

  @override
  State<ProControlTray> createState() => _ProControlTrayState();
}

class _ProControlTrayState extends State<ProControlTray> {
  static const Color _goldAccent = Color(0xFFFFD60A);

  bool _focusScrubberActive = false;
  double _dragAccumPx = 0.0;
  double _tickOffsetPx = 0.0;

  void _cycleHdr() {
    final s = widget.controller.settings;
    const values = HdrMode.values;
    final next = values[(values.indexOf(s.hdrMode) + 1) % values.length];
    unawaited(widget.controller.audioHaptics.playSwitch(next != HdrMode.off));
    unawaited(widget.controller.updateSettings(s.copyWith(hdrMode: next)));
  }

  void _cycleAspectRatio() {
    final s = widget.controller.settings;
    const values = CaptureAspectRatio.values;
    final next = values[(values.indexOf(s.aspectRatio) + 1) % values.length];
    unawaited(widget.controller.audioHaptics.playDialTick());
    unawaited(widget.controller.updateSettings(s.copyWith(aspectRatio: next)));
  }

  void _cycleVideoFps() {
    final s = widget.controller.settings;
    const fpsOptions = [24, 30, 60];
    final idx = fpsOptions.indexOf(s.videoFps);
    final next = fpsOptions[(idx + 1) % fpsOptions.length];
    unawaited(widget.controller.audioHaptics.playDialTick());
    unawaited(widget.controller.updateSettings(s.copyWith(videoFps: next)));
  }

  void _selectExposureMode(ExposureMode mode) {
    setState(() => _focusScrubberActive = false);
    widget.controller.setExposureMode(mode);
  }

  void _selectDialParam(ActiveDialParam param) {
    setState(() => _focusScrubberActive = false);
    widget.controller.setActiveDialParam(param);
  }

  void _selectManualFocus() {
    final ctrl = widget.controller;
    setState(() => _focusScrubberActive = true);
    if (ctrl.state.focusAuto) {
      ctrl.setManualFocus(ctrl.state.focusNormalized);
    } else {
      unawaited(ctrl.audioHaptics.playDialTick());
    }
  }

  void _onScrubberDragStart(DragStartDetails details) {
    _dragAccumPx = 0.0;
  }

  void _onScrubberDragUpdate(DragUpdateDetails details) {
    final dx = details.delta.dx;
    if (dx == 0.0) return;

    setState(() {
      _tickOffsetPx += dx;
    });

    const stepPx = 10.0;
    _dragAccumPx += dx;
    final steps = (_dragAccumPx / stepPx).truncate();
    if (steps == 0) return;
    _dragAccumPx -= steps * stepPx;

    final ctrl = widget.controller;
    if (_focusScrubberActive) {
      final next = (ctrl.state.focusNormalized + steps * 0.025).clamp(0.0, 1.0);
      ctrl.setManualFocus(next);
      unawaited(ctrl.audioHaptics.playDialTick());
    } else {
      ctrl.stepActionDial(steps);
    }
  }

  void _onScrubberDragEnd(DragEndDetails details) {
    _dragAccumPx = 0.0;
  }

  String _formatShutterNs(int ns) {
    if (ns <= 0) return '1/120';
    if (ns >= 900000000) {
      return '${(ns / 1000000000.0).toStringAsFixed(1)}s';
    }
    final denom = (1000000000.0 / ns).round().clamp(2, 71000);
    return '1/$denom';
  }

  String _activeScrubberLabel(ShootingState state) {
    if (_focusScrubberActive) {
      return 'MF ${state.focusDistanceLabel}';
    }
    return switch (state.activeDialParam) {
      ActiveDialParam.ev =>
        'EV ${state.evBias >= 0 ? '+' : ''}${state.evBias.toStringAsFixed(1)}',
      ActiveDialParam.shutter => 'SHUTTER ${state.shutterFormatted}',
      ActiveDialParam.iso =>
        'ISO ${state.exposureMode == ExposureMode.auto || state.exposureMode == ExposureMode.shutterPriority ? state.liveIso : state.iso}',
      ActiveDialParam.wb =>
        state.wbAuto ? 'WB AUTO' : 'WB ${state.kelvin}K',
      ActiveDialParam.tint =>
        'TINT ${state.tint >= 0 ? '+' : ''}${(state.tint * 100).round()}',
    };
  }

  (String label, VoidCallback onTap, bool enabled) _resetAction(
    ShootingState state,
  ) {
    final ctrl = widget.controller;
    if (_focusScrubberActive) {
      return (
        'AF',
        () {
          setState(() => _focusScrubberActive = false);
          ctrl.tapToFocus(ctrl.focusPointNormalized ?? const Offset(0.5, 0.5));
        },
        !state.focusAuto,
      );
    }
    return switch (state.activeDialParam) {
      ActiveDialParam.wb => (
        'Auto',
        () => ctrl.setWhiteBalance(auto: true),
        !state.wbAuto,
      ),
      ActiveDialParam.tint => (
        'Reset',
        () => ctrl.setWhiteBalance(auto: state.wbAuto, tint: 0.0),
        state.tint.abs() > 0.01,
      ),
      ActiveDialParam.ev => (
        'Reset',
        () {
          final steps = (-state.evBias * 3.0).round();
          if (steps != 0) ctrl.stepActionDial(steps);
        },
        state.evBias.abs() > 0.05,
      ),
      ActiveDialParam.shutter || ActiveDialParam.iso => (
        'Auto',
        () => ctrl.setExposureMode(ExposureMode.auto),
        state.exposureMode != ExposureMode.auto,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final state = ctrl.state;
    final settings = ctrl.settings;
    final accent = ctrl.activeColorway.accentColor;
    final isVideo = state.captureMode == CaptureMode.video;
    final compact = widget.compact;

    final hdrLabel = settings.hdrMode == HdrMode.off
        ? 'HDR'
        : 'HDR ${settings.hdrMode.label}';
    final aebLabel = state.bracketMode == BracketMode.off
        ? 'AEB'
        : state.bracketMode.label;
    final timerLabel = state.timerMode == TimerMode.off
        ? 'Timer'
        : state.timerMode.label;

    final isAuto = state.exposureMode == ExposureMode.auto;
    final isTv = state.exposureMode == ExposureMode.shutterPriority;
    final isSv = state.exposureMode == ExposureMode.isoPriority;
    final showEv = isAuto || isTv || isSv;

    final (resetLabel, onResetTap, resetActive) = _resetAction(state);

    return Container(
      padding: EdgeInsets.fromLTRB(
        10,
        compact ? 7 : 9,
        10,
        compact ? 7 : 9,
      ),
      decoration: BoxDecoration(
        color: const Color(0xEB101114),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0x1AFFFFFF),
          width: 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Quick Pro Toggles
          SizedBox(
            height: compact ? 26 : 28,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                if (isVideo) ...[
                  _ProQuickPill(
                    label: settings.video4k ? '4K' : '1080p',
                    active: settings.video4k,
                    accent: const Color(0xFFFF453A),
                    onTap: () {
                      unawaited(ctrl.audioHaptics.playSwitch(!settings.video4k));
                      unawaited(
                        ctrl.updateSettings(
                          settings.copyWith(video4k: !settings.video4k),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                  _ProQuickPill(
                    label: '${settings.videoFps}p',
                    active: true,
                    accent: const Color(0xFFFF453A),
                    onTap: _cycleVideoFps,
                  ),
                  const SizedBox(width: 6),
                  _ProQuickPill(
                    label: 'Mic',
                    icon: settings.videoRecordAudio
                        ? Icons.mic_rounded
                        : Icons.mic_off_rounded,
                    active: settings.videoRecordAudio,
                    accent: _goldAccent,
                    onTap: () {
                      unawaited(
                        ctrl.audioHaptics.playSwitch(!settings.videoRecordAudio),
                      );
                      unawaited(
                        ctrl.updateSettings(
                          settings.copyWith(
                            videoRecordAudio: !settings.videoRecordAudio,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                _ProQuickPill(
                  label: 'RAW',
                  active: settings.saveRawCopy,
                  accent: const Color(0xFF5AC8FA),
                  onTap: () {
                    unawaited(ctrl.audioHaptics.playSwitch(!settings.saveRawCopy));
                    unawaited(
                      ctrl.updateSettings(
                        settings.copyWith(saveRawCopy: !settings.saveRawCopy),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: hdrLabel,
                  active: settings.hdrMode != HdrMode.off,
                  accent: _goldAccent,
                  onTap: _cycleHdr,
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: aebLabel,
                  active: state.bracketMode != BracketMode.off,
                  accent: _goldAccent,
                  onTap: ctrl.cycleBracketMode,
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: timerLabel,
                  icon: Icons.timer_outlined,
                  active: state.timerMode != TimerMode.off,
                  accent: _goldAccent,
                  onTap: ctrl.cycleTimerMode,
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: settings.aspectRatio.label,
                  active: settings.aspectRatio != CaptureAspectRatio.ratio4x3,
                  accent: _goldAccent,
                  onTap: _cycleAspectRatio,
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: 'Grid',
                  active: settings.gridType != GridOverlayType.none,
                  accent: _goldAccent,
                  onTap: () => unawaited(ctrl.toggleGridOverlay()),
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: 'Level',
                  active: settings.showHorizonLevel,
                  accent: _goldAccent,
                  onTap: () {
                    unawaited(
                      ctrl.audioHaptics.playSwitch(!settings.showHorizonLevel),
                    );
                    unawaited(
                      ctrl.updateSettings(
                        settings.copyWith(
                          showHorizonLevel: !settings.showHorizonLevel,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: 'Hist',
                  active: settings.showHistogram,
                  accent: _goldAccent,
                  onTap: () {
                    unawaited(
                      ctrl.audioHaptics.playSwitch(!settings.showHistogram),
                    );
                    unawaited(
                      ctrl.updateSettings(
                        settings.copyWith(showHistogram: !settings.showHistogram),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: 'Peak',
                  active: settings.focusPeakingEnabled,
                  accent: Color(settings.peakingColorHex),
                  onTap: () {
                    unawaited(
                      ctrl.audioHaptics.playSwitch(
                        !settings.focusPeakingEnabled,
                      ),
                    );
                    unawaited(
                      ctrl.updateSettings(
                        settings.copyWith(
                          focusPeakingEnabled: !settings.focusPeakingEnabled,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 6),
                _ProQuickPill(
                  label: 'Zebra',
                  active: settings.zebraEnabled,
                  accent: const Color(0xFFFF453A),
                  onTap: () {
                    unawaited(
                      ctrl.audioHaptics.playSwitch(!settings.zebraEnabled),
                    );
                    unawaited(
                      ctrl.updateSettings(
                        settings.copyWith(zebraEnabled: !settings.zebraEnabled),
                      ),
                    );
                  },
                ),
                if (widget.onOpenStudio != null) ...[
                  const SizedBox(width: 6),
                  _ProQuickPill(
                    label: 'Look',
                    icon: Icons.palette_outlined,
                    active: false,
                    accent: accent,
                    onTap: widget.onOpenStudio!,
                  ),
                ],
                if (widget.onOpenActivity != null) ...[
                  const SizedBox(width: 6),
                  _ProQuickPill(
                    label: 'Activity',
                    icon: Icons.bar_chart_rounded,
                    active: false,
                    accent: accent,
                    onTap: widget.onOpenActivity!,
                  ),
                ],
              ],
            ),
          ),

          SizedBox(height: compact ? 6 : 8),

          // Row 2a: Exposure Mode Segmented Pills + Mini Histogram
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1C22),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x18FFFFFF)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ModeSegment(
                            key: const Key('pro_mode_auto'),
                            label: 'AUTO',
                            selected: state.exposureMode == ExposureMode.auto,
                            onTap: () => _selectExposureMode(ExposureMode.auto),
                          ),
                          _ModeSegment(
                            key: const Key('pro_mode_manual'),
                            label: 'M',
                            selected: state.exposureMode == ExposureMode.manual,
                            onTap: () => _selectExposureMode(ExposureMode.manual),
                          ),
                          _ModeSegment(
                            key: const Key('pro_mode_tv'),
                            label: 'Tv',
                            selected:
                                state.exposureMode == ExposureMode.shutterPriority,
                            onTap: () => _selectExposureMode(
                              ExposureMode.shutterPriority,
                            ),
                          ),
                          _ModeSegment(
                            key: const Key('pro_mode_sv'),
                            label: 'Sv',
                            selected:
                                state.exposureMode == ExposureMode.isoPriority,
                            onTap: () =>
                                _selectExposureMode(ExposureMode.isoPriority),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (settings.showHistogram) ...[
                const SizedBox(width: 8),
                ValueListenableBuilder<LiveTelemetrySnapshot>(
                  valueListenable: ctrl.telemetryNotifier,
                  builder: (context, telemetry, _) => HistogramWidget(
                    histogram: telemetry.histogram,
                    width: compact ? 72 : 84,
                    height: compact ? 24 : 28,
                    colorway: ctrl.activeColorway,
                  ),
                ),
              ],
            ],
          ),

          SizedBox(height: compact ? 5 : 7),

          // Row 2b: Tappable Telemetry Readout Pills
          SizedBox(
            height: compact ? 38 : 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                if (showEv) ...[
                  _TelemetryPill(
                    label: 'EV',
                    value:
                        '${state.evBias >= 0 ? '+' : ''}${state.evBias.toStringAsFixed(1)}',
                    selected: !_focusScrubberActive &&
                        state.activeDialParam == ActiveDialParam.ev,
                    onTap: () => _selectDialParam(ActiveDialParam.ev),
                  ),
                  const SizedBox(width: 6),
                ],
                ValueListenableBuilder<LiveTelemetrySnapshot>(
                  valueListenable: ctrl.telemetryNotifier,
                  builder: (context, telemetry, _) {
                    final shutterDisplay = isAuto
                        ? _formatShutterNs(telemetry.liveShutterNs)
                        : state.shutterFormatted;
                    final isoDisplay =
                        (isAuto || isTv) ? telemetry.liveIso : state.iso;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _TelemetryPill(
                          label: 'SHUTTER',
                          value: shutterDisplay,
                          isAuto: isAuto || isSv,
                          selected: !_focusScrubberActive &&
                              state.activeDialParam == ActiveDialParam.shutter,
                          onTap: () => _selectDialParam(ActiveDialParam.shutter),
                        ),
                        const SizedBox(width: 6),
                        _TelemetryPill(
                          label: 'ISO',
                          value: '$isoDisplay',
                          isAuto: isAuto || isTv,
                          selected: !_focusScrubberActive &&
                              state.activeDialParam == ActiveDialParam.iso,
                          onTap: () => _selectDialParam(ActiveDialParam.iso),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(width: 6),
                _TelemetryPill(
                  label: 'WB',
                  value: state.wbAuto ? 'AUTO' : '${state.kelvin}K',
                  isAuto: state.wbAuto,
                  selected: !_focusScrubberActive &&
                      state.activeDialParam == ActiveDialParam.wb,
                  onTap: () => _selectDialParam(ActiveDialParam.wb),
                ),
                const SizedBox(width: 6),
                _TelemetryPill(
                  label: 'TINT',
                  value:
                      '${state.tint >= 0 ? '+' : ''}${(state.tint * 100).round()}',
                  selected: !_focusScrubberActive &&
                      state.activeDialParam == ActiveDialParam.tint,
                  onTap: () => _selectDialParam(ActiveDialParam.tint),
                ),
                const SizedBox(width: 6),
                _TelemetryPill(
                  label: 'MF',
                  value: state.focusDistanceLabel,
                  isAuto: state.focusAuto,
                  selected: _focusScrubberActive,
                  onTap: _selectManualFocus,
                ),
              ],
            ),
          ),

          SizedBox(height: compact ? 5 : 7),

          // Row 3: Halide-style Horizontal Tick-Ruler Scrubber + Auto/Reset pill
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const Key('pro_scrubber_ruler'),
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _onScrubberDragStart,
                  onHorizontalDragUpdate: _onScrubberDragUpdate,
                  onHorizontalDragEnd: _onScrubberDragEnd,
                  child: Container(
                    height: compact ? 30 : 34,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0B0E),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0x1CFFFFFF)),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: _TickRulerPainter(
                              offsetPx: _tickOffsetPx,
                              needleColor: _goldAccent,
                            ),
                          ),
                          Positioned(
                            left: 8,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xD9101114),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _activeScrubberLabel(state),
                                  style: const TextStyle(
                                    color: _goldAccent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onResetTap,
                child: Container(
                  height: compact ? 30 : 34,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: resetActive
                        ? const Color(0x28FFD60A)
                        : const Color(0xFF1A1C22),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: resetActive
                          ? const Color(0x88FFD60A)
                          : const Color(0x1CFFFFFF),
                    ),
                  ),
                  child: Text(
                    resetLabel,
                    style: TextStyle(
                      color: resetActive
                          ? _goldAccent
                          : const Color(0xFF9EA4B0),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProQuickPill extends StatelessWidget {
  const _ProQuickPill({
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: 0.2)
              : const Color(0xFF1A1C22),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? accent.withValues(alpha: 0.85)
                : const Color(0x1EFFFFFF),
            width: 0.9,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 12,
                color: active ? accent : const Color(0xFFD1D5DB),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                color: active ? accent : const Color(0xFFE5E5EA),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFD60A) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF000000) : const Color(0xFFB4BAC5),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
          ),
        ),
      ),
    );
  }
}

class _TelemetryPill extends StatelessWidget {
  const _TelemetryPill({
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
    this.isAuto = false,
  });

  final String label;
  final String value;
  final bool selected;
  final VoidCallback onTap;
  final bool isAuto;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0x24FFD60A)
              : const Color(0xFF181A20),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? const Color(0xFFFFD60A)
                : const Color(0x1EFFFFFF),
            width: selected ? 1.2 : 0.9,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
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
                      color: selected
                          ? const Color(0xFFFFD60A)
                          : const Color(0xFF8E8E93),
                      fontSize: 8.0,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  if (isAuto) ...[
                    const SizedBox(width: 3),
                    const Text(
                      'A',
                      style: TextStyle(
                        color: Color(0xFF34C759),
                        fontSize: 7.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                value,
                style: TextStyle(
                  color: selected
                      ? const Color(0xFFFFFFFF)
                      : const Color(0xFFF5F5F7),
                  fontSize: 11.0,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TickRulerPainter extends CustomPainter {
  const _TickRulerPainter({
    required this.offsetPx,
    required this.needleColor,
  });

  final double offsetPx;
  final Color needleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width * 0.5;
    final bottomY = size.height;
    const spacing = 8.0;
    final shift = offsetPx % (spacing * 5);

    final minorPaint = Paint()
      ..color = const Color(0x40FFFFFF)
      ..strokeWidth = 1.0;
    final majorPaint = Paint()
      ..color = const Color(0x88FFFFFF)
      ..strokeWidth = 1.3;

    final startIdx = ((-centerX - shift) / spacing).floor() - 1;
    final endIdx = ((size.width - centerX - shift) / spacing).ceil() + 1;

    for (var i = startIdx; i <= endIdx; i++) {
      final x = centerX + i * spacing + shift;
      if (x < 0 || x > size.width) continue;
      final isMajor = i % 5 == 0;
      final tickH = isMajor ? size.height * 0.48 : size.height * 0.28;
      canvas.drawLine(
        Offset(x, bottomY - tickH),
        Offset(x, bottomY - 2),
        isMajor ? majorPaint : minorPaint,
      );
    }

    // Center golden needle
    final needlePaint = Paint()
      ..color = needleColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(centerX, 3),
      Offset(centerX, size.height - 2),
      needlePaint,
    );

    final dotRadius = math.min(2.6, size.height * 0.1);
    canvas.drawCircle(
      Offset(centerX, 4),
      dotRadius,
      Paint()..color = needleColor,
    );
  }

  @override
  bool shouldRepaint(covariant _TickRulerPainter oldDelegate) {
    return oldDelegate.offsetPx != offsetPx ||
        oldDelegate.needleColor != needleColor;
  }
}
