import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../session/session_controller.dart';

class CaseSummaryDownload extends StatefulWidget {
  const CaseSummaryDownload({
    super.key,
    required this.session,
    required this.caseId,
    required this.korean,
  });
  final SessionController session;
  final String caseId;
  final bool korean;

  @override
  State<CaseSummaryDownload> createState() => _CaseSummaryDownloadState();
}

class _CaseSummaryDownloadState extends State<CaseSummaryDownload> {
  static const channel = MethodChannel('ilovelawyer/evidence_export');
  Completer<void>? operation;
  String? pickerId;

  void cancel() {
    final active = operation;
    if (active != null && !active.isCompleted) active.complete();
    final id = pickerId;
    if (id != null) {
      unawaited(
        channel
            .invokeMethod<void>('cancel', {'id': id})
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  Future<void> save() async {
    final session = widget.session;
    final generation = session.generation;
    final stop = Completer<void>();
    final ko = widget.korean;
    final language = session.tenantCode == 'PH'
        ? 'story'
        : ko
        ? 'ko'
        : 'en';
    void changed() {
      if (session.generation != generation || !session.signedIn) cancel();
    }

    session.addListener(changed);
    setState(() => operation = stop);
    Directory? directory;
    String? message;
    try {
      final root = await getTemporaryDirectory();
      directory = await root.createTemp('shared-evidence-');
      if (stop.isCompleted) return;
      final name = ko ? '사건 요약.pdf' : 'Case summary.pdf';
      final file = await File(
        '${directory.path}/$name',
      ).open(mode: FileMode.write);
      try {
        await session.readCaseSummary(
          widget.caseId,
          language,
          abort: stop.future,
          write: file.writeFrom,
        );
      } finally {
        await file.close();
      }
      if (stop.isCompleted) return;
      pickerId = const Uuid().v4();
      final saved = await channel.invokeMethod<bool>('save', {
        'path': '${directory.path}/$name',
        'name': name,
        'id': pickerId,
      });
      if (saved == true) {
        message = ko ? '사건 요약을 저장했습니다.' : 'Case summary saved.';
      }
    } catch (error) {
      message = error is ApiException && error.statusCode == 409
          ? (ko
                ? '요약이 준비되면 저장할 수 있습니다.'
                : 'You can save the case summary once it is ready.')
          : (ko
                ? '사건 요약을 저장하지 못했습니다. 다시 시도해 주세요.'
                : 'Could not save the case summary. Please try again.');
    } finally {
      session.removeListener(changed);
      pickerId = null;
      if (directory != null) {
        try {
          await directory.delete(recursive: true);
        } on PathNotFoundException {
          // The system may already have cleared its temporary directory.
        }
      }
      if (mounted) {
        setState(() => operation = null);
        if (!stop.isCompleted && message != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
      if (!stop.isCompleted) stop.complete();
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: operation == null ? save : null,
    icon: const Icon(Icons.download_outlined),
    label: Text(widget.korean ? '사건 요약 PDF 저장' : 'Save case summary PDF'),
  );
}
