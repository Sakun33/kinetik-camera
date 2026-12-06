import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/lut/filter_thumbnail_cache.dart';
import '../../core/models/film_style.dart';
import '../../widgets/filter_preset_strip.dart';

enum _PermStatus { unknown, granted, denied }

/// Clean 2-step Apple-style onboarding covering live film looks and device permissions.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});

  final KinetikCameraController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const List<String> _showcaseStyleIds = <String>[
    'zero',
    'kinetik_cine',
    'portra_400',
    'tokyo_mono',
    'cinestill_800t',
  ];

  int _step = 0;
  bool _requestingAll = false;

  final Map<String, _PermStatus> _permStatus = {
    'camera': _PermStatus.unknown,
    'microphone': _PermStatus.unknown,
    'photos': _PermStatus.unknown,
    'motion': _PermStatus.unknown,
  };

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    FilterThumbnailCache.instance.prewarm(_resolveShowcaseStyles());
    _checkInitialPermissions();
  }

  List<FilmStyle> _resolveShowcaseStyles() {
    final source = widget.controller.styles.isNotEmpty
        ? widget.controller.styles
        : FilmStyle.defaults;
    final byId = <String, FilmStyle>{
      for (final s in source) s.id: s,
    };
    final resolved = <FilmStyle>[];
    for (final id in _showcaseStyleIds) {
      final style = byId[id];
      if (style != null) resolved.add(style);
    }
    return resolved.isNotEmpty ? resolved : source.take(5).toList();
  }

  Future<void> _checkInitialPermissions() async {
    await _checkSingle('camera', Permission.camera);
    await _checkSingle('microphone', Permission.microphone);
    await _checkSingle('photos', Permission.photos);
    if (_isIOS) {
      if (mounted) {
        setState(() {
          _permStatus['motion'] = _PermStatus.granted;
        });
      }
    } else {
      await _checkSingle('motion', Permission.sensors);
    }
  }

  Future<void> _checkSingle(String key, Permission permission) async {
    try {
      final status = await permission.status;
      if (!mounted) return;
      setState(() {
        _permStatus[key] = status.isGranted || status.isLimited
            ? _PermStatus.granted
            : (status.isDenied || status.isPermanentlyDenied
                ? _PermStatus.denied
                : _PermStatus.unknown);
      });
    } catch (_) {
      // Safe no-op on Web, desktop, or headless widget tests.
    }
  }

  Future<void> _requestSingle(String key, Permission permission) async {
    widget.controller.audioHaptics.playSwitch(true);
    try {
      final status = await permission.request();
      if (!mounted) return;
      setState(() {
        _permStatus[key] = status.isGranted || status.isLimited
            ? _PermStatus.granted
            : _PermStatus.denied;
      });
    } catch (_) {
      // Safe fallback when native permission channel is unavailable.
    }
  }

  Future<void> _requestAllPermissions() async {
    if (_requestingAll) return;
    setState(() => _requestingAll = true);
    widget.controller.audioHaptics.playSwitch(true);
    try {
      await _requestSingle('camera', Permission.camera);
      await _requestSingle('microphone', Permission.microphone);
      await _requestSingle('photos', Permission.photos);
      if (!_isIOS) {
        await _requestSingle('motion', Permission.sensors);
      }
    } finally {
      if (mounted) {
        setState(() => _requestingAll = false);
      }
    }
  }

  void _goToStep(int next) {
    widget.controller.audioHaptics.playSwitch(next > _step);
    setState(() => _step = next.clamp(0, 1));
  }

  Future<void> _finishOnboarding() async {
    widget.controller.audioHaptics.playShutter();
    await widget.controller.completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final accent = widget.controller.activeColorway.accentColor;

        return Scaffold(
          backgroundColor: const Color(0xFF000000),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxContentW =
                    constraints.maxWidth > 600 ? 540.0 : constraints.maxWidth;
                return Center(
                  child: SizedBox(
                    width: maxContentW,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildStepHeader(accent),
                          const SizedBox(height: 18),
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: _step == 0
                                    ? _buildWelcomeStep(accent)
                                    : _buildPermissionsStep(accent),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildBottomNavigation(accent),
                        ],
                      ),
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

  Widget _buildStepHeader(Color accent) {
    return Row(
      children: [
        Text(
          'Step ${_step + 1} of 2',
          style: const TextStyle(
            color: Color(0xFF8E8E93),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(2, (index) {
            final active = index == _step;
            final completed = index < _step;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(left: 6),
              width: active ? 26 : 10,
              height: 6,
              decoration: BoxDecoration(
                color: active
                    ? accent
                    : (completed
                        ? accent.withValues(alpha: 0.45)
                        : const Color(0xFF2C2C2E)),
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildWelcomeStep(Color accent) {
    final showcaseStyles = _resolveShowcaseStyles();
    final activeStyle = widget.controller.activeStyle;

    return Column(
      key: const ValueKey<String>('onboarding_step_welcome'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Kinetik Camera',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 32,
            fontWeight: FontWeight.w700,
            height: 1.12,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Effortless everyday photos. Full pro controls one tap away.',
          style: TextStyle(
            color: Color(0xFFAEAEB2),
            fontSize: 16,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Film Looks',
                      style: TextStyle(
                        color: const Color(0xFFFFFFFF),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    activeStyle.name,
                    style: TextStyle(
                      color: accent,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Tap any look to preview real film color grading.',
                style: TextStyle(
                  color: Color(0xFF8E8E93),
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    for (var i = 0; i < showcaseStyles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      _ShowcaseFilterCard(
                        style: showcaseStyles[i],
                        selected: showcaseStyles[i].id == activeStyle.id,
                        accentColor: accent,
                        onTap: () {
                          unawaited(
                            widget.controller.audioHaptics.playDialTick(),
                          );
                          widget.controller.selectStyle(showcaseStyles[i].id);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              _SimpleHighlightRow(
                icon: Icons.camera_alt_rounded,
                accent: accent,
                title: 'Ready in seconds',
                subtitle: 'Open the camera, pick a film look, and tap to shoot.',
              ),
              const Divider(height: 20, color: Color(0xFF2C2C2E)),
              _SimpleHighlightRow(
                icon: Icons.tune_rounded,
                accent: accent,
                title: 'Pro controls when you want them',
                subtitle: 'Turn on Pro Mode anytime for shutter, ISO, and RAW.',
              ),
              const Divider(height: 20, color: Color(0xFF2C2C2E)),
              _SimpleHighlightRow(
                icon: Icons.lock_outline_rounded,
                accent: accent,
                title: '100% private on your device',
                subtitle: 'No accounts, no cloud uploads, and zero tracking.',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionsStep(Color accent) {
    return Column(
      key: const ValueKey<String>('onboarding_step_permissions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Camera & Photos Access',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 30,
            fontWeight: FontWeight.w700,
            height: 1.12,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Allow access so Kinetik can use your camera, record video with sound, and save photos to your library.',
          style: TextStyle(
            color: Color(0xFFAEAEB2),
            fontSize: 15.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 20),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              _PermissionRow(
                icon: Icons.photo_camera_rounded,
                title: 'Camera',
                subtitle: 'Take photos and videos with live film filters',
                status: _permStatus['camera'] ?? _PermStatus.unknown,
                accent: accent,
                onTap: () => _requestSingle('camera', Permission.camera),
              ),
              const Divider(
                height: 1,
                indent: 62,
                color: Color(0xFF2C2C2E),
              ),
              _PermissionRow(
                icon: Icons.mic_rounded,
                title: 'Microphone',
                subtitle: 'Record audio when shooting videos',
                status: _permStatus['microphone'] ?? _PermStatus.unknown,
                accent: accent,
                onTap: () => _requestSingle('microphone', Permission.microphone),
              ),
              const Divider(
                height: 1,
                indent: 62,
                color: Color(0xFF2C2C2E),
              ),
              _PermissionRow(
                icon: Icons.photo_library_rounded,
                title: 'Photos',
                subtitle: 'Save shots to your library and edit in Photo Lab',
                status: _permStatus['photos'] ?? _PermStatus.unknown,
                accent: accent,
                onTap: () => _requestSingle('photos', Permission.photos),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: _requestingAll ? null : _requestAllPermissions,
          style: OutlinedButton.styleFrom(
            foregroundColor: accent,
            backgroundColor: accent.withValues(alpha: 0.12),
            side: BorderSide(color: accent.withValues(alpha: 0.45)),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
            shape: const StadiumBorder(),
          ),
          icon: Icon(
            Icons.verified_user_rounded,
            size: 18,
            color: _requestingAll ? const Color(0xFF8E8E93) : accent,
          ),
          label: Text(
            _requestingAll ? 'Requesting Access…' : 'Allow Access',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: _requestingAll ? const Color(0xFF8E8E93) : accent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomNavigation(Color accent) {
    final buttonFg = accent.computeLuminance() > 0.52
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);

    return Row(
      children: [
        if (_step > 0) ...[
          TextButton(
            onPressed: () => _goToStep(0),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFAEAEB2),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
            child: const Text(
              'Back',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FilledButton(
            onPressed: _step == 0 ? () => _goToStep(1) : _finishOnboarding,
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: buttonFg,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: const StadiumBorder(),
              elevation: 0,
            ),
            child: Text(
              _step == 0 ? 'Continue' : 'Start Shooting',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ShowcaseFilterCard extends StatelessWidget {
  const _ShowcaseFilterCard({
    required this.style,
    required this.selected,
    required this.accentColor,
    required this.onTap,
  });

  final FilmStyle style;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilterThumbnailTile(
              style: style,
              size: 72,
              borderRadius: 16,
              selected: selected,
              accentColor: accentColor,
              showCheckmark: selected,
            ),
            const SizedBox(height: 6),
            Text(
              style.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? accentColor : const Color(0xFFE5E5EA),
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SimpleHighlightRow extends StatelessWidget {
  const _SimpleHighlightRow({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFF98989D),
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final _PermStatus status;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final granted = status == _PermStatus.granted;
    final badgeLabel = switch (status) {
      _PermStatus.granted => 'Allowed',
      _PermStatus.denied => 'Retry',
      _PermStatus.unknown => 'Allow',
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: (granted ? const Color(0xFF34C759) : accent)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 19,
                color: granted ? const Color(0xFF34C759) : accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: granted
                    ? const Color(0xFF34C759).withValues(alpha: 0.18)
                    : const Color(0xFF2C2C2E),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  color: granted
                      ? const Color(0xFF34C759)
                      : const Color(0xFFE5E5EA),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
