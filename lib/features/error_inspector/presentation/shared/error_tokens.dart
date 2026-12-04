import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/log/error_event.dart';

/// The display word for an [ErrorSeverity].
String errorSeverityLabel(S loc, ErrorSeverity severity) {
  switch (severity) {
    case ErrorSeverity.fatal:
      return loc.errorsSeverityFatal;
    case ErrorSeverity.crash:
      return loc.errorsSeverityCrash;
    case ErrorSeverity.error:
      return loc.error;
    case ErrorSeverity.warning:
      return loc.warning;
    case ErrorSeverity.info:
      return loc.info;
  }
}

/// Maps an [ErrorSeverity] to its accent color. Fatal / crash use the
/// saturated red range so they always read as critical against the
/// neutral page chrome; warning / info borrow the log palette.
Color severityColor(ErrorSeverity severity) {
  switch (severity) {
    case ErrorSeverity.fatal:
      return Colors.red.shade900;
    case ErrorSeverity.crash:
      return Colors.red;
    case ErrorSeverity.error:
      return ColorTokens.logError;
    case ErrorSeverity.warning:
      return ColorTokens.logWarn;
    case ErrorSeverity.info:
      return ColorTokens.logInfo;
  }
}

/// Short, uppercase label for an [ErrorPlatform]. Used in badges, chips,
/// and the per-platform count cells in the info bar.
String platformLabel(S loc, ErrorPlatform platform) {
  switch (platform) {
    case ErrorPlatform.js:
      return 'JS';
    case ErrorPlatform.native:
      return loc.errorsPlatformNative;
    case ErrorPlatform.android:
      return 'Android';
    case ErrorPlatform.ios:
      return 'iOS';
  }
}

/// Stable per-platform accent color used for badges, filter chips, and
/// the info-bar dots. The four platforms map to four distinct hues so
/// they read unambiguously when several are stacked next to each other.
Color platformColor(ErrorPlatform platform) {
  switch (platform) {
    case ErrorPlatform.js:
      return Colors.blue;
    case ErrorPlatform.native:
      return Colors.purple;
    case ErrorPlatform.android:
      return Colors.green;
    case ErrorPlatform.ios:
      return Colors.orange;
  }
}

/// [platformColor] for glyphs, lifted in dark mode and deepened in light
/// mode so it holds 3:1 on the page.
Color platformInk(ErrorPlatform platform, {required bool isDark}) =>
    Color.lerp(
      platformColor(platform),
      isDark ? Colors.white : Colors.black,
      isDark ? 0.25 : 0.3,
    )!;

/// The glyph of an [ErrorPlatform]: code for JS, a chip for native code,
/// and the device glyphs the rest of the app gives Android and iOS.
IconData platformIcon(ErrorPlatform platform) => switch (platform) {
  ErrorPlatform.js => LucideIcons.braces,
  ErrorPlatform.native => LucideIcons.cpu,
  ErrorPlatform.android => platformLook('android', isDark: true).$1,
  ErrorPlatform.ios => platformLook('ios', isDark: true).$1,
};

/// The glyph of an [ErrorSeverity].
IconData severityIcon(ErrorSeverity severity) => switch (severity) {
  ErrorSeverity.fatal => LucideIcons.zap,
  ErrorSeverity.crash => LucideIcons.bomb,
  ErrorSeverity.error => LucideIcons.circleX,
  ErrorSeverity.warning => LucideIcons.triangleAlert,
  ErrorSeverity.info => LucideIcons.info,
};

/// [severityColor] for glyphs and text, 3:1 or better on the page in both
/// themes.
Color severityInk(ErrorSeverity severity, {required bool isDark}) {
  // Fatal's base red is so deep that on dark mode it needs lifting further
  // to hold 4.5:1 on its own tinted pill.
  final lift = isDark && severity == ErrorSeverity.fatal
      ? 0.5
      : (isDark ? 0.3 : 0.15);
  return Color.lerp(
    severityColor(severity),
    isDark ? Colors.white : Colors.black,
    lift,
  )!;
}
