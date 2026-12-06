import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/engine/camera_controller.dart';
import '../../core/models/colorway.dart';
import '../../widgets/knurled_dial.dart';
import '../../widgets/shutter_button.dart';
import '../../widgets/tactile_chassis.dart';

enum _PermStatus { unknown, granted, denied }

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});

  final KinetikCameraController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;
  int _demoShots = 0;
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
    _checkInitialPermissions();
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

  void _stepDemoStyle(int delta) {
    final styles = widget.controller.dialStyles.isNotEmpty
        ? widget.controller.dialStyles
        : widget.controller.styles;
    if (styles.isEmpty) return;
    var idx = styles.indexWhere((s) => s.id == widget.controller.activeStyle.id);
    if (idx < 0) idx = 0;
    final nextIdx = ((idx + delta) % styles.length + styles.length) % styles.length;
    widget.controller.selectStyle(styles[nextIdx].id);
  }

  void _goToStep(int next) {
    widget.controller.audioHaptics.playSwitch(next > _step);
    setState(() => _step = next.clamp(0, 2));
  }

  Future<void> _finishOnboarding() async {
    widget.controller.audioHaptics.playShutter();
    await widget.controller.completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.controller,
        widget.controller.tiltLighting,
      ]),
      builder: (context, _) {
        final colorway = widget.controller.activeColorway;
        final accent = colorway.accentColor;

        return Scaffold(
          backgroundColor: const Color(0xFF0A0B0E),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxContentW = constraints.maxWidth > 620 ? 560.0 : constraints.maxWidth;
                return Center(
                  child: SizedBox(
                    width: maxContentW,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildStepHeader(accent),
                          const SizedBox(height: 14),
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                child: switch (_step) {
                                  0 => _buildStepOne(colorway),
                                  1 => _buildStepTwo(colorway),
                                  _ => _buildStepThree(colorway),
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _buildBottomNavigation(colorway),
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFF14161B),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x2AFFFFFF)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'STEP 0${_step + 1} / 03',
                style: const TextStyle(
                  color: Color(0xFFEAECEF),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.4,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        Row(
          children: List.generate(3, (index) {
            final active = index == _step;
            final completed = index < _step;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(left: 6),
              width: active ? 24 : 8,
              height: 6,
              decoration: BoxDecoration(
                color: active
                    ? accent
                    : (completed
                        ? accent.withValues(alpha: 0.45)
                        : const Color(0xFF282B33)),
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildStepOne(CameraColorway colorway) {
    final tilt = widget.controller.tiltLighting;
    final style = widget.controller.activeStyle;

    return Column(
      key: const ValueKey('onboarding_step_1'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'KINETIK — Tactile Pro Photography & Cinema',
          style: TextStyle(
            color: Color(0xFFF6F7F9),
            fontSize: 24,
            fontWeight: FontWeight.w800,
            height: 1.18,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Machined hardware controls, real-time 3D .cube film LUTs, NaturalRAW highlight rolloff, and zero AI alteration.',
          style: TextStyle(
            color: Color(0xFFA0A6B2),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 18),
        TactileChassis(
          colorway: colorway,
          lightX: tilt.lightX,
          lightY: tilt.lightY,
          borderRadius: 22,
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: style.pipColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${style.name.toUpperCase()} • ${style.subtitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorway.textColor.withValues(alpha: 0.9),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TRY THE KNURLED DIAL',
                          style: TextStyle(
                            color: colorway.textColor.withValues(alpha: 0.68),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 6),
                        KnurledDial(
                          axis: Axis.horizontal,
                          height: 44,
                          colorway: colorway,
                          lightX: tilt.lightX,
                          lightY: tilt.lightY,
                          label: 'FILM',
                          valueLabel: style.name.toUpperCase(),
                          onStep: _stepDemoStyle,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    children: [
                      TactileShutterButton(
                        size: 62,
                        colorway: colorway,
                        lightX: tilt.lightX,
                        lightY: tilt.lightY,
                        onPressed: () {
                          widget.controller.audioHaptics.playShutter();
                          setState(() => _demoShots++);
                        },
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _demoShots > 0 ? 'CLICK ×$_demoShots' : 'TAP SHUTTER',
                        style: TextStyle(
                          color: colorway.textColor.withValues(alpha: 0.72),
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _FeatureRow(
          icon: Icons.camera_outlined,
          accent: colorway.accentColor,
          title: 'True Sensor Light, Zero AI Smoothing',
          subtitle: 'NaturalRAW & ProRAW capture with filmic highlight recovery and deterministic silver grain.',
        ),
        const SizedBox(height: 10),
        _FeatureRow(
          icon: Icons.tune,
          accent: colorway.accentColor,
          title: 'Tactile Controls & Precision Focus',
          subtitle: 'Drag-to-summon radial focus ring, focus peaking, zebras, and calibrated acoustic clicks.',
        ),
        const SizedBox(height: 10),
        _FeatureRow(
          icon: Icons.lock_outline,
          accent: colorway.accentColor,
          title: '100% On-Device Darkroom',
          subtitle: 'Import custom .cube LUTs, develop non-destructive recipes, and shoot completely offline.',
        ),
      ],
    );
  }

  Widget _buildStepTwo(CameraColorway colorway) {
    final accent = colorway.accentColor;
    return Column(
      key: const ValueKey('onboarding_step_2'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Hardware & Darkroom Access',
          style: TextStyle(
            color: Color(0xFFF6F7F9),
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Grant camera, microphone, photo library, and motion access for full optical, audio, and tilt-reactive hardware feel.',
          style: TextStyle(
            color: Color(0xFFA0A6B2),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        _PermissionTile(
          icon: Icons.photo_camera_outlined,
          title: 'Camera',
          subtitle: 'Live optical viewfinder, manual exposure & RAW DNG capture',
          status: _permStatus['camera'] ?? _PermStatus.unknown,
          accent: accent,
          onTap: () => _requestSingle('camera', Permission.camera),
        ),
        const SizedBox(height: 10),
        _PermissionTile(
          icon: Icons.mic_none_rounded,
          title: 'Microphone',
          subtitle: 'Pro 24/30/60p video recording & live audio peak meter',
          status: _permStatus['microphone'] ?? _PermStatus.unknown,
          accent: accent,
          onTap: () => _requestSingle('microphone', Permission.microphone),
        ),
        const SizedBox(height: 10),
        _PermissionTile(
          icon: Icons.photo_library_outlined,
          title: 'Photos',
          subtitle: 'Save developed shots to your "Kinetik" album & import to Photo Lab',
          status: _permStatus['photos'] ?? _PermStatus.unknown,
          accent: accent,
          onTap: () => _requestSingle('photos', Permission.photos),
        ),
        const SizedBox(height: 10),
        _PermissionTile(
          icon: Icons.screen_rotation_alt_rounded,
          title: 'Motion',
          subtitle: 'Accelerometer tilt lighting & dual-axis horizon level',
          status: _permStatus['motion'] ?? _PermStatus.unknown,
          accent: accent,
          onTap: _isIOS
              ? () => widget.controller.audioHaptics.playSwitch(true)
              : () => _requestSingle('motion', Permission.sensors),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: _requestingAll ? null : _requestAllPermissions,
          style: OutlinedButton.styleFrom(
            foregroundColor: accent,
            side: BorderSide(color: accent.withValues(alpha: 0.6)),
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.verified_user_outlined, size: 18),
          label: Text(
            _requestingAll ? 'Requesting Access...' : 'Grant All Permissions',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildStepThree(CameraColorway colorway) {
    final tilt = widget.controller.tiltLighting;

    return Column(
      key: const ValueKey('onboarding_step_3'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Select Starter Colorway',
          style: TextStyle(
            color: Color(0xFFF6F7F9),
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose a chassis material and finish. You can customize colors, stickers, and QR skin codes anytime in Studio.',
          style: TextStyle(
            color: Color(0xFFA0A6B2),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        TactileChassis(
          colorway: colorway,
          lightX: tilt.lightX,
          lightY: tilt.lightY,
          borderRadius: 22,
          padding: const EdgeInsets.fromLTRB(16, 26, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      colorway.name.toUpperCase(),
                      style: TextStyle(
                        color: colorway.textColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      colorway.material.label,
                      style: TextStyle(
                        color: colorway.accentColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      colorway.tagline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorway.textColor.withValues(alpha: 0.75),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              TactileShutterButton(
                size: 56,
                colorway: colorway,
                lightX: tilt.lightX,
                lightY: tilt.lightY,
                onPressed: () => widget.controller.audioHaptics.playShutter(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in CameraColorway.presets)
              _ColorwayChip(
                preset: preset,
                selected: preset.id == colorway.id,
                onTap: () => widget.controller.selectColorway(preset.id),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottomNavigation(CameraColorway colorway) {
    final accent = colorway.accentColor;
    final buttonFg = accent.computeLuminance() > 0.52
        ? const Color(0xFF101114)
        : const Color(0xFFFAF9F7);

    return Row(
      children: [
        if (_step > 0) ...[
          TextButton(
            onPressed: () => _goToStep(_step - 1),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB2B8C2),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
            child: const Text(
              'Back',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: ElevatedButton(
            onPressed: _step < 2
                ? () => _goToStep(_step + 1)
                : _finishOnboarding,
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: buttonFg,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: Text(
              _step < 2 ? 'Continue' : 'Start Shooting',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF13151A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x1EFFFFFF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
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
                    color: Color(0xFFF3F4F6),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Color(0xFF949AA6),
                    fontSize: 12,
                    height: 1.35,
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

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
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
      _PermStatus.granted => 'GRANTED',
      _PermStatus.denied => 'TAP TO RETRY',
      _PermStatus.unknown => 'ALLOW',
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF13151A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: granted
                ? const Color(0xFF34C759).withValues(alpha: 0.55)
                : const Color(0x22FFFFFF),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (granted ? const Color(0xFF34C759) : accent)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 20,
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
                      color: Color(0xFFF3F4F6),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF949AA6),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: granted
                    ? const Color(0xFF34C759).withValues(alpha: 0.18)
                    : const Color(0xFF1E2128),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: granted
                      ? const Color(0xFF34C759)
                      : const Color(0x33FFFFFF),
                ),
              ),
              child: Text(
                badgeLabel,
                style: TextStyle(
                  color: granted
                      ? const Color(0xFF34C759)
                      : const Color(0xFFE0E3EA),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorwayChip extends StatelessWidget {
  const _ColorwayChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final CameraColorway preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF1E222A) : const Color(0xFF121419),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? preset.accentColor : const Color(0x28FFFFFF),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [preset.topPlateColor, preset.bodyColor],
                ),
                border: Border.all(color: preset.accentColor, width: 2.0),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              preset.name,
              style: TextStyle(
                color: selected
                    ? const Color(0xFFFFFFFF)
                    : const Color(0xFFCFD4DE),
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
