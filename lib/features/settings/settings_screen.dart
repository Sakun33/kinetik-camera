import 'package:material_ui/material_ui.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/models/camera_settings.dart';
import '../activity/activity_heatmap_screen.dart';
import '../studio/colorway_studio_screen.dart';
import '../styles/styles_manager_screen.dart';

/// Clean Apple iOS grouped dark-mode settings screen covering Camera Mode,
/// Composition & Pro Aids, Photo Quality, Video, Sounds & Haptics,
/// Creative Tools, and On-Device Privacy.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
  });

  final KinetikCameraController controller;

  static const List<int> _peakingColors = [
    0xFFFFD60A,
    0xFFFF3B30,
    0xFF38BDF8,
    0xFF34C759,
    0xFFFFFFFF,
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
          backgroundColor: const Color(0xFF000000),
          appBar: AppBar(
            backgroundColor: const Color(0xFF000000),
            foregroundColor: const Color(0xFFFFFFFF),
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            title: const Text(
              'Settings',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              // 1. CAMERA MODE
              const _SettingsGroupHeader(title: 'CAMERA MODE'),
              _SettingsGroupCard(
                children: [
                  _ToggleTile(
                    title: 'Pro Mode',
                    subtitle:
                        'Show manual shutter, ISO, RAW, and histogram controls',
                    value: s.proModeEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(proModeEnabled: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Show Filter Strip',
                    subtitle:
                        'Display live film preset thumbnails above the shutter',
                    value: s.showFiltersStrip,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showFiltersStrip: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<(int, String)>(
                    title: 'Quick Photo Review',
                    subtitle: 'Show a brief preview immediately after shooting',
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
                ],
              ),
              const SizedBox(height: 24),

              // 2. COMPOSITION & PRO AIDS
              const _SettingsGroupHeader(title: 'COMPOSITION & PRO AIDS'),
              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<GridOverlayType>(
                    title: 'Grid Overlay',
                    subtitle: 'Framing guide inside the viewfinder',
                    options: GridOverlayType.values,
                    selected: s.gridType,
                    labelOf: (g) => g.label,
                    accentColor: accent,
                    onSelected: (g) => update(s.copyWith(gridType: g)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Horizon Level',
                    subtitle: 'Level guide that turns green when flat',
                    value: s.showHorizonLevel,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showHorizonLevel: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Live Histogram',
                    subtitle: 'Brightness and color balance graph',
                    value: s.showHistogram,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(showHistogram: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Focus Peaking',
                    subtitle: 'Highlight sharp in-focus edges in color',
                    value: s.focusPeakingEnabled,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(focusPeakingEnabled: v)),
                  ),
                  if (s.focusPeakingEnabled)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          const Text(
                            'Peaking Color',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF8E8E93),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Wrap(
                            spacing: 10,
                            children: [
                              for (final hex in _peakingColors)
                                GestureDetector(
                                  onTap: () => update(
                                    s.copyWith(peakingColorHex: hex),
                                  ),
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
                                        width:
                                            s.peakingColorHex == hex ? 2.4 : 1,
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
                    title: 'Overexposure Zebra',
                    subtitle: 'Show stripes on clipped bright highlights',
                    value: s.zebraEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(zebraEnabled: v)),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 3. PHOTO QUALITY
              const _SettingsGroupHeader(title: 'PHOTO QUALITY'),
              _SettingsGroupCard(
                children: [
                  _ChipSelectorRow<CaptureAspectRatio>(
                    title: 'Aspect Ratio',
                    subtitle: 'Frame proportion for captured photos',
                    options: CaptureAspectRatio.values,
                    selected: s.aspectRatio,
                    labelOf: (r) => r.label,
                    accentColor: accent,
                    onSelected: (r) => update(s.copyWith(aspectRatio: r)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Save RAW (DNG)',
                    subtitle:
                        'Keep an uncompressed DNG negative alongside JPEG when supported',
                    value: s.saveRawCopy,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(saveRawCopy: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<HdrMode>(
                    title: 'HDR Mode',
                    subtitle: 'Balance bright skies and deep shadows',
                    options: HdrMode.values,
                    selected: s.hdrMode,
                    labelOf: (m) => m.label,
                    accentColor: accent,
                    onSelected: (m) => update(s.copyWith(hdrMode: m)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Mirror Front Camera',
                    subtitle: 'Flip selfies horizontally to match the preview',
                    value: s.mirrorFrontCamera,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(mirrorFrontCamera: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Embed Film Recipe EXIF',
                    subtitle: 'Store the active film look in photo metadata',
                    value: s.embedExifRecipe,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(embedExifRecipe: v)),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 4. VIDEO
              const _SettingsGroupHeader(title: 'VIDEO'),
              _SettingsGroupCard(
                children: [
                  _ToggleTile(
                    title: '4K Video',
                    subtitle: s.video4k
                        ? 'Recording in 4K UHD (3840 × 2160)'
                        : 'Recording in 1080p Full HD',
                    value: s.video4k,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(video4k: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<int>(
                    title: 'Frame Rate',
                    subtitle:
                        '24 fps cinema look, 30 fps standard, 60 fps extra smooth',
                    options: const [24, 30, 60],
                    selected: s.videoFps,
                    labelOf: (fps) => '$fps fps',
                    accentColor: accent,
                    onSelected: (fps) => update(s.copyWith(videoFps: fps)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Record Audio',
                    subtitle: 'Capture microphone sound while recording video',
                    value: s.videoRecordAudio,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(videoRecordAudio: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Video Stabilization',
                    subtitle: 'Reduce handheld shake during video recording',
                    value: s.videoStabilization,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(videoStabilization: v)),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 5. SOUNDS & HAPTICS
              const _SettingsGroupHeader(title: 'SOUNDS & HAPTICS'),
              _SettingsGroupCard(
                children: [
                  _ToggleTile(
                    title: 'Shutter Sounds',
                    subtitle: 'Play mechanical shutter and dial click audio',
                    value: s.soundsEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(soundsEnabled: v)),
                  ),
                  const _GroupDivider(),
                  _ChipSelectorRow<SoundPack>(
                    title: 'Sound Pack',
                    subtitle: 'Acoustic character for shutter and dial ticks',
                    options: SoundPack.values,
                    selected: s.soundPack,
                    labelOf: (pack) => pack.label,
                    accentColor: accent,
                    onSelected: (pack) => update(s.copyWith(soundPack: pack)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Respect Hardware Mute Switch',
                    subtitle:
                        'Silence shutter and dial clicks when your device is muted',
                    value: s.respectHardwareMute,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(respectHardwareMute: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Haptics',
                    subtitle: 'Subtle tactile taps on dials and buttons',
                    value: s.hapticsEnabled,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(hapticsEnabled: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Volume Button Shutter',
                    subtitle:
                        'Press volume keys to take a photo or toggle video',
                    value: s.volumeButtonShutter,
                    accentColor: accent,
                    onChanged: (v) =>
                        update(s.copyWith(volumeButtonShutter: v)),
                  ),
                  const _GroupDivider(),
                  _ToggleTile(
                    title: 'Keep Screen Awake',
                    subtitle:
                        'Prevent screen sleep while the viewfinder is open',
                    value: s.keepScreenAwake,
                    accentColor: accent,
                    onChanged: (v) => update(s.copyWith(keepScreenAwake: v)),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // 6. CREATIVE TOOLS
              const _SettingsGroupHeader(title: 'CREATIVE TOOLS'),
              _SettingsGroupCard(
                children: [
                  _NavigationRow(
                    icon: Icons.movie_filter_rounded,
                    title: 'Film Presets & .cube LUTs',
                    subtitle:
                        'Active: ${controller.activeStyle.name} · ${controller.dialStyles.length} visible',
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
                  const _GroupDivider(),
                  _NavigationRow(
                    icon: Icons.grid_view_rounded,
                    title: 'Shooting Activity Log',
                    subtitle:
                        '$totalShots shots across ${controller.activityCounts.length} active days',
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
                  const _GroupDivider(),
                  _NavigationRow(
                    icon: Icons.palette_rounded,
                    title: 'Accent Theme',
                    subtitle: '${colorway.name} · ${colorway.material.label}',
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
                ],
              ),
              const SizedBox(height: 24),

              // Privacy & Onboarding Footer
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.verified_user_rounded,
                          color: accent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            '100% On-Device — Zero Cloud, Zero Ads, Zero Tracking',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFFFFFFF),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'All film LUTs, RAW processing, and photo edits run locally on your device. Nothing is uploaded or tracked.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: Color(0xFF8E8E93),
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
                          foregroundColor: const Color(0xFFFFFFFF),
                          side: const BorderSide(color: Color(0xFF3A3A3C)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: const StadiumBorder(),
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
      padding: const EdgeInsets.only(left: 14, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: Color(0xFF8E8E93),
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
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      thickness: 0.6,
      indent: 16,
      color: Color(0xFF2C2C2E),
    );
  }
}

class _NavigationRow extends StatelessWidget {
  const _NavigationRow({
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
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: accentColor, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF636366),
            ),
          ],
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFFFFFF),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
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
    final selectedFg = accentColor.computeLuminance() > 0.55
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: Color(0xFFFFFFFF),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF8E8E93),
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
                  selectedColor: accentColor,
                  backgroundColor: const Color(0xFF2C2C2E),
                  side: BorderSide.none,
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: option == selected
                        ? selectedFg
                        : const Color(0xFFE5E5EA),
                  ),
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
