import 'dart:async';

import 'package:ilovelawyer_mobile/design_system/orb.dart';

/// Runs before every test file: orbs hold still, so screens that show one can settle. A test of
/// the orb's own motion sets [Orb.moves] back to true.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Orb.moves = false;
  await testMain();
}
