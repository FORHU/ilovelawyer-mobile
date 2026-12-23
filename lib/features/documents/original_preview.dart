import 'dart:io' show Directory, File;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'documents_repository.dart';
import 'proof_viewer.dart';

export 'proof_viewer.dart' show parseOfficeInBackground;

/// Opens one of the case's files in the proof viewer, or in another app where the viewer can't
/// show it (a PDF, an old .doc).
Future<void> showCaseOriginal(
  BuildContext context,
  DocumentsRepository repo,
  String caseId,
  String id,
  String name, {
  String? note,
  String? aiDescription,
  String? source,
}) async {
  if (!viewableHere(name, source: source)) {
    await repo.openOriginal(caseId, id, filename: name);
    return;
  }
  Future<String> localCopy() async {
    final bytes = await repo.previewOriginal(caseId, id);
    final folder = Directory(
      '${(await getTemporaryDirectory()).path}/proof-viewer',
    );
    await folder.create(recursive: true);
    final safe = name.replaceAll(RegExp(r'[^\w.\- ]'), '_');
    final file = File('${folder.path}/$id-$safe');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  await showProofViewer(
    context,
    ProofViewerItem(
      name: name,
      source: source,
      bytes: () => repo.previewOriginal(caseId, id),
      localPath: localCopy,
      note: note,
      aiDescription: aiDescription,
      openElsewhere: () => repo.openOriginal(caseId, id, filename: name),
    ),
  );
}
