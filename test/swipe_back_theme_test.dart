import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';

void main() {
  test('pages slide back on iPhone and preview back on Android', () {
    for (final brightness in Brightness.values) {
      final builders = brandTheme(
        brightness: brightness,
      ).pageTransitionsTheme.builders;
      expect(
        builders[TargetPlatform.iOS],
        isA<CupertinoPageTransitionsBuilder>(),
      );
      expect(
        builders[TargetPlatform.android],
        isA<PredictiveBackPageTransitionsBuilder>(),
      );
    }
  });

  test('Android hands the back gesture to the app for its preview', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final application = RegExp(
      r'<application\b[^>]*>',
    ).firstMatch(manifest)!.group(0)!;
    expect(application, contains('android:enableOnBackInvokedCallback="true"'));
  });
}
