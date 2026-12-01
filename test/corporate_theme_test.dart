import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/theme/app_theme.dart';

double _lum(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  tearDown(() => AppColors.dark = false);

  test('accent colours are readable on white and on dark cards', () {
    for (final dark in [false, true]) {
      AppColors.dark = dark;
      final bg = dark ? AppColors.darkSurface : AppColors.surface;
      for (final c in [
        AppColors.primary,
        AppColors.success,
        AppColors.warning,
        AppColors.error,
        AppColors.purple,
        AppColors.cyan,
        for (final s in LeadStatus.values) s.color,
      ]) {
        expect(_contrast(c, bg), greaterThanOrEqualTo(4.5),
            reason: '$c on ${dark ? 'dark' : 'white'}');
      }
    }
  });

  test('light mode uses the deep navy family, dark mode lighter tints', () {
    AppColors.dark = false;
    expect(AppColors.primary, AppColors.primaryOnLight);
    AppColors.dark = true;
    expect(AppColors.primary, AppColors.primaryOnDark);
  });

  test('themes use Inter, white top bars and 8px corners', () {
    final light = appTheme();
    expect(light.textTheme.bodyMedium?.fontFamily, 'Inter');
    expect(light.appBarTheme.backgroundColor, AppColors.surface);
    expect(light.colorScheme.primary, AppColors.primaryOnLight);
    expect(AppColors.radiusMd, 8);
    final dark = appThemeDark();
    expect(dark.colorScheme.primary, AppColors.primaryOnDark);
  });

  test('Inter is bundled with the app', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      expect(File('assets/fonts/Inter-$w.ttf').existsSync(), isTrue, reason: w);
      expect(pubspec, contains('assets/fonts/Inter-$w.ttf'));
    }
  });
}
