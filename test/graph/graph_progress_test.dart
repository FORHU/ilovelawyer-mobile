import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/graph/document_graph.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_progress.dart';

import 'graph_fixtures.dart';

// Ported from the web client's graph-progress.test.ts.

final now = DateTime.parse('2026-12-09T10:00:00Z');
final recent = now.subtract(const Duration(minutes: 1));
final old = now.subtract(graphWaitLimit + const Duration(minutes: 1));

ProgressDocument doc(String status, [DateTime? uploadedAt]) =>
    ProgressDocument(status, uploadedAt ?? recent);

DocumentGraph graph(int nodes, bool built) => DocumentGraph.from(
  graphJson([for (var i = 0; i < nodes; i++) node('d$i', '')], built: built),
);

void main() {
  test('is empty with no documents', () {
    expect(graphProgress([], null, now: now).stage, GraphStage.empty);
  });

  test('is reading while any document is still being read', () {
    final p = graphProgress(
      [doc('READY'), doc('PENDING'), doc('PENDING')],
      graph(1, false),
      now: now,
    );
    expect(
      (p.stage, p.total, p.read, p.reading, p.connected),
      (GraphStage.reading, 3, 1, 2, 1),
    );
    expect(p.building, isTrue);
  });

  test('is connecting while read documents are missing from the graph', () {
    expect(
      graphProgress(
        [doc('READY'), doc('READY')],
        graph(1, false),
        now: now,
      ).stage,
      GraphStage.connecting,
    );
  });

  test(
    "is grouping once every document is in but the first build hasn't finished",
    () {
      expect(
        graphProgress(
          [doc('READY'), doc('READY')],
          graph(2, false),
          now: now,
        ).stage,
        GraphStage.grouping,
      );
    },
  );

  test('is done once built, and leaves unreadable documents out', () {
    final p = graphProgress(
      [doc('READY'), doc('READY'), doc('FAILED')],
      graph(2, true),
      now: now,
    );
    expect((p.stage, p.failed, p.fraction), (GraphStage.done, 1, 1.0));
    expect(p.building, isFalse);
  });

  test('stops waiting for documents graphify never takes in', () {
    expect(
      graphProgress(
        [doc('READY', old), doc('READY', old)],
        graph(1, true),
        now: now,
      ).stage,
      GraphStage.done,
    );
  });

  test('moves the bar forward step by step', () {
    final a = graphProgress(
      [doc('PENDING'), doc('PENDING')],
      null,
      now: now,
    ).fraction;
    final b = graphProgress(
      [doc('READY'), doc('PENDING')],
      null,
      now: now,
    ).fraction;
    final c = graphProgress(
      [doc('READY'), doc('READY')],
      graph(2, false),
      now: now,
    ).fraction;
    expect(a, 0);
    expect(b, greaterThan(a));
    expect(c, greaterThan(b));
    expect(c, lessThan(1));
  });
}
