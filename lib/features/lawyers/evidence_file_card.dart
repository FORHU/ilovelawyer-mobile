import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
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
  });
  final SharedFile file;
  final String path;
  final bool read;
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

  bool receiving = false;
  int? generation;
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
    final previous = retained;
    retained = null;
    unawaited(remove(previous));
  }

  void sessionChanged() {
    if (widget.repo?.session.generation != generation) {
      revoke();
      if (mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    widget.repo?.session.addListener(sessionChanged);
  }

  @override
  void didUpdateWidget(EvidenceFileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.shareId != widget.file.shareId ||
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
    revoke();
    super.dispose();
  }

  String t(String en, String ko) => label(context, en, ko);
  Future<void> deliver(bool save) async {
    if (operation != null) return;
    final session = widget.repo!.session, file = widget.file;
    final stop = Completer<void>();
    generation = session.generation;
    void check() {
      if (!mounted ||
          stop.isCompleted ||
          generation != session.generation ||
          !session.signedIn) {
        throw const ApiException(0, 'Canceled.');
      }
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
          '${widget.path}/evidence/${Uri.encodeComponent(file.shareId!)}/file${save ? '?download=1' : ''}',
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
        // While the OS picker is open, sign-out/disposal revokes its private source.
        retained = directory;
        final saved = await channel.invokeMethod<bool>('save', {
          'path': local.path,
          'name': name,
        });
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
      if (mounted) {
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

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final enabled = widget.repo != null && widget.read;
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
          if (!file.available) Text(t('File unavailable', '파일을 사용할 수 없습니다')),
          if (enabled)
            Wrap(
              children: [
                if (file.allows('open'))
                  TextButton(
                    onPressed: operation == null ? () => deliver(false) : null,
                    child: Text(t('Open', '열기')),
                  ),
                if (file.allows('download'))
                  TextButton(
                    onPressed: operation == null ? () => deliver(true) : null,
                    child: Text(t('Save', '저장')),
                  ),
              ],
            ),
          if (receiving)
            TextButton(
              onPressed: cancel,
              child: Text(t('Cancel download', '다운로드 취소')),
            ),
          if (previewing) ...[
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
