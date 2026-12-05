import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/color_tokens.dart';

/// How alarming a duration of [ms] milliseconds is.
Color benchmarkDurationColor(double ms) {
  if (ms < 100) return ColorTokens.success;
  if (ms < 500) return ColorTokens.chartAmber;
  if (ms < 1000) return ColorTokens.chartRed;
  return const Color(0xFFDC2626);
}
