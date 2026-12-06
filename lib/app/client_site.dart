import 'package:flutter/foundation.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

Uri clientSite(String? tenant, [String path = '/']) {
  if (!const {'KR', 'UK', 'PH'}.contains(tenant)) {
    throw StateError('Select a supported client market.');
  }
  const tier = String.fromEnvironment('CLIENT_WEB_TIER', defaultValue: 'dev');
  final suffix = switch (tier) {
    'production' => '',
    'dev' => '-dev',
    _ => throw StateError('Unsupported client environment.'),
  };
  return Uri.https(
    '${tenant!.toLowerCase()}-client$suffix.ilovelawyer.com',
    path,
  );
}

Future<void> openOnClient(
  BuildContext context,
  Future<bool> Function(Uri) launch,
  Uri uri,
) async {
  try {
    if (await launch(uri)) return;
  } catch (_) {
    /* User can retry. */
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context)!.siteFailed)),
    );
  }
}

/// The disposable emulator stack serves the existing web file proxy locally.
/// Release builds always use the client site selected for the signed-in market.
Uri originalSite(String? tenant) {
  final site = clientSite(tenant);
  const local = String.fromEnvironment('MOBILE_LOCAL_FILE_PROXY');
  if (!kDebugMode || local.isEmpty) return site;
  final uri = Uri.parse(local);
  if (uri.scheme != 'http' ||
      !const {'localhost', '127.0.0.1', '10.0.2.2', '::1'}.contains(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    throw StateError('Use a loopback origin for the local file proxy.');
  }
  return uri;
}
