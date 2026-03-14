import 'package:flutter/material.dart';

/// Claude-inspired warm color scheme
/// Warm beige backgrounds with coral orange accents
class ClaudeTheme {
  // Primary colors - Claude signature coral orange
  static const Color coral = Color(0xFFE97754);
  static const Color coralLight = Color(0xFFF2B8A5);
  static const Color coralDark = Color(0xFFD86942);

  // Secondary warm oranges
  static const Color apricot = Color(0xFFF67B57);
  static const Color tangerine = Color(0xFFFF9F6C);
  static const Color sunset = Color(0xFFFFB088);

  // Backgrounds - warm beige and cream
  static const Color cream = Color(0xFFFAF7F2);
  static const Color creamLight = Color(0xFFFDF8F3);
  static const Color vanilla = Color(0xFFF5EDE4);
  static const Color latte = Color(0xFFEADDCD);
  static const Color sand = Color(0xFFE8DDD3);

  // Text - warm dark tones
  static const Color charcoal = Color(0xFF3D3428);
  static const Color warmGray = Color(0xFF5A4A42);
  static const Color stone = Color(0xFF78716C);

  // Cards and surfaces
  static const Color paperWhite = Color(0xFFFFFFFF);
  static const Color warmWhite = Color(0xFFFAF3E8);
  static const Color softBeige = Color(0xFFFDF6EC);

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.light(
        primary: coral,
        secondary: apricot,
        tertiary: tangerine,
        surface: cream,
        onPrimary: paperWhite,
        onSecondary: paperWhite,
        onTertiary: charcoal,
        onSurface: charcoal,
        onError: paperWhite,
      ),
      scaffoldBackgroundColor: cream,

      // App bar theme
      appBarTheme: const AppBarTheme(
        backgroundColor: cream,
        foregroundColor: charcoal,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: charcoal,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.5,
        ),
        iconTheme: IconThemeData(color: charcoal),
      ),

      // Card theme with soft shadows
      cardTheme: CardThemeData(
        color: paperWhite,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        shadowColor: const Color(0x1A000000),
      ),

      // Input decoration
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: warmWhite,
        hintStyle: TextStyle(
          color: stone,
          fontSize: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: sand, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: coral, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: coral, width: 1),
        ),
      ),

      // Elevated button
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: coral,
          foregroundColor: paperWhite,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),

      // Text button
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: apricot,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // FAB
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: coral,
        foregroundColor: paperWhite,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),

      // List tile
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}

/// Animation utilities for smooth transitions
class ClaudeAnimations {
  static const Duration fast = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 350);
  static const Duration slow = Duration(milliseconds: 500);
  static const Duration extraSlow = Duration(milliseconds: 800);

  static Curve easeOut = Curves.easeOutQuart;
  static Curve easeInOut = Curves.easeInOutCubic;
  static Curve bounce = Curves.easeOutBack;
}

/// Custom widgets for Claude aesthetic
class ClaudeCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? backgroundColor;

  const ClaudeCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.onTap,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: padding ?? const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: backgroundColor ?? ClaudeTheme.paperWhite,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 20,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }
}

class ClaudeIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const ClaudeIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor ?? ClaudeTheme.sand,
        shape: BoxShape.circle,
      ),
      child: IconButton(
        icon: Icon(icon, size: 20),
        color: foregroundColor ?? ClaudeTheme.charcoal,
        onPressed: onPressed,
      ),
    );
  }
}
