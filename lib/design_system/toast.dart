import 'package:flutter/material.dart';

import 'theme.dart';

/// Shows the Talk & Snap toast: a short dark note at the bottom, such as
/// "Saved to your case". Screen readers announce it. A new toast replaces the
/// one on screen instead of queueing behind it.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showToast(
  BuildContext context,
  String message, {
  Duration duration = const Duration(milliseconds: 2600),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;
  final b = Brand.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  messenger.hideCurrentSnackBar();
  return messenger.showSnackBar(
    SnackBar(
      key: const Key('toast'),
      content: Text(
        message,
        style: TextStyle(
          color: dark ? b.onInverse : Colors.white,
          fontSize: 13,
          height: 1.35,
        ),
      ),
      backgroundColor: dark ? b.inverse : ink,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      duration: duration,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
