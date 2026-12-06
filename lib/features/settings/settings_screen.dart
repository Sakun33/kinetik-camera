import 'package:material_ui/material_ui.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/models/camera_settings.dart';
import '../activity/activity_heatmap_screen.dart';
import '../studio/colorway_studio_screen.dart';
import '../styles/styles_manager_screen.dart';

/// Tactile grouped settings screen covering Studio Shortcuts, Capture,
/// Pro Video, Controls & Feel (including Respect Hardware Mute Switch),
/// Composition & Aids, and Zero-Telemetry Privacy / Onboarding Replay.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  static const List<int> _peakingColors = [
    0xFFFFD60A, // Amber Yellow
    0xFFFF3B30, // Crimson Red
    0xFF38BDF8, // Cyber Cyan
    0xFF34C759, // Emerald
    0xFFFFFFFF, // Pure White
  ];

  static const List<(int, String)> _reviewDurations = [
    (0, 'Off'),
    (1, '1s'),
    (2, '2s'),
    (3, '3s'),
    (5, '5s'),
    (-1, 'Hold'),
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.settings;
        final colorway = controller.activeColorway;
        final accent = colorway.accentColor;
        final totalShots = controller.activityCounts.values
            .fold<int>(0, (sum, count) => sum + count);

        void update(CameraSettings next) {
          controller.updateSettings(next);
        }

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
                  'KINETIK SETTINGS',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  'Capture Pipeline, Acoustics & Viewfinder Aids',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ],
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
            children: [
              // 1. Studio Shortcuts
              const _SettingsGroupHeader(title: 'STUDIO SHORTCUTS'),
              const SizedBox(height: 8),
              _ShortcutCard(
                icon: Icons.palette_outlined,
                title: 'Colorway Studio',
                subtitle:
                    '${colorway.name} · ${colorway.material.label} · ${s.stickerIds.length} stickers',
                accentColor: accent,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ColorwayStudioScreen(controller: controller),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              _ShortcutCard(
                icon: Icons.movie_filter_outlined,
                title: 'Film Styles & .cube LUTs',
                subtitle:
                    'Active: ${controller.activeStyle.name} · ${controller.dialStyles.length} on dial',
                accentColor: accent,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          StylesManagerScreen(controller: controller),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              _ShortcutCard(
                icon: Icons.grid_on_rounded,
                title: 'Shooting Log & Activity Heatmap',
                subtitle:
                    '$totalShots shots logged across ${controller.activityCounts.length} active days',
                accentColor: accent,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ActivityHeatmapScreen(controller: controller),
                    ),
                  );
                },
              ),
              const SizedBox(height: 22),

              // 2. Capture
              const _SettingsGroupHeader(title: 'CAPTURE'),
              const SizedBox(height: 8),
              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<ProcessingPipeline>(
                    title: 'Processing Pipeline',
                    subtitle: s.pipeline.description,
                    options: ProcessingPipeline.values,
                    selected: s.pipeline,
                    labelOf: (p) => p.label,
                    accentColor: accent,
                    onSelected: (p) => update(s.copyWith(pipeline: p)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Save RAW (.DNG) Copy',
                    subtitle:
                        'Capture sensor DNG negative alongside graded JPEG when lens supports RAW',
                    value: s.saveRawCopy,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(saveRawCopy: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Max Sensor Resolution',
                    subtitle: 'Use full native sensor dimensions for stills',
                    value: s.maxResolution,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(maxResolution: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<HdrMode>(
                    title: 'Default HDR Mode',
                    subtitle:
                        'Highlight recovery & shadow latitude (${s.hdrMode.label})',
                    options: HdrMode.values,
                    selected: s.hdrMode,
                    labelOf: (m) => m.label,
                    accentColor: accent,
                    onSelected: (m) => update(s.copyWith(hdrMode: m)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<CaptureAspectRatio>(
                    title: 'Default Aspect Ratio',
                    subtitle:
                        'Live viewfinder crop frame & 1:1 rendered export ratio',
                    options: CaptureAspectRatio.values,
                    selected: s.aspectRatio,
                    labelOf: (r) => r.label,
                    accentColor: accent,
                    onSelected: (r) => update(s.copyWith(aspectRatio: r)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Save to System "Kinetik" Album',
                    subtitle:
                        'Automatically export captured photos and videos to device gallery',
                    value: s.saveToAlbum,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(saveToAlbum: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Mirror Front Camera',
                    subtitle: 'Flip front-facing selfies horizontally on save',
                    value: s.mirrorFrontCamera,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(mirrorFrontCamera: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Geotag EXIF Location',
                    subtitle:
                        'Embed GPS coordinates in saved photo EXIF metadata',
                    value: s.geotagPhotos,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(geotagPhotos: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Embed Film Recipe EXIF Tag',
                    subtitle:
                        'Store active Style, EV, and Grain recipe in JPEG EXIF UserComment',
                    value: s.embedExifRecipe,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(embedExifRecipe: v)),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 3. Pro Video
              const _SettingsGroupHeader(title: 'PRO VIDEO'),
              const SizedBox(height: 8),
              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<bool>(
                    title: 'Default Video Resolution',
                    subtitle: s.video4k
                        ? '4K UHD (3840 × 2160)'
                        : '1080p Full HD (1920 × 1080)',
                    options: const [true, false],
                    selected: s.video4k,
                    labelOf: (is4k) => is4k ? '4K UHD' : '1080p HD',
                    accentColor: accent,
                    onSelected: (v) => update(s.copyWith(video4k: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<int>(
                    title: 'Video Frame Rate',
                    subtitle:
                        '24 fps cinema cadence, 30 fps standard, or 60 fps smooth motion',
                    options: const [24, 30, 60],
                    selected: s.videoFps,
                    labelOf: (fps) => '$fps fps',
                    accentColor: accent,
                    onSelected: (fps) => update(s.copyWith(videoFps: fps)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Record Microphone Audio',
                    subtitle: 'Capture stereo audio + live viewfinder peak meter',
                    value: s.videoRecordAudio,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(videoRecordAudio: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Video Stabilization',
                    subtitle: 'Enable optical/cinematic sensor stabilization',
                    value: s.videoStabilization,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(videoStabilization: v)),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 4. Controls & Feel
              const _SettingsGroupHeader(title: 'CONTROLS & FEEL'),
              const SizedBox(height: 8),

              // Prominent Respect Hardware Mute Switch feature card
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF171A22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.55),
                    width: 1.3,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.volume_off_rounded,
                        color: accent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text(
                                'Respect Hardware Mute Switch',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF9FAFB),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'STEALTH SAFE',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Automatically silences shutter, knurled dial ticks, and focus clicks whenever your device silent/ringer switch is muted.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFB4BCC8),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      value: s.respectHardwareMute,
                      activeTrackColor: accent,
                      onChanged: (v) =>
                          update(s.copyWith(respectHardwareMute: v)),
                    ),
                  ],
                ),
              ),

              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<(int, String)>(
                    title: 'Photo Review Duration',
                    subtitle:
                        'Show darkroom quick-review card immediately after capture',
                    options: _reviewDurations,
                    selected: _reviewDurations.firstWhere(
                      (item) => item.$1 == s.photoReviewSeconds,
                      orElse: () => _reviewDurations[2],
                    ),
                    labelOf: (item) => item.$2,
                    accentColor: accent,
                    onSelected: (item) =>
                        update(s.copyWith(photoReviewSeconds: item.$1)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Preserve Settings Across Launches',
                    subtitle:
                        'Restore last Style, Colorway, and camera controls on startup',
                    value: s.preserveSettingsAcrossLaunch,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(preserveSettingsAcrossLaunch: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Volume Button Shutter',
                    subtitle:
                        'Press physical volume keys to release shutter or toggle recording',
                    value: s.volumeButtonShutter,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(volumeButtonShutter: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Keep Screen Awake',
                    subtitle:
                        'Prevent display sleep while viewfinder is open',
                    value: s.keepScreenAwake,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(keepScreenAwake: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Mechanical Camera Sounds',
                    subtitle:
                        'Play authentic acoustic shutter, dial detent, and lens clunk audio',
                    value: s.soundsEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(soundsEnabled: v)),
                  ),
                  const _GroupDivider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Acoustic Sound Volume',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFF3F4F6),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${(s.soundVolume * 100).round()}%',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          value: s.soundVolume.clamp(0.0, 1.0),
                          min: 0.0,
                          max: 1.0,
                          activeColor: accent,
                          inactiveColor: const Color(0xFF282C36),
                          onChanged: s.soundsEnabled
                              ? (v) => update(s.copyWith(soundVolume: v))
                              : null,
                        ),
                      ],
                    ),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<SoundPack>(
                    title: 'Mechanical Sound Pack',
                    subtitle: 'Acoustic character for shutter and dial ticks',
                    options: SoundPack.values,
                    selected: s.soundPack,
                    labelOf: (pack) => pack.label,
                    accentColor: accent,
                    onSelected: (pack) => update(s.copyWith(soundPack: pack)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Tactile Haptic Feedback',
                    subtitle:
                        'Micro-detent vibrations on dials, switches, and focus ring',
                    value: s.hapticsEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(hapticsEnabled: v)),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 5. Composition & Aids
              const _SettingsGroupHeader(title: 'COMPOSITION & AIDS'),
              const SizedBox(height: 8),
              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<GridOverlayType>(
                    title: 'Grid Overlay',
                    subtitle: 'Framing guide inside the optical viewfinder',
                    options: GridOverlayType.values,
                    selected: s.gridType,
                    labelOf: (g) => g.label,
                    accentColor: accent,
                    onSelected: (g) => update(s.copyWith(gridType: g)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Dual-Axis Horizon Level',
                    subtitle:
                        'Pitch & roll indicator snapping emerald within ±1°',
                    value: s.showHorizonLevel,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showHorizonLevel: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Live RGB + Luma Histogram',
                    subtitle:
                        'Recessed OLED telemetry display with highlight/shadow clip LEDs',
                    value: s.showHistogram,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showHistogram: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Focus Peaking',
                    subtitle:
                        'Highlight sharp in-focus edges via Sobel GPU pass',
                    value: s.focusPeakingEnabled,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(focusPeakingEnabled: v)),
                  ),
                  if (s.focusPeakingEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          const Text(
                            'Peaking Color',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF9CA3AF),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final hex in _peakingColors)
                                GestureDetector(
                                  onTap: () => update(
                                      s.copyWith(peakingColorHex: hex)),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: Color(hex),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: s.peakingColorHex == hex
                                            ? Colors.white
                                            : Colors.white
                                                .withValues(alpha: 0.25),
                                        width: s.peakingColorHex == hex
                                            ? 2.4
                                            : 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Exposure Zebra Stripes',
                    subtitle:
                        'Diagonal clipping warnings on blown highlights & crushed shadows',
                    value: s.zebraEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(zebraEnabled: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Focus Magnifier Loupe',
                    subtitle:
                        '2.5× optical inspection loupe while dragging manual focus ring',
                    value: s.showMagnifierLoupe,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showMagnifierLoupe: v)),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // 6. About & Privacy
              const _SettingsGroupHeader(title: 'ABOUT & PRIVACY'),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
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
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          color: accent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            '100% On-Device — Zero Cloud, Zero Ads, Zero Tracking',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF9FAFB),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Kinetik Camera processes every frame, 3D LUT, DNG negative, and EXIF film recipe locally on your hardware. No telemetry, no analytics SDKs, and no cloud uploads leave your device.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await controller.resetOnboarding();
                          if (context.mounted) {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFF3F4F6),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('Replay Onboarding Tour'),
                      ),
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

class _SettingsGroupHeader extends StatelessWidget {
  const _SettingsGroupHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.4,
          color: Color(0xFF9CA3AF),
        ),
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF15171D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      color: Colors.white.withValues(alpha: 0.06),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF15171D),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: accentColor, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF9FAFB),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF6B7280),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToggleTile extends StatelessWidget {
  const _ToggleTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.accentColor,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final Color accentColor;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFF3F4F6),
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
              ),
            ),
            const SizedBox(width: 10),
            Switch.adaptive(
              value: value,
              activeTrackColor: accentColor,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class _ChipSelectorRow<T> extends StatelessWidget {
  const _ChipSelectorRow({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.accentColor,
    required this.onSelected,
  });

  final String title;
  final String subtitle;
  final List<T> options;
  final T selected;
  final String Function(T) labelOf;
  final Color accentColor;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFFF3F4F6),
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
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                ChoiceChip(
                  selected: option == selected,
                  selectedColor: accentColor.withValues(alpha: 0.24),
                  label: Text(labelOf(option)),
                  onSelected: (_) => onSelected(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
