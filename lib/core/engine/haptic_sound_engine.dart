import 'package:flutter/services.dart';

import '../models/camera_settings.dart';
import 'camera_platform.dart';

enum _HapticWeight {
  selection,
  light,
  medium,
  heavy,
}

/// Mechanical camera acoustics & tactile haptic engine synced with
/// [CameraSettings] sound pack, mute preference, volume, and haptics toggle.
class HapticSoundEngine {
  HapticSoundEngine({
    this.settings = const CameraSettings(),
    CameraPlatform? platform,
  }) : _platform = platform ?? CameraPlatform.instance;

  CameraSettings settings;
  final CameraPlatform _platform;

  void updateSettings(CameraSettings next) {
    settings = next;
  }

  Future<void> playDialTick() async {
    await _trigger(
      category: 'dial_tick',
      haptic: _HapticWeight.selection,
      volumeScale: _packDialVolumeScale(settings.soundPack),
    );
  }

  Future<void> playShutter() async {
    final haptic = switch (settings.soundPack) {
      SoundPack.hasselblad => _HapticWeight.heavy,
      SoundPack.silentStudio => _HapticWeight.light,
      SoundPack.leicaM || SoundPack.contaxT2 => _HapticWeight.medium,
    };
    await _trigger(
      category: 'shutter',
      haptic: haptic,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> playSwitch(bool on) async {
    await _trigger(
      category: on ? 'switch_on' : 'switch_off',
      haptic: _HapticWeight.light,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> playLensClunk() async {
    final haptic = switch (settings.soundPack) {
      SoundPack.silentStudio => _HapticWeight.medium,
      _ => _HapticWeight.heavy,
    };
    await _trigger(
      category: 'lens_clunk',
      haptic: haptic,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> playFocusTick() async {
    await _trigger(
      category: 'focus_tick',
      haptic: _HapticWeight.selection,
      volumeScale: _packDialVolumeScale(settings.soundPack),
    );
  }

  Future<void> playTimerBeep() async {
    await _trigger(
      category: 'timer_beep',
      haptic: _HapticWeight.light,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> playVideoStart() async {
    await _trigger(
      category: 'video_start',
      haptic: _HapticWeight.medium,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> playVideoStop() async {
    await _trigger(
      category: 'video_stop',
      haptic: _HapticWeight.medium,
      volumeScale: _packVolumeScale(settings.soundPack),
    );
  }

  Future<void> _trigger({
    required String category,
    required _HapticWeight haptic,
    required double volumeScale,
  }) async {
    if (settings.hapticsEnabled) {
      _fireHaptic(haptic);
    }
    if (settings.soundsEnabled && settings.soundVolume > 0.001) {
      final effectiveVol = (settings.soundVolume * volumeScale).clamp(0.0, 1.0);
      if (effectiveVol > 0.001) {
        await _platform.playSound(
          category: category,
          respectMute: settings.respectHardwareMute,
          volume: effectiveVol,
        );
      }
    }
  }

  void _fireHaptic(_HapticWeight weight) {
    try {
      final future = switch (weight) {
        _HapticWeight.selection => HapticFeedback.selectionClick(),
        _HapticWeight.light => HapticFeedback.lightImpact(),
        _HapticWeight.medium => HapticFeedback.mediumImpact(),
        _HapticWeight.heavy => HapticFeedback.heavyImpact(),
      };
      future.catchError((Object _) {});
    } catch (_) {
      // Ignore if ServicesBinding is unavailable in unit tests.
    }
  }

  double _packVolumeScale(SoundPack pack) {
    return switch (pack) {
      SoundPack.leicaM => 1.0,
      SoundPack.contaxT2 => 0.90,
      SoundPack.hasselblad => 1.0,
      SoundPack.silentStudio => 0.35,
    };
  }

  double _packDialVolumeScale(SoundPack pack) {
    return switch (pack) {
      SoundPack.leicaM => 0.95,
      SoundPack.contaxT2 => 0.85,
      SoundPack.hasselblad => 1.0,
      SoundPack.silentStudio => 0.25,
    };
  }
}
