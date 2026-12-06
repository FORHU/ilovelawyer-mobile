import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final nativePreferences = NativePreferences();

class NativePreferences extends ChangeNotifier {
  ThemeMode mode = ThemeMode.system;
  Locale koreanLocale = const Locale('ko');
  Future<void> restore() async {
    try {
      final p = await SharedPreferences.getInstance();
      mode = ThemeMode.values.firstWhere(
        (x) => x.name == p.getString('appearance'),
        orElse: () => ThemeMode.system,
      );
      koreanLocale = Locale(p.getString('kr-language') == 'en' ? 'en' : 'ko');
      notifyListeners();
    } catch (_) {
      /* Default preferences are usable when storage is unavailable. */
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
