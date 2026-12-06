import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Immutable tilt-reactive lighting & horizon attitude telemetry.
class TiltLightingData {
  const TiltLightingData({
    this.lightX = -0.35,
    this.lightY = -0.55,
    this.rollDegrees = 0.0,
    this.pitchDegrees = 0.0,
  });

  final double lightX;
  final double lightY;
  final double rollDegrees;
  final double pitchDegrees;

  Alignment get highlightAlignment => Alignment(
        lightX.clamp(-1.0, 1.0),
        lightY.clamp(-1.0, 1.0),
      );

  Offset shadowOffset(double depth) => Offset(-lightX * depth, -lightY * depth);

  bool get isLevel => rollDegrees.abs() <= 1.0 && pitchDegrees.abs() <= 1.0;

  TiltLightingData copyWith({
    double? lightX,
    double? lightY,
    double? rollDegrees,
    double? pitchDegrees,
  }) {
    return TiltLightingData(
      lightX: lightX ?? this.lightX,
      lightY: lightY ?? this.lightY,
      rollDegrees: rollDegrees ?? this.rollDegrees,
      pitchDegrees: pitchDegrees ?? this.pitchDegrees,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TiltLightingData &&
        other.lightX == lightX &&
        other.lightY == lightY &&
        other.rollDegrees == rollDegrees &&
        other.pitchDegrees == pitchDegrees;
  }

  @override
  int get hashCode => Object.hash(lightX, lightY, rollDegrees, pitchDegrees);
}

/// Streams accelerometer tilt with a smooth low-pass filter to drive dynamic
/// specular hardware highlights and the dual-axis horizon level.
class TiltLightingController extends ChangeNotifier {
  TiltLightingController();

  static const double _filterAlpha = 0.16;
  static const int _minNotifyIntervalMs = 32;

  TiltLightingData _data = const TiltLightingData();
  StreamSubscription<AccelerometerEvent>? _subscription;

  double _fx = 0.0;
  double _fy = 9.81;
  double _fz = 0.0;
  bool _hasSample = false;
  bool _started = false;
  bool _disposed = false;
  int _lastNotifyMs = 0;

  TiltLightingData get data => _data;
  double get lightX => _data.lightX;
  double get lightY => _data.lightY;
  double get rollDegrees => _data.rollDegrees;
  double get pitchDegrees => _data.pitchDegrees;
  Alignment get highlightAlignment => _data.highlightAlignment;
  Offset shadowOffset(double depth) => _data.shadowOffset(depth);

  void start() {
    if (_disposed || _started) return;
    _started = true;

    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    if (_isRunningInTestEnvironment()) return;

    unawaited(_subscription?.cancel());
    _subscription = null;

    runZonedGuarded(() {
      try {
        _subscription = accelerometerEventStream(
          samplingPeriod: const Duration(milliseconds: 25),
        ).listen(
          _onAccelerometerEvent,
          onError: (Object _, StackTrace _) {
            _subscription = null;
            _started = false;
          },
          onDone: () {
            _subscription = null;
            _started = false;
          },
          cancelOnError: true,
        );
      } catch (_) {
        // Sensor stream unavailable on this runtime; keep static studio light.
      }
    }, (Object _, StackTrace _) {});
  }

  void stop() {
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    _started = false;
    _hasSample = false;
  }

  bool _isRunningInTestEnvironment() {
    try {
      final bindingName = WidgetsBinding.instance.runtimeType.toString();
      return bindingName.contains('Test');
    } catch (_) {
      return true;
    }
  }

  void _onAccelerometerEvent(AccelerometerEvent event) {
    if (_disposed || !_started) return;

    if (!_hasSample) {
      _fx = event.x;
      _fy = event.y;
      _fz = event.z;
      _hasSample = true;
    } else {
      _fx += _filterAlpha * (event.x - _fx);
      _fy += _filterAlpha * (event.y - _fy);
      _fz += _filterAlpha * (event.z - _fz);
    }

    final mag = math.sqrt(_fx * _fx + _fy * _fy + _fz * _fz);
    if (mag < 0.5) return;

    final gx = (_fx / mag).clamp(-1.0, 1.0);
    final gz = (_fz / mag).clamp(-1.0, 1.0);

    final rollRad = math.atan2(-_fx, math.max(0.01, math.sqrt(_fy * _fy + _fz * _fz)));
    final pitchRad = math.atan2(_fz, math.sqrt(_fx * _fx + _fy * _fy));

    final next = TiltLightingData(
      lightX: (-0.35 + gx * 0.65).clamp(-1.0, 1.0),
      lightY: (-0.55 + gz * 0.55).clamp(-1.0, 1.0),
      rollDegrees: rollRad * 180.0 / math.pi,
      pitchDegrees: pitchRad * 180.0 / math.pi,
    );

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastNotifyMs < _minNotifyIntervalMs) return;

    final changed = (next.lightX - _data.lightX).abs() > 0.004 ||
        (next.lightY - _data.lightY).abs() > 0.004 ||
        (next.rollDegrees - _data.rollDegrees).abs() > 0.15 ||
        (next.pitchDegrees - _data.pitchDegrees).abs() > 0.15;
    if (!changed) return;

    _lastNotifyMs = nowMs;
    _data = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
