import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kinetik_camera/app.dart';
import 'package:kinetik_camera/core/engine/camera_controller.dart';
import 'package:kinetik_camera/core/models/film_style.dart';
import 'package:kinetik_camera/core/models/shooting_state.dart';
import 'package:kinetik_camera/features/activity/activity_heatmap_screen.dart';
import 'package:kinetik_camera/features/camera/camera_screen.dart';
import 'package:kinetik_camera/features/camera/photo_review_overlay.dart';
import 'package:kinetik_camera/features/gallery/gallery_screen.dart';
import 'package:kinetik_camera/features/gallery/photo_viewer_screen.dart';
import 'package:kinetik_camera/features/onboarding/onboarding_screen.dart';
import 'package:kinetik_camera/features/photo_lab/photo_lab_screen.dart';
import 'package:kinetik_camera/features/settings/settings_screen.dart';
import 'package:kinetik_camera/features/studio/colorway_studio_screen.dart';
import 'package:kinetik_camera/features/styles/styles_manager_screen.dart';
import 'package:kinetik_camera/widgets/filter_preset_strip.dart';
import 'package:kinetik_camera/widgets/pro_control_tray.dart';
import 'package:kinetik_camera/widgets/shader_preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() predicate, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!predicate()) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('Condition not satisfied within $timeout');
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  testWidgets(
    'End-to-end onboarding, Easy & Pro camera controls, capture, gallery, viewer, photo lab, styles, settings, and studio screens',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final capturedErrors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        capturedErrors.add(details);
        originalOnError?.call(details);
      };
      addTearDown(() {
        FlutterError.onError = originalOnError;
      });

      final controller = KinetikCameraController();
      await tester.pumpWidget(KinetikApp(controller: controller));

      await waitUntil(tester, () => controller.isInitialized);
      await tester.pumpAndSettle();

      // 1. Clean 2-step OnboardingScreen -> lands on Easy Mode CameraScreen
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(CameraScreen), findsNothing);
      expect(find.text('Kinetik Camera'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Camera & Photos Access'), findsOneWidget);

      await tester.tap(find.text('Start Shooting'));
      await waitUntil(
        tester,
        () => controller.settings.hasCompletedOnboarding,
      );
      await tester.pumpAndSettle();

      expect(controller.settings.hasCompletedOnboarding, isTrue);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(CameraScreen), findsOneWidget);

      // Easy Mode defaults: ProControlTray hidden, FilterPresetStrip visible
      expect(controller.settings.proModeEnabled, isFalse);
      expect(controller.settings.showFiltersStrip, isTrue);
      expect(find.byType(ProControlTray), findsNothing);
      expect(find.byType(FilterPresetStrip), findsOneWidget);

      // 2. Tap a filter preset thumbnail in FilterPresetStrip -> changes controller.activeStyle
      final initialStyleId = controller.activeStyle.id;
      final portraInStrip = find.descendant(
        of: find.byType(FilterPresetStrip),
        matching: find.text('Portra 400'),
      );
      expect(portraInStrip, findsOneWidget);
      await tester.tap(portraInStrip);
      await tester.pumpAndSettle();
      expect(controller.activeStyle.id, isNot(initialStyleId));
      expect(controller.activeStyle.name, 'Portra 400');

      // 3. Tap PRO pill -> reveals ProControlTray -> switch AUTO -> M -> Tv -> Sv,
      //    tap ISO/WB/TINT/SHUTTER, drag horizontal scrubber -> updates ISO
      await tester.tap(find.byKey(const Key('camera_pro_toggle')));
      await tester.pumpAndSettle();
      expect(controller.settings.proModeEnabled, isTrue);
      expect(find.byType(ProControlTray), findsOneWidget);

      Finder proTrayText(String label) => find.descendant(
            of: find.byType(ProControlTray),
            matching: find.text(label),
          );

      expect(controller.state.exposureMode, ExposureMode.auto);
      expect(proTrayText('EV'), findsOneWidget);
      expect(proTrayText('SHUTTER'), findsOneWidget);
      expect(proTrayText('ISO'), findsOneWidget);
      expect(proTrayText('WB'), findsOneWidget);
      expect(proTrayText('TINT'), findsOneWidget);

      await tester.tap(proTrayText('M'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.manual);
      expect(proTrayText('EV'), findsNothing);
      expect(proTrayText('SHUTTER'), findsOneWidget);
      expect(proTrayText('ISO'), findsOneWidget);
      expect(proTrayText('WB'), findsOneWidget);
      expect(proTrayText('TINT'), findsOneWidget);

      await tester.tap(proTrayText('WB'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.wb);

      await tester.tap(proTrayText('TINT'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.tint);

      await tester.tap(proTrayText('SHUTTER'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.shutter);

      await tester.tap(proTrayText('Tv'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.shutterPriority);

      await tester.tap(proTrayText('Sv'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.isoPriority);

      await tester.tap(proTrayText('ISO'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.iso);

      // Drag horizontal tick-ruler scrubber -> updates ISO
      final isoBeforeScrub = controller.state.iso;
      final scrubberFinder = find.byKey(const Key('pro_scrubber_ruler'));
      expect(scrubberFinder, findsOneWidget);
      await tester.drag(scrubberFinder, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(controller.state.iso, isNot(isoBeforeScrub));

      await tester.tap(find.byKey(const Key('pro_mode_auto')));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.auto);

      // 4. Switch PHOTO <-> VIDEO -> verifies 4K & 24p controls appear when PRO is on
      expect(proTrayText('4K'), findsNothing);
      expect(proTrayText('24p'), findsNothing);

      await tester.tap(find.text('VIDEO'));
      await tester.pumpAndSettle();
      expect(controller.state.captureMode, CaptureMode.video);
      expect(proTrayText('4K'), findsOneWidget);
      expect(proTrayText('24p'), findsOneWidget);

      await tester.tap(find.text('PHOTO'));
      await tester.pumpAndSettle();
      expect(controller.state.captureMode, CaptureMode.photo);
      expect(proTrayText('4K'), findsNothing);
      expect(proTrayText('24p'), findsNothing);

      // 5. Tap Shutter -> captures photo -> PhotoReviewOverlay -> Keep
      expect(controller.isSyntheticMode, isTrue);
      expect(controller.filmRoll, isEmpty);

      await tester.tap(find.byKey(const Key('camera_shutter_button')));
      await tester.pump();
      await waitUntil(
        tester,
        () => controller.filmRoll.isNotEmpty && !controller.state.isCapturing,
      );
      await tester.pump();

      expect(controller.filmRoll.length, 1);
      expect(find.byType(PhotoReviewOverlay), findsOneWidget);
      expect(find.text('Keep'), findsOneWidget);
      expect(find.text('Photo Lab'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoReviewOverlay), findsNothing);

      // 6. Navigate to GalleryScreen
      await tester.tap(find.byKey(const Key('camera_gallery_button')));
      await tester.pumpAndSettle();

      expect(find.byType(GalleryScreen), findsOneWidget);
      expect(find.text('FILM ROLL'), findsOneWidget);
      expect(find.text('All (1)'), findsOneWidget);

      final capturedEntry = controller.filmRoll.first;
      expect(
        find.descendant(
          of: find.byType(GridView),
          matching: find.text(capturedEntry.recipe.styleName),
        ),
        findsOneWidget,
      );

      // 7. Open PhotoViewerScreen
      final firstPhotoCard = find
          .descendant(
            of: find.byType(GridView),
            matching: find.byType(GestureDetector),
          )
          .first;
      await tester.tap(firstPhotoCard);
      await tester.pumpAndSettle();

      expect(find.byType(PhotoViewerScreen), findsOneWidget);
      expect(find.textContaining('1 / 1'), findsOneWidget);
      expect(find.text('Develop in Photo Lab'), findsOneWidget);

      // 8. Open PhotoLabScreen and switch all 4 tabs
      await tester.tap(find.text('Develop in Photo Lab'));
      await tester.pump();
      await waitUntil(
        tester,
        () => find.byType(PhotoLabShaderPreview).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(find.byType(PhotoLabScreen), findsOneWidget);
      expect(find.text('PHOTO LAB'), findsOneWidget);
      expect(find.textContaining('Style Intensity'), findsOneWidget);

      await tester.tap(find.text('Light & Color'));
      await tester.pumpAndSettle();
      expect(find.text('Exposure'), findsOneWidget);
      expect(find.text('Contrast'), findsOneWidget);
      final tabScrollable = find.descendant(
        of: find.byType(PhotoLabScreen),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('Saturation'),
        120,
        scrollable: tabScrollable.first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Saturation'), findsOneWidget);

      await tester.tap(find.text('Film FX'));
      await tester.pumpAndSettle();
      expect(find.text('Grain Amount'), findsOneWidget);
      expect(find.text('Grain Size'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Vignette'),
        120,
        scrollable: tabScrollable.first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Vignette'), findsOneWidget);

      await tester.tap(find.text('Crop'));
      await tester.pumpAndSettle();
      expect(find.text('ASPECT RATIO'), findsOneWidget);
      expect(find.text('Flip Horizontal'), findsOneWidget);

      // Pop back to CameraScreen
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoViewerScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 9. Navigate to StylesManagerScreen via FilterPresetStrip 'Manage' button
      final manageFinder = find.descendant(
        of: find.byType(FilterPresetStrip),
        matching: find.text('Manage'),
      );
      expect(manageFinder, findsOneWidget);
      await tester.tap(manageFinder);
      await tester.pumpAndSettle();
      expect(find.byType(StylesManagerScreen), findsOneWidget);
      expect(find.text('FILM STYLES & LUTS'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 10. Navigate to SettingsScreen and check links to ColorwayStudioScreen & ActivityHeatmapScreen
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Pro Mode'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Respect Hardware Mute Switch'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Respect Hardware Mute Switch'), findsOneWidget);

      // Open ActivityHeatmapScreen from Settings
      await tester.scrollUntilVisible(
        find.text('Shooting Activity Log'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shooting Activity Log'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityHeatmapScreen), findsOneWidget);
      expect(find.text('SHOOTING LOG & STREAKS'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      // Open ColorwayStudioScreen from Settings
      await tester.scrollUntilVisible(
        find.text('Accent Theme'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accent Theme'));
      await tester.pumpAndSettle();
      expect(find.byType(ColorwayStudioScreen), findsOneWidget);
      expect(find.text('COLORWAY STUDIO'), findsOneWidget);

      await tester.tap(find.text('Graphite Pro'));
      await tester.pumpAndSettle();
      expect(controller.activeColorway.id, 'graphite_pro');

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('100% On-Device — Zero Cloud, Zero Ads, Zero Tracking'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.text('100% On-Device — Zero Cloud, Zero Ads, Zero Tracking'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 11. Clean widget tree & controller disposal
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      controller.dispose();

      expect(
        capturedErrors,
        isEmpty,
        reason:
            'Expected zero RenderFlex overflow or framework errors, got: ${capturedErrors.map((e) => e.exceptionAsString()).join('\n')}',
      );
    },
  );

  testWidgets(
    'Responsive layout check across compact (320x568) and wide (800x600) viewports in Easy and Pro modes with zero RenderFlex overflow',
    (WidgetTester tester) async {
      for (final size in const [Size(320, 568), Size(800, 600)]) {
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
          await tester.pumpWidget(KinetikApp(controller: controller));
          await waitUntil(tester, () => controller.isInitialized);
          await tester.pumpAndSettle();

          expect(find.byType(OnboardingScreen), findsOneWidget);

          await tester.runAsync(() => controller.completeOnboarding());
          await tester.pumpAndSettle();
          expect(find.byType(CameraScreen), findsOneWidget);
          expect(find.byType(ProControlTray), findsNothing);

          // Toggle PRO mode on at this viewport size too
          await tester.tap(find.byKey(const Key('camera_pro_toggle')));
          await tester.pumpAndSettle();
          expect(find.byType(ProControlTray), findsOneWidget);

          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          expect(
            capturedErrors,
            isEmpty,
            reason:
                'Layout error at viewport $size: ${capturedErrors.map((e) => e.exceptionAsString()).join('\n')}',
          );
        } finally {
          controller.dispose();
          FlutterError.onError = originalOnError;
          tester.view.reset();
        }
      }
    },
  );

  testWidgets(
    'KinetikApp self-owned controller initializes and disposes cleanly',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const KinetikApp());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'LiveCameraShaderPreview renders direct Texture without ImageFiltered/ColorFiltered when useNativeLiveLook is true and toggles peaking cleanly',
    (WidgetTester tester) async {
      final capturedErrors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        capturedErrors.add(details);
        originalOnError?.call(details);
      };
      addTearDown(() {
        FlutterError.onError = originalOnError;
      });

      var peakingEnabled = false;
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
                  style: FilmStyle.defaults.first,
                  peakingEnabled: peakingEnabled,
                  zebraEnabled: false,
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(Texture), findsOneWidget);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(ColorFiltered), findsNothing);

      setHostState(() => peakingEnabled = true);
      await tester.pump();

      expect(find.byType(Texture), findsOneWidget);
      expect(
        find.byType(ImageFiltered).evaluate().isNotEmpty ||
            find.byType(ColorFiltered).evaluate().isNotEmpty,
        isTrue,
      );
      expect(capturedErrors, isEmpty);
    },
  );
}
