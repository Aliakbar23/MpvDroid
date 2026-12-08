import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const MpvDroidApp());
}

class MpvDroidApp extends StatelessWidget {
  const MpvDroidApp({super.key});

  @override
  Widget build(BuildContext context) {
    const background = Color(0xFF0D0F12);
    const surface = Color(0xFF161A20);
    const accent = Color(0xFF4F8EF7);

    return MaterialApp(
      title: 'MpvDroid',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: background,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          secondary: accent,
          surface: surface,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: background,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: surface,
          indicatorColor: accent.withValues(alpha: 0.2),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
