import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:kinetik_camera/core/models/camera_settings.dart';
import 'package:kinetik_camera/core/models/colorway.dart';

void main() {
  group('CameraColorway serialization & share codes', () {
    test('has 10 unique presets that serialize to JSON cleanly', () {
      expect(CameraColorway.presets.length, 10);
      final ids = CameraColorway.presets.map((p) => p.id).toSet();
      expect(ids.length, 10);

      for (final preset in CameraColorway.presets) {
        final jsonMap = jsonDecode(jsonEncode(preset.toJson())) as Map<String, dynamic>;
        final restored = CameraColorway.fromJson(jsonMap);

        expect(restored.id, preset.id);
        expect(restored.name, preset.name);
        expect(restored.tagline, preset.tagline);
        expect(restored.bodyColorValue, preset.bodyColorValue);
        expect(restored.topPlateColorValue, preset.topPlateColorValue);
        expect(restored.accentColorValue, preset.accentColorValue);
        expect(restored.dialColorValue, preset.dialColorValue);
        expect(restored.bezelColorValue, preset.bezelColorValue);
        expect(restored.textColorValue, preset.textColorValue);
        expect(restored.material, preset.material);
        expect(restored.isCustom, preset.isCustom);
      }
    });

    test('all 10 CameraColorway.presets round-trip via toShareCode() and tryFromShareCode()', () {
      for (final preset in CameraColorway.presets) {
        final code = preset.toShareCode();
        expect(code, startsWith('KINETIK1:'));
        expect(code.contains('='), isFalse);

        final decoded = CameraColorway.tryFromShareCode(code);
        expect(decoded, isNotNull, reason: 'Failed to decode share code for ${preset.id}');
        expect(decoded!.id, preset.id);
        expect(decoded.name, preset.name);
        expect(decoded.tagline, preset.tagline);
        expect(decoded.bodyColorValue, preset.bodyColorValue);
        expect(decoded.topPlateColorValue, preset.topPlateColorValue);
        expect(decoded.accentColorValue, preset.accentColorValue);
        expect(decoded.dialColorValue, preset.dialColorValue);
        expect(decoded.bezelColorValue, preset.bezelColorValue);
        expect(decoded.textColorValue, preset.textColorValue);
        expect(decoded.material, preset.material);
        expect(decoded.isCustom, isTrue);

        // Also supports surrounding whitespace
        final withWhitespace = CameraColorway.tryFromShareCode('  $code\n');
        expect(withWhitespace?.id, preset.id);
        expect(withWhitespace?.name, preset.name);
      }
    });

    test('custom colorway with Unicode metadata round-trips via share code', () {
      const custom = CameraColorway(
        id: 'custom_tokyo_1',
        name: 'Tokyo 東京 Lab',
        tagline: 'Anodized slate & neon sakura',
        bodyColorValue: 0xFF1A1C20,
        topPlateColorValue: 0xFF2B2F36,
        accentColorValue: 0xFFFF2D55,
        dialColorValue: 0xFF424752,
        bezelColorValue: 0xFF0C0D10,
        textColorValue: 0xFFF9FAFB,
        material: ChassisMaterial.translucentPoly,
        isCustom: true,
      );

      final decoded = CameraColorway.tryFromShareCode(custom.toShareCode());
      expect(decoded, isNotNull);
      expect(decoded!.id, custom.id);
      expect(decoded.name, custom.name);
      expect(decoded.tagline, custom.tagline);
      expect(decoded.bodyColorValue, custom.bodyColorValue);
      expect(decoded.topPlateColorValue, custom.topPlateColorValue);
      expect(decoded.accentColorValue, custom.accentColorValue);
      expect(decoded.dialColorValue, custom.dialColorValue);
      expect(decoded.bezelColorValue, custom.bezelColorValue);
      expect(decoded.textColorValue, custom.textColorValue);
      expect(decoded.material, ChassisMaterial.translucentPoly);
      expect(decoded.isCustom, isTrue);
    });

    test('invalid or corrupted share codes return null safely', () {
      final nonJsonBase64 = base64Url.encode(utf8.encode('not-valid-json')).replaceAll('=', '');
      final listJsonBase64 = base64Url.encode(utf8.encode('[1, 2, 3]')).replaceAll('=', '');
      final scalarJsonBase64 = base64Url.encode(utf8.encode('"string"')).replaceAll('=', '');
      final validCode = CameraColorway.presets.first.toShareCode();

      final invalidInputs = <String>[
        '',
        '   ',
        'KINETIK2:abcdef',
        'INVALID_PREFIX:1234',
        'KINETIK1:',
        'KINETIK1:!!!not-base64!!!',
        'KINETIK1://8', // valid base64, invalid UTF-8
        'KINETIK1:$nonJsonBase64',
        'KINETIK1:$listJsonBase64',
        'KINETIK1:$scalarJsonBase64',
        validCode.substring(0, 18), // truncated payload
      ];

      for (final raw in invalidInputs) {
        expect(
          CameraColorway.tryFromShareCode(raw),
          isNull,
          reason: 'Expected null for corrupted share code: "$raw"',
        );
      }
    });
  });

  group('CameraSettings serialization', () {
    void expectSettingsEqual(CameraSettings actual, CameraSettings expected) {
      expect(actual.hasCompletedOnboarding, expected.hasCompletedOnboarding);
      expect(actual.pipeline, expected.pipeline);
      expect(actual.saveRawCopy, expected.saveRawCopy);
      expect(actual.maxResolution, expected.maxResolution);
      expect(actual.hdrMode, expected.hdrMode);
      expect(actual.aspectRatio, expected.aspectRatio);
      expect(actual.saveToAlbum, expected.saveToAlbum);
      expect(actual.mirrorFrontCamera, expected.mirrorFrontCamera);
      expect(actual.geotagPhotos, expected.geotagPhotos);
      expect(actual.embedExifRecipe, expected.embedExifRecipe);
      expect(actual.photoReviewSeconds, expected.photoReviewSeconds);
      expect(actual.preserveSettingsAcrossLaunch, expected.preserveSettingsAcrossLaunch);
      expect(actual.volumeButtonShutter, expected.volumeButtonShutter);
      expect(actual.keepScreenAwake, expected.keepScreenAwake);
      expect(actual.soundsEnabled, expected.soundsEnabled);
      expect(actual.respectHardwareMute, expected.respectHardwareMute);
      expect(actual.soundVolume, closeTo(expected.soundVolume, 1e-9));
      expect(actual.soundPack, expected.soundPack);
      expect(actual.hapticsEnabled, expected.hapticsEnabled);
      expect(actual.gridType, expected.gridType);
      expect(actual.showHorizonLevel, expected.showHorizonLevel);
      expect(actual.showHistogram, expected.showHistogram);
      expect(actual.focusPeakingEnabled, expected.focusPeakingEnabled);
      expect(actual.peakingColorHex, expected.peakingColorHex);
      expect(actual.zebraEnabled, expected.zebraEnabled);
      expect(actual.zebraHighlightThreshold, closeTo(expected.zebraHighlightThreshold, 1e-9));
      expect(actual.zebraShadowThreshold, closeTo(expected.zebraShadowThreshold, 1e-9));
      expect(actual.showMagnifierLoupe, expected.showMagnifierLoupe);
      expect(actual.videoFps, expected.videoFps);
      expect(actual.video4k, expected.video4k);
      expect(actual.videoRecordAudio, expected.videoRecordAudio);
      expect(actual.videoStabilization, expected.videoStabilization);
      expect(actual.activeStyleId, expected.activeStyleId);
      expect(actual.activeColorwayId, expected.activeColorwayId);
      expect(actual.stickerIds, expected.stickerIds);
    }

    test('JSON round-trip preserves default CameraSettings fields', () {
      const defaults = CameraSettings();
      final decodedFromMap = CameraSettings.fromJson(
        jsonDecode(jsonEncode(defaults.toJson())) as Map<String, dynamic>,
      );
      expectSettingsEqual(decodedFromMap, defaults);

      final decodedFromString = CameraSettings.fromJsonString(defaults.toJsonString());
      expectSettingsEqual(decodedFromString, defaults);
    });

    test('JSON round-trip preserves all customized CameraSettings fields including respectHardwareMute, videoFps, aspectRatio, stickerIds', () {
      const custom = CameraSettings(
        hasCompletedOnboarding: true,
        pipeline: ProcessingPipeline.proRaw,
        saveRawCopy: true,
        maxResolution: false,
        hdrMode: HdrMode.high,
        aspectRatio: CaptureAspectRatio.ratio65x24,
        saveToAlbum: false,
        mirrorFrontCamera: false,
        geotagPhotos: true,
        embedExifRecipe: false,
        photoReviewSeconds: -1,
        preserveSettingsAcrossLaunch: false,
        volumeButtonShutter: false,
        keepScreenAwake: false,
        soundsEnabled: false,
        respectHardwareMute: false,
        soundVolume: 0.42,
        soundPack: SoundPack.hasselblad,
        hapticsEnabled: false,
        gridType: GridOverlayType.goldenRatio,
        showHorizonLevel: false,
        showHistogram: false,
        focusPeakingEnabled: false,
        peakingColorHex: 0xFFFF3B30,
        zebraEnabled: true,
        zebraHighlightThreshold: 0.91,
        zebraShadowThreshold: 0.06,
        showMagnifierLoupe: false,
        videoFps: 60,
        video4k: false,
        videoRecordAudio: false,
        videoStabilization: false,
        activeStyleId: 'tokyo_mono',
        activeColorwayId: 'cobalt_night',
        stickerIds: ['35mm', 'tokyo', 'bolt'],
      );

      final roundTrippedMap = CameraSettings.fromJson(
        jsonDecode(jsonEncode(custom.toJson())) as Map<String, dynamic>,
      );
      expectSettingsEqual(roundTrippedMap, custom);

      final roundTrippedString = CameraSettings.fromJsonString(custom.toJsonString());
      expectSettingsEqual(roundTrippedString, custom);

      expect(roundTrippedString.respectHardwareMute, isFalse);
      expect(roundTrippedString.videoFps, 60);
      expect(roundTrippedString.aspectRatio, CaptureAspectRatio.ratio65x24);
      expect(roundTrippedString.stickerIds, equals(['35mm', 'tokyo', 'bolt']));
    });

    test('fromJson falls back safely on empty map or unknown enum values', () {
      const defaults = CameraSettings();
      final fromEmpty = CameraSettings.fromJson(const {});
      expectSettingsEqual(fromEmpty, defaults);

      final fromUnknownEnums = CameraSettings.fromJson({
        'pipeline': 'nonexistent',
        'hdrMode': 123,
        'aspectRatio': 'unknown_ratio',
        'soundPack': 'unknown_pack',
        'gridType': 'unknown_grid',
      });
      expect(fromUnknownEnums.pipeline, ProcessingPipeline.superRaw);
      expect(fromUnknownEnums.hdrMode, HdrMode.medium);
      expect(fromUnknownEnums.aspectRatio, CaptureAspectRatio.ratio4x3);
      expect(fromUnknownEnums.soundPack, SoundPack.leicaM);
      expect(fromUnknownEnums.gridType, GridOverlayType.ruleOfThirds);
    });
  });
}
