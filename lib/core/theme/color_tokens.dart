import 'package:flutter/material.dart';

class ColorTokens {
  // Brand colors
  static const Color primary = Color(0xFF6C5CE7);
  static const Color primaryLight = Color(0xFF8B7EF0);
  static const Color primaryDark = Color(0xFF5A4BD1);

  static const Color secondary = Color(0xFF00CEC9);
  static const Color secondaryLight = Color(0xFF55EFC4);

  static const Color accent = Color(0xFFFD79A8);

  // Semantic colors
  static const Color success = Color(0xFF00B894);
  static const Color warning = Color(0xFFFDAA5E);
  static const Color error = Color(0xFFFF6B6B);
  static const Color info = Color(0xFF74B9FF);

  // HTTP method colors
  static const Color httpGet = Color(0xFF00B894);
  static const Color httpPost = Color(0xFF6C5CE7);
  static const Color httpPut = Color(0xFFFDAA5E);
  static const Color httpPatch = Color(0xFF00CEC9);
  static const Color httpDelete = Color(0xFFFF6B6B);

  // Log level colors
  static const Color logDebug = Color(0xFF636E72);
  static const Color logInfo = Color(0xFF74B9FF);
  static const Color logWarn = Color(0xFFFDAA5E);
  static const Color logError = Color(0xFFFF6B6B);

  // Status code colors
  static Color statusCodeColor(int code) {
    if (code <= 0) return error;
    if (code < 200) return info;
    if (code < 300) return success;
    if (code < 400) return warning;
    return error;
  }

  // Surface colors — dark theme
  static const Color darkSurface = Color(0xFF0D1117);
  static const Color darkBackground = Color(0xFF161B22);
  static const Color darkNeutral = Color(0xFF1F2328);

  // Surface colors — light theme
  static const Color lightSurface = Color(0xFFF6F8FA);
  static const Color lightBackground = Color(0xFFE6EDF3);

  // Chart / data-visualization colors
  static const Color chartRed = Color(0xFFEF4444);
  static const Color chartGreen = Color(0xFF10B981);
  static const Color chartAmber = Color(0xFFF59E0B);
  static const Color chartBlue = Color(0xFF3B82F6);

  // Selection highlight colors
  static Color selectedBg(bool isDark) => isDark
      ? const Color(0xFF0D9488).withValues(alpha: 0.18) // teal
      : const Color(0xFF0EA5E9).withValues(alpha: 0.12); // sky blue

  static Color selectedBorder(bool isDark) => isDark
      ? const Color(0xFF0D9488).withValues(alpha: 0.5)
      : const Color(0xFF0EA5E9).withValues(alpha: 0.4);

  static const Color selectedAccent = Color(0xFF0D9488); // teal for left bar

  static Color httpMethodColor(String method) {
    switch (method.toUpperCase()) {
      case 'GET':
        return httpGet;
      case 'POST':
        return httpPost;
      case 'PUT':
        return httpPut;
      case 'PATCH':
        return httpPatch;
      case 'DELETE':
        return httpDelete;
      default:
        return info;
    }
  }

  /// Hairline border color for the current theme — divider with reduced
  /// alpha so it stays subtle on both light and dark surfaces.
  static Color hairline(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08);
  }

  /// Secondary text and icons. Grey 500 reads well on the dark surfaces
  /// but is 2.7:1 on white, so light mode uses [mutedTextLight].
  static Color mutedText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF9E9E9E)
          : mutedTextLight;

  /// The chrome's light muted text: ≥ 4.5:1 on every light surface.
  static const Color mutedTextLight = Color(0xFF59636E);

  /// Stable color per Flutter widget kind — hash-based palette picker
  /// so the same widget name always maps to the same chip color.
  static Color widgetKindColor(String name) {
    final palette = const [
      Color(0xFF6C5CE7),
      Color(0xFF00B894),
      Color(0xFF74B9FF),
      Color(0xFFFDAA5E),
      Color(0xFF00CEC9),
      Color(0xFFFF6B6B),
      Color(0xFFE17055),
      Color(0xFFFDCB6E),
      Color(0xFF0984E3),
      Color(0xFF55EFC4),
    ];
    var h = 0;
    for (final code in name.codeUnits) {
      h = (h * 31 + code) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }
}
