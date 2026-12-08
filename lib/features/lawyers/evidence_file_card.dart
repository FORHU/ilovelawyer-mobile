import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../cases/client_shell.dart';
import '../../core/network/api_client.dart';
import 'evidence.dart';

String evidenceFilename(String value) {
  final name = value
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(
        RegExp(r'[\x00-\x1f\x7f<>:"|?*\u202a-\u202e\u2066-\u2069]'),
        '_',
      )
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (name.isEmpty || utf8.encode(name).length > 220) return 'document';
  return name;
}

class EvidenceFileCard extends StatefulWidget {
  const EvidenceFileCard({
    super.key,
    required this.file,
    required this.path,
    required this.read,
    required this.repo,
    this.actionsReady = true,
    this.onAccessLost,
    this.onWithdraw,
  });
  final SharedFile file;
  final String path;
  final bool read, actionsReady;
  final Future<void> Function()? onAccessLost;
  final VoidCallback? onWithdraw;
  final EvidenceRepository? repo;
  @override
  State<EvidenceFileCard> createState() => _EvidenceFileCardState();
}

class _EvidenceFileCardState extends State<EvidenceFileCard> {
  Completer<void>? operation;
  Directory? retained;
  String? status, previewText;
  ImageProvider? previewImage;
  bool get previewing => previewText != null || previewImage != null;
  void clearPreview() {
    previewText = null;
    final image = previewImage;
    previewImage = null;
    if (image != null) unawaited(image.evict());
  }

  bool receiving = false, denied = false;
  String? nativeExport;
  bool get withdrawn =>
      widget.repo?.withdrawn(widget.path, widget.file) == true;

  void grantChanged() {
    if (withdrawn && mounted) setState(revoke);
  }

  Future<void> cancelNative(String id) async {
    try {
      await channel.invokeMethod<void>('cancel', {'id': id});
    } on PlatformException {
      // The private source is removed even if the provider has already copied it.
    } on MissingPluginException {
      // Host tests and builds without the export bridge have no pending picker.
    }
  }

  int? generation, cardSession;
  bool get currentSession =>
      widget.repo?.session.generation == cardSession &&
      widget.repo?.session.signedIn == true;
  static const channel = MethodChannel('ilovelawyer/evidence_export');
  void cancel() {
    final active = operation;
    if (active != null && !active.isCompleted) active.complete();
  }

  Future<void> remove(Directory? dir) async {
    if (dir == null) return;
    try {
      await dir.delete(recursive: true);
    } on PathNotFoundException {
      /* Already revoked. */
    }
  }

  void revoke() {
    clearPreview();
    cancel();
    final export = nativeExport;
    if (export != null) unawaited(cancelNative(export));
    final previous = retained;
    retained = null;
    unawaited(remove(previous));
  }

  void sessionChanged() {
    if (!currentSession) {
      revoke();
      if (mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    cardSession = widget.repo?.session.generation;
    widget.repo?.session.addListener(sessionChanged);
    widget.repo?.addListener(grantChanged);
  }

  @override
  void didUpdateWidget(EvidenceFileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repo != widget.repo) {
      cardSession = widget.repo?.session.generation;
      oldWidget.repo?.session.removeListener(sessionChanged);
      oldWidget.repo?.removeListener(grantChanged);
      widget.repo?.session.addListener(sessionChanged);
      widget.repo?.addListener(grantChanged);
    }
    final changed =
        oldWidget.path != widget.path ||
        oldWidget.repo != widget.repo ||
        oldWidget.file.shareId != widget.file.shareId ||
        oldWidget.file.grantId != widget.file.grantId ||
        oldWidget.file.revisionId != widget.file.revisionId;
    if (changed) denied = false;
    if (changed ||
        !widget.read ||
        !widget.file.available ||
        oldWidget.file.allows('open') && !widget.file.allows('open') ||
        oldWidget.file.allows('download') && !widget.file.allows('download')) {
      revoke();
    }
  }

  @override
  void dispose() {
    widget.repo?.session.removeListener(sessionChanged);
    widget.repo?.removeListener(grantChanged);
    revoke();
    super.dispose();
  }

  String t(String en, String ko) => label(context, en, ko);
  Future<void> deliver(bool save) async {
    final repo = widget.repo!;
    final file = widget.file;
    final action = save ? 'download' : 'open';
    if (operation != null ||
        !widget.read ||
        !currentSession ||
        !widget.actionsReady ||
        withdrawn ||
        denied ||
        !file.allows(action)) {
      return;
    }
    final session = repo.session;
    final consultation = widget.path;
    final path = repo.filePath(consultation, file, save: save);
    final grant = file.grantId;
    final stop = Completer<void>();
    final deliverySession = generation = session.generation;
    bool sameFile() =>
        mounted &&
        identical(repo, widget.repo) &&
        session.generation == deliverySession &&
        widget.path == consultation &&
        widget.file.shareId == file.shareId &&
        widget.file.grantId == grant &&
        widget.file.revisionId == file.revisionId;
    void check() {
      if (!sameFile() ||
          stop.isCompleted ||
          !session.signedIn ||
          !widget.read ||
          withdrawn ||
          denied ||
          !widget.file.allows(action)) {
        throw const ApiException(0, 'Canceled.');
      }
    }

    Future<void> recheck() async {
      check();
      if (grant != null) await session.request('HEAD', path);
      check();
    }

    setState(() {
      clearPreview();
      operation = stop;
      status = null;
      receiving = true;
    });
    Directory? directory;
    try {
      final previous = retained;
      retained = null;
      await remove(previous);
      final root = await getTemporaryDirectory();
      check();
      directory = await root.createTemp('shared-evidence-');
      final name = evidenceFilename(file.filename!);
      final local = File('${directory.path}/$name');
      final output = await local.open(mode: FileMode.write);
      try {
        check();
        await session.readFile(
          path,
          abort: stop.future,
          expectedSize: file.size!,
          write: output.writeFrom,
        );
      } finally {
        await output.close();
      }
      check();
      setState(() => receiving = false);
      if (save) {
        await recheck();
        retained = directory;
        final id = const Uuid().v4();
        nativeExport = id;
        final approval = MethodChannel('ilovelawyer/evidence_export/$id');
        if (grant != null && Platform.isAndroid) {
          approval.setMethodCallHandler((_) async {
            try {
              await recheck();
              return true;
            } on ApiException catch (e) {
              if (sameFile()) reportAccessLoss(e);
              return false;
            }
          });
        }
        bool? saved;
        try {
          saved = await channel.invokeMethod<bool>('save', {
            'path': local.path,
            'name': name,
            'id': id,
            'recheck': grant != null,
          });
        } finally {
          if (grant != null && Platform.isAndroid) {
            approval.setMethodCallHandler(null);
          }
          nativeExport = null;
        }
        check();
        status = saved == true
            ? t('File saved.', '파일을 저장했습니다.')
            : t('Save canceled.', '저장을 취소했습니다.');
      } else {
        final mime = file.contentType?.split(';').first.trim().toLowerCase();
        if (mime == 'text/plain' && file.size! <= 1024 * 1024) {
          final text = utf8.decode(
            await local.readAsBytes(),
            allowMalformed: true,
          );
          check();
          previewText = text;
          return;
        }
        if (const {
          'image/jpeg',
          'image/png',
          'image/gif',
          'image/webp',
          'image/heic',
          'image/heif',
        }.contains(mime)) {
          previewImage = ResizeImage.resizeIfNeeded(
            2400,
            null,
            FileImage(local),
          );
          retained = directory;
          directory = null;
          return;
        }
        final externalType = switch (mime) {
          'application/pdf' when name.toLowerCase().endsWith('.pdf') => mime,
          'text/plain' when name.toLowerCase().endsWith('.txt') => mime,
          _ => null,
        };
        if (externalType == null) {
          throw ApiException(
            415,
            t('Preview is unavailable for this format.', '이 형식은 미리 볼 수 없습니다.'),
          );
        }
        await recheck();
        retained = directory;
        final result = await OpenFilex.open(local.path, type: externalType);
        check();
        if (result.type != ResultType.done) {
          throw ApiException(
            415,
            t('No viewer is available for this file.', '파일을 열 수 있는 앱이 없습니다.'),
          );
        }
        directory = null;
      }
    } catch (e) {
      if (e is ApiException && sameFile()) reportAccessLoss(e);
      if (sameFile()) {
        status = stop.isCompleted
            ? t('Canceled.', '취소했습니다.')
            : e is ApiException
            ? e.message
            : t(
                'Could not complete the file action. Try again.',
                '파일을 처리할 수 없습니다. 다시 시도하세요.',
              );
      }
    } finally {
      if (identical(directory, retained)) retained = null;
      await remove(directory);
      if (mounted) {
        setState(() {
          operation = null;
          receiving = false;
        });
      }
    }
  }

  void reportAccessLoss(ApiException error) {
    if (!mounted || denied || ![401, 403, 404].contains(error.statusCode)) {
      return;
    }
    setState(() {
      denied = true;
      revoke();
    });
    final refresh = widget.onAccessLost;
    if (refresh != null) unawaited(refresh());
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final available = file.available && !denied && !withdrawn;
    final enabled = currentSession && widget.read && available;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(file.filename ?? t('Shared file', '공유 파일')),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (file.sharedByName != null || file.sharedAt != null)
            Text([?file.sharedByName, ?file.sharedAt].join(' · ')),
          if (file.evidenceDate != null)
            Text(
              t(
                'Evidence date: ${file.evidenceDate}',
                '증거 날짜: ${file.evidenceDate}',
              ),
            ),
          if (!available) Text(t('File unavailable', '파일을 사용할 수 없습니다')),
          if (enabled)
            Wrap(
              children: [
                if (file.allows('open'))
                  TextButton(
                    onPressed: operation == null && widget.actionsReady
                        ? () => deliver(false)
                        : null,
                    child: Text(t('Open', '열기')),
                  ),
                if (file.allows('download'))
                  TextButton(
                    onPressed: operation == null && widget.actionsReady
                        ? () => deliver(true)
                        : null,
                    child: Text(t('Save', '저장')),
                  ),
              ],
            ),
          if (currentSession && widget.onWithdraw != null && !withdrawn)
            TextButton(
              onPressed: widget.actionsReady ? widget.onWithdraw : null,
              child: Text(t('Withdraw sharing', '공유 철회')),
            ),
          if (receiving)
            TextButton(
              onPressed: cancel,
              child: Text(t('Cancel download', '다운로드 취소')),
            ),
          if (previewing && available && widget.read) ...[
            if (previewText != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: SelectableText(previewText!),
                ),
              ),
            if (previewImage != null)
              SizedBox(
                height: 280,
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Image(
                    image: previewImage!,
                    errorBuilder: (_, _, _) => Text(
                      t(
                        'Preview is unavailable for this format.',
                        '이 형식은 미리 볼 수 없습니다.',
                      ),
                    ),
                  ),
                ),
              ),
            TextButton(
              onPressed: () => setState(revoke),
              child: Text(t('Close preview', '미리보기 닫기')),
            ),
          ],
          if (status != null) Text(status!),
        ],
      ),
    );
  }
}
