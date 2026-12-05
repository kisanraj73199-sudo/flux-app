import 'package:flutter/material.dart';

class FluxTheme {
  static const Color accent = Color(0xFF6C63FF);
  static const Color accentGlow = Color(0xFF00E5FF);

  static ThemeData get darkTheme => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF0A0B10),
    colorScheme: const ColorScheme.dark(
      primary: accent,
      secondary: accentGlow,
      surface: Color(0xFF141622),
    ),
    useMaterial3: true,
  );

  static ThemeData get lightTheme => ThemeData(
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF3F5FA),
    colorScheme: const ColorScheme.light(
      primary: accent,
      secondary: accentGlow,
      surface: Colors.white,
    ),
    useMaterial3: true,
  );
}
