import 'dart:typed_data';
import 'cube_lut.dart';

class CubeLutParseException implements Exception {
  CubeLutParseException(this.message);
  final String message;

  @override
  String toString() => 'CubeLutParseException: $message';
}

class CubeLutParser {
  /// Parses an Adobe `.cube` 3D LUT file string and resamples to 33^3 if needed.
  static CubeLut parse(String raw, {String fallbackTitle = 'Custom LUT', bool resampleTo33 = true}) {
    String title = fallbackTitle;
    int? size;
    final domainMin = <double>[0.0, 0.0, 0.0];
    final domainMax = <double>[1.0, 1.0, 1.0];
    final values = <double>[];

    final lines = raw.split(RegExp(r'\r?\n'));
    for (final rawLine in lines) {
      final commentIdx = rawLine.indexOf('#');
      final clean = (commentIdx >= 0 ? rawLine.substring(0, commentIdx) : rawLine).trim();
      if (clean.isEmpty) continue;

      if (clean.startsWith('TITLE')) {
        final match = RegExp(r'TITLE\s+"?([^"]+)"?').firstMatch(clean);
        if (match != null && match.group(1)!.trim().isNotEmpty) {
          title = match.group(1)!.trim();
        }
        continue;
      }

      if (clean.startsWith('LUT_3D_SIZE')) {
        final parts = clean.split(RegExp(r'\s+'));
        if (parts.length < 2) throw CubeLutParseException('Invalid LUT_3D_SIZE directive');
        size = int.tryParse(parts[1]);
        if (size == null || size < 2 || size > 129) {
          throw CubeLutParseException('Unsupported LUT_3D_SIZE: ${parts[1]}');
        }
        continue;
      }

      if (clean.startsWith('LUT_1D_SIZE')) {
        throw CubeLutParseException('1D .cube LUTs are not supported; please provide a 3D LUT');
      }

      if (clean.startsWith('DOMAIN_MIN')) {
        final parts = clean.split(RegExp(r'\s+'));
        if (parts.length >= 4) {
          domainMin[0] = double.tryParse(parts[1]) ?? 0.0;
          domainMin[1] = double.tryParse(parts[2]) ?? 0.0;
          domainMin[2] = double.tryParse(parts[3]) ?? 0.0;
        }
        continue;
      }

      if (clean.startsWith('DOMAIN_MAX')) {
        final parts = clean.split(RegExp(r'\s+'));
        if (parts.length >= 4) {
          domainMax[0] = double.tryParse(parts[1]) ?? 1.0;
          domainMax[1] = double.tryParse(parts[2]) ?? 1.0;
          domainMax[2] = double.tryParse(parts[3]) ?? 1.0;
        }
        continue;
      }

      if (clean.startsWith('LUT_3D_INPUT_RANGE')) continue;

      final nums = clean.split(RegExp(r'\s+'));
      if (nums.length >= 3) {
        final r = double.tryParse(nums[0]);
        final g = double.tryParse(nums[1]);
        final b = double.tryParse(nums[2]);
        if (r != null && g != null && b != null) {
          final spanR = (domainMax[0] - domainMin[0]).abs() < 1e-6 ? 1.0 : (domainMax[0] - domainMin[0]);
          final spanG = (domainMax[1] - domainMin[1]).abs() < 1e-6 ? 1.0 : (domainMax[1] - domainMin[1]);
          final spanB = (domainMax[2] - domainMin[2]).abs() < 1e-6 ? 1.0 : (domainMax[2] - domainMin[2]);
          values.add(((r - domainMin[0]) / spanR).clamp(0.0, 1.0));
          values.add(((g - domainMin[1]) / spanG).clamp(0.0, 1.0));
          values.add(((b - domainMin[2]) / spanB).clamp(0.0, 1.0));
        }
      }
    }

    if (size == null) {
      final cubeCount = values.length ~/ 3;
      final inferred = _inferCubeSize(cubeCount);
      if (inferred == null) {
        throw CubeLutParseException('Missing LUT_3D_SIZE and could not infer size from $cubeCount entries');
      }
      size = inferred;
    }

    final expected = size * size * size * 3;
    if (values.length < expected) {
      throw CubeLutParseException('Expected $expected float values for ${size}x${size}x$size LUT, got ${values.length}');
    }

    final lut = CubeLut(
      title: title,
      size: size,
      data: Float32List.fromList(values.sublist(0, expected)),
    );
    return resampleTo33 && size != 33 ? lut.resample(33) : lut;
  }

  static int? _inferCubeSize(int entries) {
    for (final candidate in const [17, 32, 33, 64, 65]) {
      if (candidate * candidate * candidate == entries) return candidate;
    }
    return null;
  }
}
