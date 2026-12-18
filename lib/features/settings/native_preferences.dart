import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final nativePreferences = NativePreferences();

class NativePreferences extends ChangeNotifier {
  ThemeMode mode = ThemeMode.system;
  Locale koreanLocale = const Locale('ko');

  /// The region last picked on the signed-out first run (KR, UK or PH), so it opens on it again.
  String? market;
  Future<void> restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      mode = ThemeMode.values.firstWhere(
        (x) => x.name == p.getString('appearance'),
        orElse: () => ThemeMode.system,
      );
      koreanLocale = Locale(p.getString('kr-language') == 'en' ? 'en' : 'ko');
      market = p.getString('onboarding-market') ?? market;
      notifyListeners();
    } catch (_) {
      /* Default preferences are usable when storage is unavailable. */
    }
  }

  Future<void> setMarket(String value) async {
    market = value;
    try {
      await (await SharedPreferences.getInstance()).setString(
        'onboarding-market',
        value,
      );
    } catch (_) {
      /* Remembered for this run only when storage is unavailable. */
    }
  }

  Future<void> setMode(ThemeMode value) async {
    await (await SharedPreferences.getInstance()).setString(
      'appearance',
      value.name,
    );
    mode = value;
    notifyListeners();
  }

  Future<void> setLanguage(String value) async {
    await (await SharedPreferences.getInstance()).setString(
      'kr-language',
      value,
    );
    koreanLocale = Locale(value);
    notifyListeners();
  }
}
