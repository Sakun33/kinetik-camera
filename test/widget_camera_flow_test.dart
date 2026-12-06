import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kinetik_camera/app.dart';
import 'package:kinetik_camera/core/engine/camera_controller.dart';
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
import 'package:kinetik_camera/widgets/knurled_dial.dart';
import 'package:kinetik_camera/widgets/shader_preview.dart';
import 'package:kinetik_camera/widgets/shutter_button.dart';
import 'package:kinetik_camera/widgets/tactile_switch.dart';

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
    'End-to-end onboarding, tactile camera controls, synthetic capture, gallery, viewer, photo lab, and studio screens',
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

      // 1. OnboardingScreen -> step through 3 steps -> lands on CameraScreen
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(find.byType(CameraScreen), findsNothing);
      expect(
        find.text('KINETIK — Tactile Pro Photography & Cinema'),
        findsOneWidget,
      );

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Hardware & Darkroom Access'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Select Starter Colorway'), findsOneWidget);

      await tester.tap(find.text('Start Shooting'));
      await waitUntil(
        tester,
        () => controller.settings.hasCompletedOnboarding,
      );
      await tester.pumpAndSettle();

      expect(controller.settings.hasCompletedOnboarding, isTrue);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(CameraScreen), findsOneWidget);

      // 2. Spin Style KnurledDial -> changes controller.activeStyle
      final initialStyleId = controller.activeStyle.id;
      final styleDialFinder = find.byWidgetPredicate(
        (w) => w is KnurledDial && w.axis == Axis.horizontal,
      );
      expect(styleDialFinder, findsOneWidget);

      await tester.drag(styleDialFinder, const Offset(64, 0));
      await tester.pumpAndSettle();
      expect(controller.activeStyle.id, isNot(initialStyleId));

      // 3. Switch Exposure Mode (A -> M -> Tv -> Sv) -> interactive SHUTTER/ISO/WB/TINT pills
      Finder oledPillText(String label) => find.descendant(
            of: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_OledParamPill',
            ),
            matching: find.text(label),
          );
      Finder switchStopText(String label) => find.descendant(
            of: find.byType(TactileToggleSwitch),
            matching: find.text(label),
          );

      expect(controller.state.exposureMode, ExposureMode.auto);
      expect(oledPillText('EV'), findsOneWidget);
      expect(oledPillText('SHUTTER'), findsOneWidget);
      expect(oledPillText('ISO'), findsOneWidget);
      expect(oledPillText('WB'), findsOneWidget);
      expect(oledPillText('TINT'), findsOneWidget);

      await tester.tap(switchStopText('M'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.manual);
      expect(oledPillText('EV'), findsNothing);
      expect(oledPillText('SHUTTER'), findsOneWidget);
      expect(oledPillText('ISO'), findsOneWidget);
      expect(oledPillText('WB'), findsOneWidget);
      expect(oledPillText('TINT'), findsOneWidget);

      await tester.tap(oledPillText('ISO'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.iso);

      await tester.tap(oledPillText('WB'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.wb);

      await tester.tap(oledPillText('TINT'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.tint);

      await tester.tap(oledPillText('SHUTTER'));
      await tester.pumpAndSettle();
      expect(controller.state.activeDialParam, ActiveDialParam.shutter);

      await tester.tap(switchStopText('Tv'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.shutterPriority);
      expect(oledPillText('SHUTTER'), findsOneWidget);
      expect(oledPillText('ISO'), findsOneWidget);
      expect(oledPillText('WB'), findsOneWidget);
      expect(oledPillText('TINT'), findsOneWidget);

      await tester.tap(switchStopText('Sv'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.isoPriority);
      expect(oledPillText('SHUTTER'), findsOneWidget);
      expect(oledPillText('ISO'), findsOneWidget);
      expect(oledPillText('WB'), findsOneWidget);
      expect(oledPillText('TINT'), findsOneWidget);

      // Spin vertical Action KnurledDial while ISO is active
      final isoBeforeSpin = controller.state.iso;
      final actionDialFinder = find.byWidgetPredicate(
        (w) => w is KnurledDial && w.axis == Axis.vertical,
      );
      expect(actionDialFinder, findsOneWidget);
      await tester.drag(actionDialFinder, const Offset(0, -64));
      await tester.pumpAndSettle();
      expect(controller.state.iso, isNot(isoBeforeSpin));

      // Return to Auto mode
      await tester.tap(switchStopText('A'));
      await tester.pumpAndSettle();
      expect(controller.state.exposureMode, ExposureMode.auto);

      // 4. Switch PHOTO -> VIDEO -> shows 4K / 24p controls
      expect(find.text('4K'), findsNothing);
      expect(find.text('24p'), findsNothing);

      await tester.tap(switchStopText('VIDEO'));
      await tester.pumpAndSettle();
      expect(controller.state.captureMode, CaptureMode.video);
      expect(find.text('4K'), findsOneWidget);
      expect(find.text('24p'), findsOneWidget);

      await tester.tap(switchStopText('PHOTO'));
      await tester.pumpAndSettle();
      expect(controller.state.captureMode, CaptureMode.photo);
      expect(find.text('4K'), findsNothing);
      expect(find.text('24p'), findsNothing);

      // 5. Tap TactileShutterButton in synthetic sensor mode -> captures photo & shows PhotoReviewOverlay
      expect(controller.isSyntheticMode, isTrue);
      expect(controller.filmRoll, isEmpty);

      await tester.tap(find.byType(TactileShutterButton));
      await tester.pump();
      await waitUntil(
        tester,
        () => controller.filmRoll.isNotEmpty && !controller.state.isCapturing,
      );
      await tester.pump();

      expect(controller.filmRoll.length, 1);
      expect(find.byType(PhotoReviewOverlay), findsOneWidget);
      expect(find.text('CONTACT PRINT'), findsOneWidget);
      expect(find.text('Keep'), findsOneWidget);
      expect(find.text('Photo Lab'), findsOneWidget);

      // Dismiss PhotoReviewOverlay cleanly via 'Keep'
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoReviewOverlay), findsNothing);

      // 6. Navigate to GalleryScreen and verify captured photo card
      final filmRollThumbFinder = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_FilmRollThumbnailWindow',
      );
      expect(filmRollThumbFinder, findsOneWidget);
      await tester.tap(filmRollThumbFinder);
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

      // Pop PhotoLabScreen -> PhotoViewerScreen -> GalleryScreen -> CameraScreen
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(PhotoViewerScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(GalleryScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 9. Navigate to StylesManagerScreen via Style popover
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Styles Manager & Import .cube LUT'), findsOneWidget);

      await tester.tap(find.text('Styles Manager & Import .cube LUT'));
      await tester.pumpAndSettle();
      expect(find.byType(StylesManagerScreen), findsOneWidget);
      expect(find.text('FILM STYLES & LUTS'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 10. Navigate to ColorwayStudioScreen
      await tester.tap(find.byTooltip('Colorway Studio'));
      await tester.pumpAndSettle();
      expect(find.byType(ColorwayStudioScreen), findsOneWidget);
      expect(find.text('COLORWAY STUDIO'), findsOneWidget);
      expect(find.text('PRESETS & SAVED SKINS'), findsOneWidget);
      expect(find.text('CUSTOM MIXER'), findsOneWidget);

      await tester.tap(find.text('Graphite Pro'));
      await tester.pumpAndSettle();
      expect(controller.activeColorway.id, 'graphite_pro');

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 11. Navigate to ActivityHeatmapScreen
      await tester.tap(find.byTooltip('Activity Heatmap'));
      await tester.pumpAndSettle();
      expect(find.byType(ActivityHeatmapScreen), findsOneWidget);
      expect(find.text('SHOOTING LOG & STREAKS'), findsOneWidget);
      expect(find.text('52-WEEK CONTRIBUTION GRID'), findsOneWidget);
      expect(find.text('TOTAL SHOTS'), findsOneWidget);
      expect(find.text('1 day'), findsWidgets);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(CameraScreen), findsOneWidget);

      // 12. Navigate to SettingsScreen
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('KINETIK SETTINGS'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Respect Hardware Mute Switch'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Respect Hardware Mute Switch'), findsOneWidget);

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

      // 13. Clean widget tree & controller disposal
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
    'Responsive layout check across compact (320x568) and wide (800x600) viewports with zero RenderFlex overflow',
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

          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          expect(
            capturedErrors,
            isEmpty,
            reason: 'Layout error at viewport $size',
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
}
