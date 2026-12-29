import 'dart:async';

import 'package:ilovelawyer_mobile/design_system/orb.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_canvas.dart';

/// Runs before every test file: orbs and the map's dots hold still, so screens that show one can
/// settle. A test of their own motion sets [Orb.moves] or [GraphCanvas.moves] back to true.
/// The Interview's scope chip (on in the app) starts off too, so chat tests send plain
/// messages; the scope's own tests turn [CaseInterview.scopeOffered] on.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Orb.moves = false;
  GraphCanvas.moves = false;
  CaseInterview.scopeOffered = false;
  await testMain();
}
