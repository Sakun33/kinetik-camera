import 'package:material_ui/material_ui.dart';

import 'core/engine/camera_controller.dart';
import 'features/camera/camera_screen.dart';
import 'features/onboarding/onboarding_screen.dart';

class KinetikApp extends StatefulWidget {
  const KinetikApp({super.key, this.controller});

  final KinetikCameraController? controller;

  @override
  State<KinetikApp> createState() => _KinetikAppState();
}

class _KinetikAppState extends State<KinetikApp> {
  late final KinetikCameraController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? KinetikCameraController();
    _controller.initialize();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final colorway = _controller.activeColorway;
        final accent = colorway.accentColor;

        final theme = ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.dark(
            primary: accent,
            secondary: accent,
            surface: const Color(0xFF141518),
            onSurface: const Color(0xFFF5F5F7),
          ),
          scaffoldBackgroundColor: const Color(0xFF000000),
          canvasColor: const Color(0xFF000000),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF000000),
            foregroundColor: Color(0xFFF5F5F7),
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: false,
            titleTextStyle: TextStyle(
              color: Color(0xFFF5F5F7),
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
          textTheme: const TextTheme(
            headlineSmall: TextStyle(
              color: Color(0xFFF5F5F7),
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
            titleMedium: TextStyle(
              color: Color(0xFFF5F5F7),
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
            bodyMedium: TextStyle(
              color: Color(0xFFE5E5EA),
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
            bodySmall: TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 12,
              fontWeight: FontWeight.w400,
            ),
          ),
          snackBarTheme: const SnackBarThemeData(
            backgroundColor: Color(0xFF1C1C1E),
            contentTextStyle: TextStyle(color: Color(0xFFF5F5F7)),
            behavior: SnackBarBehavior.floating,
          ),
        );

        return MaterialApp(
          title: 'Kinetik Camera',
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _controller.settings.hasCompletedOnboarding
                ? CameraScreen(
                    key: const ValueKey('kinetik_camera_screen'),
                    controller: _controller,
                  )
                : OnboardingScreen(
                    key: const ValueKey('kinetik_onboarding_screen'),
                    controller: _controller,
                  ),
          ),
        );
      },
    );
  }
}
