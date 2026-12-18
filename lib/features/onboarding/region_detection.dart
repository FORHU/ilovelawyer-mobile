import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/services.dart';

import '../landing/client_handoff.dart';

/// The region the phone is in, from what it knows without asking for a permission or going
/// online, so the first run can start on it. KR, PH or UK; anywhere else starts on UK.
///
/// The first signal that says where the phone is decides:
/// 1. the mobile network it's on (Android), the country of the cell tower;
/// 2. its time zone, set from the network unless changed by hand (Asia/Seoul, Asia/Manila,
///    Europe/London);
/// 3. its region setting (Korea, the Philippines, the United Kingdom), when neither of
///    those is known.
/// A signal that names another country means the phone is elsewhere: UK, without asking the
/// next one.
Market marketFromSignals({String? network, String? timeZone, Locale? locale}) {
  final byNetwork = network?.trim().toUpperCase() ?? '';
  if (byNetwork.isNotEmpty) return _byCountry[byNetwork] ?? Market.uk;
  final zone = timeZone?.trim() ?? '';
  if (zone.isNotEmpty && !_noPlace(zone)) {
    return _byTimeZone[zone] ?? Market.uk;
  }
  final region = locale?.countryCode?.toUpperCase() ?? '';
  return _byCountry[region] ?? Market.uk;
}

const _byCountry = {'KR': Market.kr, 'PH': Market.ph, 'GB': Market.uk};

const _byTimeZone = {
  'Asia/Seoul': Market.kr,
  'ROK': Market.kr,
  'Asia/Manila': Market.ph,
  'Europe/London': Market.uk,
  'Europe/Belfast': Market.uk,
  'GB': Market.uk,
  'GB-Eire': Market.uk,
};

/// Zones that are a clock, not a place, as on an emulator or a phone set to UTC.
bool _noPlace(String zone) =>
    zone == 'UTC' ||
    zone == 'GMT' ||
    zone == 'Universal' ||
    zone == 'Zulu' ||
    zone.startsWith('Etc/');

const regionChannel = MethodChannel('ilovelawyer/region');

/// Asks the phone for its signals ([regionChannel] "signals": network, timeZone) and decides.
/// Where the phone can't say, as in a test or on the web, its region setting decides.
Future<Market> detectMarket({
  MethodChannel channel = regionChannel,
  Locale? locale,
}) async {
  final setting = locale ?? PlatformDispatcher.instance.locale;
  try {
    // The app's own handler answers at once; where there's none, this throws.
    final signals = await channel.invokeMapMethod<String, Object?>('signals');
    return marketFromSignals(
      network: signals?['network'] as String?,
      timeZone: signals?['timeZone'] as String?,
      locale: setting,
    );
  } catch (_) {
    return marketFromSignals(locale: setting);
  }
}
