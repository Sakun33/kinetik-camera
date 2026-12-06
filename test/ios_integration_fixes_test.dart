import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kinetik_camera/core/engine/camera_controller.dart';
import 'package:kinetik_camera/core/engine/camera_platform.dart';
import 'package:kinetik_camera/core/engine/file_store.dart';
import 'package:kinetik_camera/core/models/film_style.dart';
import 'package:kinetik_camera/core/models/photo_entry.dart';
import 'package:kinetik_camera/core/models/shooting_state.dart';
import 'package:kinetik_camera/features/camera/camera_screen.dart';
import 'package:kinetik_camera/features/onboarding/onboarding_screen.dart';
import 'package:kinetik_camera/features/photo_lab/photo_lab_screen.dart';
import 'package:kinetik_camera/features/settings/settings_screen.dart';
import 'package:kinetik_camera/widgets/shader_preview.dart';

Future<ui.Image> _createDummyImage(int width, int height) {
  final pixels = Uint8List(width * height * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    pixels[i] = 180;
    pixels[i + 1] = 120;
    pixels[i + 2] = 90;
    pixels[i + 3] = 255;
  }
  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

Uint8List _createTinyJpeg() {
  final image = img.Image(width: 32, height: 24, numChannels: 3);
  for (var y = 0; y < 24; y++) {
    for (var x = 0; x < 32; x++) {
      image.setPixelRgb(x, y, 140, 110, 90);
    }
  }
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LiveCameraShaderPreview Mode 1 vs Mode 2 framing and zoom', () {
    testWidgets(
      'Mode 1 (native Texture) wraps Texture in FittedBox(SizedBox(previewWidth, previewHeight)) and skips Transform.scale digitalZoom',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 390,
              height: 600,
              child: LiveCameraShaderPreview(
                textureId: 42,
                style: FilmStyle.defaults.first,
                digitalZoom: 3.5,
                previewWidth: 1080,
                previewHeight: 1920,
                fit: BoxFit.cover,
              ),
            ),
          ),
        );

        final textureFinder = find.byType(Texture);
        expect(textureFinder, findsOneWidget);
        expect(tester.widget<Texture>(textureFinder).textureId, 42);

        final fittedFinder = find.ancestor(
          of: textureFinder,
          matching: find.byType(FittedBox),
        );
        expect(fittedFinder, findsOneWidget);
        expect(tester.widget<FittedBox>(fittedFinder).fit, BoxFit.cover);

        final sizedFinder = find.ancestor(
          of: textureFinder,
          matching: find.byWidgetPredicate(
            (w) => w is SizedBox && w.width == 1080.0 && w.height == 1920.0,
          ),
        );
        expect(sizedFinder, findsOneWidget);

        // Must NOT apply Transform.scale on top of native hardware zoom.
        final scaledTransforms = find.ancestor(
          of: textureFinder,
          matching: find.byWidgetPredicate((w) {
            if (w is! Transform) return false;
            return (w.transform.storage[0] - 3.5).abs() < 0.01;
          }),
        );
        expect(scaledTransforms, findsNothing);
      },
    );

    testWidgets(
      'Native live look always renders direct Texture without ImageFiltered or ColorFiltered even when peaking or zebra is enabled',
      (WidgetTester tester) async {
        var peaking = false;
        var zebra = false;
        var activeStyle = FilmStyle.defaults.first;
        late void Function(void Function()) setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return SizedBox(
                  width: 390,
                  height: 600,
                  child: LiveCameraShaderPreview(
                    textureId: 1,
                    useNativeLiveLook: true,
                    style: activeStyle,
                    peakingEnabled: peaking,
                    zebraEnabled: zebra,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(Texture), findsOneWidget);
        expect(tester.widget<Texture>(find.byType(Texture)).textureId, 1);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(ColorFiltered), findsNothing);
        expect(
          find.ancestor(
            of: find.byType(Texture),
            matching: find.byType(RepaintBoundary),
          ),
          findsWidgets,
        );

        // Switching film style while native live look is active keeps direct Texture
        setHostState(() {
          activeStyle = FilmStyle.defaults[1];
        });
        await tester.pump();
        expect(find.byType(Texture), findsOneWidget);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(ColorFiltered), findsNothing);

        // Enabling peaking must still keep direct Texture without ImageFiltered/ColorFiltered
        setHostState(() {
          peaking = true;
        });
        await tester.pump();
        expect(find.byType(Texture), findsOneWidget);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(ColorFiltered), findsNothing);

        // Enabling zebra as well must still keep direct Texture
        setHostState(() {
          zebra = true;
        });
        await tester.pump();
        expect(find.byType(Texture), findsOneWidget);
        expect(find.byType(ImageFiltered), findsNothing);
        expect(find.byType(ColorFiltered), findsNothing);
      },
    );

    testWidgets(
      'Mode 2 (syntheticImage) still applies Transform.scale digitalZoom',
      (WidgetTester tester) async {
        final imgHandle = await tester.runAsync(() => _createDummyImage(48, 64));
        addTearDown(() => imgHandle?.dispose());

        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 400,
              child: LiveCameraShaderPreview(
                textureId: null,
                syntheticImage: imgHandle,
                style: FilmStyle.defaults.first,
                digitalZoom: 2.5,
              ),
            ),
          ),
        );

        final rawImageFinder = find.byType(RawImage);
        expect(rawImageFinder, findsOneWidget);

        final scaledTransforms = find.ancestor(
          of: rawImageFinder,
          matching: find.byWidgetPredicate((w) {
            if (w is! Transform) return false;
            return (w.transform.storage[0] - 2.5).abs() < 0.01;
          }),
        );
        expect(scaledTransforms, findsOneWidget);
      },
    );
  });

  group('KinetikCameraController native preview size, video persistence, and Gal error reporting', () {
    test('tracks previewWidth/Height across initialize, switchLens, and video recording, and persists recorded .mov', () async {
      SharedPreferences.setMockInitialValues({});

      final tempDir = await Directory.systemTemp.createTemp('kinetik_vid_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final tempMov = File('${tempDir.path}/temp_recording.mov');
      await tempMov.writeAsBytes(Uint8List.fromList([0, 1, 2, 3, 4, 5]));

      const methodChannel = MethodChannel('com.kinetik.camera/test_engine');
      const eventChannel = EventChannel('com.kinetik.camera/test_telemetry');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

      messenger.setMockMethodCallHandler(methodChannel, (call) async {
        switch (call.method) {
          case 'initialize':
            return <String, dynamic>{
              'textureId': 7,
              'previewWidth': 1200,
              'previewHeight': 1600,
              'activeLensId': 'back_wide',
              'lenses': <Map<String, dynamic>>[
                {
                  'id': 'back_wide',
                  'facing': 'back',
                  'role': 'wide',
                  'label': '1x',
                  'focalLengthMm': 4.2,
                  'equiv35mm': 24,
                  'zoomFactor': 1.0,
                  'supportsRaw': true,
                  'hasFlash': true,
                  'minFocusDistance': 10.0,
                },
                {
                  'id': 'front',
                  'facing': 'front',
                  'role': 'front',
                  'label': 'FRONT',
                  'focalLengthMm': 2.7,
                  'equiv35mm': 23,
                  'zoomFactor': 1.0,
                  'supportsRaw': false,
                  'hasFlash': false,
                  'minFocusDistance': 5.0,
                },
              ],
              'isoMin': 50,
              'isoMax': 3200,
              'exposureMinNs': 100000,
              'exposureMaxNs': 1000000000,
              'minFocusDistance': 10.0,
              'maxZoom': 8.0,
              'supportsRaw': true,
            };
          case 'switchLens':
            return <String, dynamic>{
              'textureId': 7,
              'previewWidth': 960,
              'previewHeight': 1280,
              'activeLensId': 'front',
              'lenses': const <Map<String, dynamic>>[],
              'isoMin': 50,
              'isoMax': 1600,
              'exposureMinNs': 100000,
              'exposureMaxNs': 500000000,
              'minFocusDistance': 5.0,
              'maxZoom': 4.0,
              'supportsRaw': false,
            };
          case 'stopVideoRecording':
            return <String, dynamic>{
              'path': tempMov.path,
              'durationMs': 1500,
            };
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(methodChannel, null));

      final exportedPaths = <String>[];
      final platform = CameraPlatform(
        methodChannel: methodChannel,
        eventChannel: eventChannel,
      );
      final controller = KinetikCameraController(
        platform: platform,
        galleryExporter: (path, {album, required isVideo}) async {
          exportedPaths.add(path);
        },
      );
      addTearDown(controller.dispose);

      await controller.initialize();
      expect(controller.isSyntheticMode, isFalse);
      expect(controller.previewWidth, 1200);
      expect(controller.previewHeight, 1600);

      await controller.switchLens('front');
      expect(controller.previewWidth, 960);
      expect(controller.previewHeight, 1280);

      // Switch to video and record (default 4K UHD -> 2160x3840 portrait)
      controller.setCaptureMode(CaptureMode.video);
      await controller.capturePhotoOrToggleVideo();
      expect(controller.state.isRecording, isTrue);
      expect(controller.previewWidth, 2160);
      expect(controller.previewHeight, 3840);

      await controller.capturePhotoOrToggleVideo();
      expect(controller.state.isRecording, isFalse);
      expect(controller.previewWidth, 960);
      expect(controller.previewHeight, 1280);

      // Temp .mov should have been persisted away from tempMov.path
      expect(controller.filmRoll, isNotEmpty);
      final videoEntry = controller.filmRoll.first;
      expect(videoEntry.isVideo, isTrue);
      expect(videoEntry.originalPath, isNot(tempMov.path));
      expect(videoEntry.originalPath, endsWith('.mov'));
      expect(await File(videoEntry.originalPath).exists(), isTrue);
      expect(exportedPaths, contains(videoEntry.originalPath));
    });

    testWidgets(
      'PhotoLabScreen reports truthful failure toast when Gal export throws',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});

        final jpeg = _createTinyJpeg();
        final origPath = await tester.runAsync(
          () => FileStore.instance.writeBytes('photos/test_gal_orig.jpg', jpeg),
        );
        final editPath = await tester.runAsync(
          () => FileStore.instance.writeBytes('photos/test_gal_edit.jpg', jpeg),
        );

        final entry = PhotoEntry(
          id: 'test_gal_1',
          mediaType: MediaType.photo,
          originalPath: origPath!,
          renderedPath: editPath!,
          capturedAt: DateTime(2026, 12, 6),
          lensLabel: '1x',
          width: 32,
          height: 24,
          recipe: const PhotoEditRecipe(styleId: 'zero', styleName: 'Zero'),
        );

        final controller = KinetikCameraController(
          galleryExporter: (path, {album, required isVideo}) async {
            throw Exception('PERMISSION_DENIED');
          },
        );
        addTearDown(controller.dispose);
        await tester.runAsync(() => controller.initialize());

        await tester.pumpWidget(
          MaterialApp(
            home: PhotoLabScreen(controller: controller, entry: entry),
          ),
        );
        final labDeadline = DateTime.now().add(const Duration(seconds: 10));
        while (find.byType(PhotoLabShaderPreview).evaluate().isEmpty) {
          if (DateTime.now().isAfter(labDeadline)) {
            fail('PhotoLabShaderPreview did not appear');
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        await tester.tap(find.text('Export to Gallery'));
        await tester.pump();
        final exportDeadline = DateTime.now().add(const Duration(seconds: 10));
        while (controller.lastGalleryExportError == null) {
          if (DateTime.now().isAfter(exportDeadline)) {
            fail('Gallery export error was not recorded');
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(controller.lastGalleryExportSucceeded, isFalse);
        expect(controller.lastGalleryExportError, contains('PERMISSION_DENIED'));
        expect(
          find.text(
            'Saved to Film Roll, but Photos library export failed — check Photos permission',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Exported full-res JPEG to Kinetik album'),
          findsNothing,
        );
      },
    );
  });

  group('iOS Settings & Onboarding fixes', () {
    testWidgets('SettingsScreen removes unimplemented Geotag EXIF Location toggle and shows Pro Mode / Filter Strip', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = KinetikCameraController();
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Geotag EXIF Location'), findsNothing);
      expect(find.text('Pro Mode'), findsOneWidget);
      expect(find.text('Show Filter Strip'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Embed Film Recipe EXIF'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Embed Film Recipe EXIF'), findsOneWidget);
    });

    testWidgets('OnboardingScreen skips Permission.sensors prompt on iOS', (WidgetTester tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final requestedPermissions = <int>[];
      const permChannel = MethodChannel('flutter.baseflow.com/permissions/methods');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(permChannel, (call) async {
        if (call.method == 'checkPermissionStatus') {
          return 0; // denied
        }
        if (call.method == 'requestPermissions') {
          final list = (call.arguments as List<dynamic>).cast<int>();
          requestedPermissions.addAll(list);
          return {for (final id in list) id: 1};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(permChannel, null));

      final controller = KinetikCameraController();
      addTearDown(controller.dispose);
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kinetik Camera'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('Camera & Photos Access'), findsOneWidget);
      final allowAccess = find.text('Allow Access');
      await tester.ensureVisible(allowAccess);
      await tester.tap(allowAccess);
      await tester.pumpAndSettle();

      // PermissionGroup.sensors == 12 in permission_handler_platform_interface
      expect(requestedPermissions, isNot(contains(12)));
      // Camera (1), Microphone (7), Photos (9) were requested
      expect(requestedPermissions, containsAll(<int>[1, 7, 9]));
    });

    testWidgets('OnboardingScreen renders with zero RenderFlex overflow across 320x568, 390x844, and 800x600', (WidgetTester tester) async {
      for (final size in const [Size(320, 568), Size(390, 844), Size(800, 600)]) {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        final capturedErrors = <FlutterErrorDetails>[];
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (FlutterErrorDetails details) {
          capturedErrors.add(details);
          originalOnError?.call(details);
        };

        final controller = KinetikCameraController();
        try {
          await tester.runAsync(() => controller.initialize());
          await tester.pumpWidget(
            MaterialApp(
              home: OnboardingScreen(controller: controller),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Kinetik Camera'), findsOneWidget);

          await tester.tap(find.text('Continue'));
          await tester.pumpAndSettle();
          expect(find.text('Camera & Photos Access'), findsOneWidget);
          expect(find.text('Start Shooting'), findsOneWidget);

          expect(
            capturedErrors,
            isEmpty,
            reason: 'Layout error in OnboardingScreen at $size',
          );
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          controller.dispose();
          FlutterError.onError = originalOnError;
          tester.view.reset();
        }
      }
    });

    test('FileStore remaps stale iOS container UUID paths to active FileStore directory', () async {
      final bytes = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final activePath = await FileStore.instance.writeBytes(
        'photos/test_remap.jpg',
        bytes,
      );
      addTearDown(() => FileStore.instance.deleteFile(activePath));

      const stalePath =
          '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/kinetik_camera/photos/test_remap.jpg';
      expect(await FileStore.instance.exists(stalePath), isTrue);
      expect(await FileStore.instance.readBytes(stalePath), equals(bytes));
      expect(FileStore.instance.imageProviderForPath(stalePath), isNotNull);
    });

    testWidgets(
      'CameraScreen VIDEO mode label and Filters button do not overlap at 390x844 and 320x568',
      (WidgetTester tester) async {
        for (final size in const [Size(390, 844), Size(320, 568)]) {
          SharedPreferences.setMockInitialValues({});
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final controller = KinetikCameraController();
          try {
            await tester.runAsync(() => controller.initialize());
            await tester.pumpWidget(
              MaterialApp(
                home: CameraScreen(controller: controller),
              ),
            );
            await tester.pumpAndSettle();

            final videoFinder = find.text('VIDEO');
            final filtersFinder = find.byTooltip('Filters');
            expect(videoFinder, findsOneWidget);
            expect(filtersFinder, findsOneWidget);

            final videoRect = tester.getRect(videoFinder);
            final filtersRect = tester.getRect(filtersFinder);
            expect(
              videoRect.overlaps(filtersRect),
              isFalse,
              reason:
                  'VIDEO ($videoRect) overlapped Filters ($filtersRect) at $size',
            );
            expect(
              filtersRect.left,
              greaterThan(videoRect.right),
              reason:
                  'Expected Filters ($filtersRect) to sit right of VIDEO ($videoRect) at $size',
            );
          } finally {
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            controller.dispose();
            tester.view.reset();
          }
        }
      },
    );
  });
}
