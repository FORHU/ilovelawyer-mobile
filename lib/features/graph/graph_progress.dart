import 'document_graph.dart';

// Where a case's graph is, as the web client's lib/documents/graph-progress.ts: reading the files,
// then connecting them, then grouping them, then done. The app has no socket, so the Graph tab asks
// again every [graphProgressPoll] while the graph is still being built.

enum GraphStage { empty, reading, connecting, grouping, done }

/// After this long with nothing new uploaded, a read document that isn't in the graph is taken as
/// one graphify leaves out, not one still on its way.
const graphWaitLimit = Duration(minutes: 10);

/// How often to ask for the graph again while it is still being built.
const graphProgressPoll = Duration(seconds: 4);

/// A case document as the progress needs it: its reading status (READY, PENDING or a failure) and
/// when it was uploaded.
class ProgressDocument {
  const ProgressDocument(this.status, this.uploadedAt);
  final String status;
  final DateTime? uploadedAt;
}

class GraphProgress {
  const GraphProgress({
    required this.stage,
    required this.total,
    required this.read,
    required this.reading,
    required this.failed,
    required this.connected,
    required this.fraction,
  });
  final GraphStage stage;
  final int total, read, reading, failed, connected;

  /// 0 to 1 across all three steps, for a progress bar.
  final double fraction;

  bool get building =>
      stage == GraphStage.reading ||
      stage == GraphStage.connecting ||
      stage == GraphStage.grouping;
}

GraphProgress graphProgress(
  List<ProgressDocument> documents,
  DocumentGraph? graph, {
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final total = documents.length;
  final read = documents.where((d) => d.status == 'READY').length;
  final reading = documents.where((d) => d.status == 'PENDING').length;
  final failed = total - read - reading;
  final nodes = graph?.nodes.length ?? 0;
  final connected = nodes < read ? nodes : read;
  DateTime? latest;
  for (final d in documents) {
    final up = d.uploadedAt;
    if (up != null && (latest == null || up.isAfter(latest))) latest = up;
  }
  final waitedTooLong =
      latest == null || at.difference(latest) > graphWaitLimit;

  final GraphStage stage;
  if (total == 0) {
    stage = GraphStage.empty;
  } else if (reading > 0) {
    stage = GraphStage.reading;
  } else if (connected < read && !waitedTooLong) {
    stage = GraphStage.connecting;
  } else if (connected > 0 && graph?.built != true && !waitedTooLong) {
    stage = GraphStage.grouping;
  } else {
    stage = GraphStage.done;
  }

  final readable = total - failed;
  final steps = readable * 2 + 1;
  final doneSteps = read + connected + (stage == GraphStage.done ? 1 : 0);
  final fraction = stage == GraphStage.done || readable == 0
      ? 1.0
      : (doneSteps / steps).clamp(0.0, 1.0);
  return GraphProgress(
    stage: stage,
    total: total,
    read: read,
    reading: reading,
    failed: failed,
    connected: connected,
    fraction: fraction,
  );
}
