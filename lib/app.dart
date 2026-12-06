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
            surface: const Color(0xFF111318),
            onSurface: const Color(0xFFF3F4F6),
          ),
          scaffoldBackgroundColor: const Color(0xFF0A0B0E),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF0D0E12),
            foregroundColor: Color(0xFFF3F4F6),
            elevation: 0,
            centerTitle: false,
          ),
          snackBarTheme: const SnackBarThemeData(
            backgroundColor: Color(0xFF1B1E26),
            contentTextStyle: TextStyle(color: Color(0xFFF3F4F6)),
            behavior: SnackBarBehavior.floating,
          ),
        );

        return MaterialApp(
          title: 'Kinetik Camera',
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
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
