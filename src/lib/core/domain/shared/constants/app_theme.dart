import 'package:flutter/material.dart';

enum UiDensity { system, compact, normal, large, larger }

extension UiDensityExtension on UiDensity {
  double get multiplier {
    return AppTheme.uiDensityMultipliers[this] ?? 1.0;
  }
}

class AppTheme {
  // Colors — Editorial Warm Paper (Style C) default terracotta ink & stationery chart palette
  static const Color primaryColor = Color(0xFFC85A32);

  static const Color chartColor1 = Color(0xFFC85A32);
  static const Color chartColor2 = Color(0xFF2F6F4E);
  static const Color chartColor3 = Color(0xFFD4A359);
  static const Color chartColor4 = Color(0xFF7C7062);
  static const Color chartColor5 = Color(0xFF8F4A6A);
  static const Color chartColor6 = Color(0xFF3B7A8C);
  static const Color chartColor7 = Color(0xFF9A6B3F);
  static const Color chartColor8 = Color(0xFF5D6B5E);
  static const Color chartColor9 = Color(0xFFB3743D);
  static const Color chartColor10 = Color(0xFF546072);

  // UI Density Settings
  static const UiDensity defaultUiDensity = UiDensity.system;

  static const Map<UiDensity, double> uiDensityMultipliers = {
    UiDensity.compact: 0.8,
    UiDensity.normal: 1.0,
    UiDensity.large: 1.2,
    UiDensity.larger: 1.4,
  };
}
