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
  late Future<dynamic> intake = readStatus();
  bool refreshing = false;
  Future<dynamic> readStatus() => widget.session.request(
    'GET',
    '/client/cases/${Uri.encodeComponent(widget.caseId)}/intake',
  );

  String? statusMessage(String? status) => switch (status) {
    'STALE' =>
      widget.korean
          ? '변경 사항을 반영하려면 요약을 업데이트해 주세요.'
          : 'Update your overview to include your changes before saving.',
    'FAILED' =>
      widget.korean
          ? '요약을 만들지 못했습니다. 다시 업데이트해 주세요.'
          : 'The overview could not be rebuilt. Refresh it before saving.',
    'RUNNING' =>
      widget.korean ? '사건 요약을 업데이트하고 있습니다.' : 'Your overview is being updated.',
    'EMPTY' =>
      widget.korean
          ? '아직 저장할 요약이 없습니다.'
          : 'There is no case summary to save yet.',
    _ => null,
  };

  Future<void> refresh() async {
    if (refreshing) return;
    setState(() => refreshing = true);
    try {
      final updated = await widget.session.request(
        'POST',
        '/client/cases/${Uri.encodeComponent(widget.caseId)}/intake/refresh',
        body: {},
      );
      if (mounted) setState(() => intake = Future.value(updated));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.korean
                  ? '다시 시도해 주세요.'
                  : 'Could not update the overview. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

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

  /// Bytes of the case files zip received so far, while it downloads.
  int? received;

  Future<void> save({bool files = false}) async {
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
      final name = files
          ? (ko ? '사건 파일.zip' : 'Case files.zip')
          : (ko ? '사건 요약.pdf' : 'Case summary.pdf');
      final file = await File(
        '${directory.path}/$name',
      ).open(mode: FileMode.write);
      try {
        if (files) {
          setState(() => received = 0);
          await session.readCaseFiles(
            widget.caseId,
            language,
            abort: stop.future,
            write: file.writeFrom,
            progress: (bytes) {
              if (mounted) setState(() => received = bytes);
            },
          );
        } else {
          await session.readCaseSummary(
            widget.caseId,
            language,
            abort: stop.future,
            write: file.writeFrom,
          );
        }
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
        message = files
            ? (ko ? '사건 파일을 저장했습니다.' : 'Case files saved.')
            : (ko ? '사건 요약을 저장했습니다.' : 'Case summary saved.');
      }
    } catch (error) {
      if (mounted && error is ApiException && error.statusCode == 409) {
        setState(() => intake = readStatus());
      }
      message =
          error is ApiException &&
              statusMessage(error.code?.replaceFirst('INTAKE_', '')) != null
          ? statusMessage(error.code?.replaceFirst('INTAKE_', ''))
          : error is ApiException && error.statusCode == 429
          ? (ko
                ? '잠시 후 다시 시도해 주세요.'
                : 'Too many downloads just now. Try again in a moment.')
          : error is ApiException && error.statusCode == 409
          ? (ko
                ? '요약이 준비되면 저장할 수 있습니다.'
                : 'You can save the case summary once it is ready.')
          : files
          ? (ko
                ? '사건 파일을 저장하지 못했습니다. 다시 시도해 주세요.'
                : 'Could not save the case files. Please try again.')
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
        setState(() {
          operation = null;
          received = null;
        });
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
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: intake,
    builder: (context, snapshot) {
      final data = snapshot.data;
      final status = data is Map ? data['status'] as String? : null;
      final updates = data is Map ? data['updates'] : null;
      final canRefresh =
          updates is Map &&
          updates['allowed'] == true &&
          (widget.session.tenantCode == 'KR' ||
              (updates['leftToday'] as int? ?? 0) > 0);
      final hint = statusMessage(status);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hint != null) Text(hint),
          if ((status == 'STALE' || status == 'FAILED') && canRefresh)
            TextButton(
              onPressed: refreshing ? null : refresh,
              child: Text(widget.korean ? '요약 업데이트' : 'Update overview'),
            ),
          if (hint != null)
            TextButton(
              onPressed: () => setState(() => intake = readStatus()),
              child: Text(widget.korean ? '상태 확인' : 'Check status'),
            ),
          OutlinedButton.icon(
            key: const Key('save-case-summary'),
            onPressed: operation == null && hint == null ? save : null,
            icon: const Icon(Icons.download_outlined),
            label: Text(
              widget.korean ? '사건 요약 PDF 저장' : 'Save case summary PDF',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const Key('save-case-files'),
            onPressed: operation == null && hint == null
                ? () => save(files: true)
                : null,
            icon: const Icon(Icons.folder_zip_outlined),
            label: Text(
              widget.korean
                  ? '사건 파일 저장 (요약과 모든 업로드)'
                  : 'Download case files (summary and every upload)',
            ),
          ),
          if (received case final bytes?)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                widget.korean
                    ? '${_size(bytes)} 받는 중…'
                    : 'Downloading… ${_size(bytes)}',
              ),
            ),
        ],
      );
    },
  );
}

String _size(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
