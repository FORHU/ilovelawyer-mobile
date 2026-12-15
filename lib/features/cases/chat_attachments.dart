import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../design_system/theme.dart';
import '../documents/documents_repository.dart';
import 'case_repository.dart';
import 'client_shell.dart';

// Files attached to the next chat message, as the client web app's use-consultation.ts: each is
// uploaded to the case (so it's in Documents too) and sent by id with the message
// (POST /client/cases/{id}/messages {text, documentIds}). The API takes only documents it has
// finished reading (409 DOCUMENTS_NOT_READY), so Send waits for them; one that can't be read
// stays as its own removable chip and isn't sent.

/// The API's cap on documents sent with one message.
const maxAttachedDocuments = 5;

enum AttachmentStatus { uploading, reading, ready, failed }

class ChatAttachment {
  ChatAttachment.upload(XFile file)
    : name = file.name,
      evidence = PendingEvidence(file, null),
      status = AttachmentStatus.uploading;
  ChatAttachment.existing(String this.id, this.name)
    : evidence = null,
      status = AttachmentStatus.ready;

  /// The case document's id, once the upload made one.
  String? id;
  final String name;
  final PendingEvidence? evidence;
  final control = UploadControl();
  AttachmentStatus status;
  double progress = 0;

  /// The upload itself failed, rather than the reading of the file.
  bool uploadFailed = false;
}

/// Uploads a file to the case; returns the case document it became.
typedef UploadToCase =
    Future<Map<String, dynamic>?> Function(
      PendingEvidence item,
      UploadControl control,
      void Function(int sent, int size) progress,
    );

AttachmentStatus statusOf(Object? status) => switch (status) {
  'READY' => AttachmentStatus.ready,
  'FAILED' => AttachmentStatus.failed,
  _ => AttachmentStatus.reading,
};

class ChatAttachments extends ChangeNotifier {
  ChatAttachments({
    required this.caseId,
    required this.request,
    required this.upload,
    this.pollEvery = const Duration(seconds: 3),
  });
  final String caseId;
  final CaseRequest request;
  final UploadToCase upload;
  final Duration pollEvery;
  final items = <ChatAttachment>[];

  /// The case's document names by id, for files on messages already sent.
  final names = <String, String>{};
  Timer? _poll;
  bool _disposed = false;

  bool get isEmpty => items.isEmpty;
  bool get full => items.length >= maxAttachedDocuments;
  int get room => maxAttachedDocuments - items.length;

  /// A file still uploading or being read: sending now would bounce off the API.
  bool get busy => items.any(
    (a) =>
        a.status == AttachmentStatus.uploading ||
        a.status == AttachmentStatus.reading,
  );
  List<ChatAttachment> get sendable => [
    for (final a in items)
      if (a.status == AttachmentStatus.ready) a,
  ];
  List<String> get sendableIds => [for (final a in sendable) a.id!];

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Uploads [files] (as many as there's room for); returns how many were left out.
  Future<int> addFiles(List<XFile> files) async {
    final taken = files.take(room).toList();
    final added = [for (final f in taken) ChatAttachment.upload(f)];
    items.addAll(added);
    _changed();
    await Future.wait(added.map(_upload));
    return files.length - taken.length;
  }

  Future<void> _upload(ChatAttachment a) async {
    a
      ..status = AttachmentStatus.uploading
      ..uploadFailed = false
      ..progress = 0;
    _changed();
    try {
      final doc = await upload(a.evidence!, a.control, (sent, size) {
        if (size > 0) {
          a.progress = sent / size;
          _changed();
        }
      });
      if (!items.contains(a)) return;
      final id = doc?['id'];
      if (id is! String) throw StateError('No document id');
      a
        ..id = id
        ..status = statusOf(doc!['status']);
      names[id] = a.name;
    } catch (_) {
      if (!items.contains(a)) return;
      a
        ..status = AttachmentStatus.failed
        ..uploadFailed = true;
    }
    _changed();
    _schedule();
  }

  /// Tries a failed upload again.
  Future<void> retry(ChatAttachment a) async {
    if (!a.uploadFailed || a.evidence == null) return;
    await _upload(a);
  }

  /// A file already on the case, ready to send.
  void addExisting(String id, String name) {
    if (full || items.any((a) => a.id == id)) return;
    items.add(ChatAttachment.existing(id, name));
    names[id] = name;
    _changed();
  }

  void remove(ChatAttachment a) {
    if (a.status == AttachmentStatus.uploading) a.control.cancel();
    items.remove(a);
    _changed();
  }

  /// After the message went: the sent files leave the composer; a failed one stays to explain.
  void sent() {
    items.removeWhere((a) => a.status == AttachmentStatus.ready);
    _changed();
  }

  void _schedule() {
    _poll?.cancel();
    if (!_disposed && items.any((a) => a.status == AttachmentStatus.reading)) {
      _poll = Timer(pollEvery, refresh);
    }
  }

  /// The case's documents: their names, and how the attached ones' reading is going.
  Future<List<Map<String, dynamic>>> refresh() async {
    List<Map<String, dynamic>> docs = const [];
    try {
      final data = await request(
        'GET',
        '/client/cases/${Uri.encodeComponent(caseId)}',
      );
      if (data is Map && data['documents'] is List) {
        docs = [
          for (final d in (data['documents'] as List).whereType<Map>())
            d.cast<String, dynamic>(),
        ];
      }
    } catch (_) {
      // The next poll tries again.
    }
    if (_disposed) return docs;
    final byId = {
      for (final d in docs)
        if (d['id'] is String) d['id'] as String: d,
    };
    for (final d in docs) {
      if (d['name'] is String) names[d['id'] as String] = d['name'] as String;
    }
    for (final a in items) {
      if (a.status == AttachmentStatus.reading && byId[a.id] != null) {
        a.status = statusOf(byId[a.id]!['status']);
      }
    }
    _changed();
    _schedule();
    return docs;
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    for (final a in items) {
      if (a.status == AttachmentStatus.uploading) a.control.cancel();
    }
    super.dispose();
  }
}

/// What a message with only files says: names the files, never words the client didn't write
/// (it's quoted as-is in the transcript and the lawyer's brief).
String attachedOnlyText(List<ChatAttachment> files) =>
    '[Attached: ${files.map((a) => a.name).join(', ')}]';

// ---------------------------------------------------------------------------------------------
// Picking and showing them

enum AttachSource { camera, gallery, files }

/// The system pickers: the camera, photos, or files.
Future<List<XFile>> pickChatFiles(AttachSource source) async =>
    switch (source) {
      AttachSource.camera => [
        ?await ImagePicker().pickImage(source: ImageSource.camera),
      ],
      AttachSource.gallery => await ImagePicker().pickMultiImage(),
      AttachSource.files => await openFiles(),
    };

/// Asks where the files come from, then adds them: new ones are uploaded to the case, or the
/// client picks ones already on it.
Future<void> showAttachSheet(
  BuildContext context, {
  required ChatAttachments attachments,
  required Future<List<XFile>> Function(AttachSource) pickFiles,
}) async {
  String t(String en, String ko) => label(context, en, ko);
  final messenger = ScaffoldMessenger.of(context);
  final capText = t(
    'You can attach up to $maxAttachedDocuments files to one message.',
    '메시지 하나에 파일을 $maxAttachedDocuments개까지 첨부할 수 있습니다.',
  );
  if (attachments.full) {
    messenger.showSnackBar(SnackBar(content: Text(capText)));
    return;
  }
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    builder: (sheet) {
      Widget option(Key key, IconData icon, String text, Object value) =>
          TextButton.icon(
            key: key,
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: 22),
            ),
            onPressed: () => Navigator.pop(sheet, value),
            icon: Icon(icon),
            label: Text(text),
          );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            option(
              const Key('attach-camera'),
              Icons.photo_camera_outlined,
              t('Take a photo', '사진 찍기'),
              AttachSource.camera,
            ),
            option(
              const Key('attach-gallery'),
              Icons.photo_library_outlined,
              t('Choose photos', '사진 선택'),
              AttachSource.gallery,
            ),
            option(
              const Key('attach-files'),
              Icons.attach_file,
              t('Choose files', '파일 선택'),
              AttachSource.files,
            ),
            option(
              const Key('attach-case'),
              Icons.folder_open_outlined,
              t('From this case’s documents', '이 사건의 서류에서 선택'),
              'case',
            ),
            const SizedBox(height: 10),
          ],
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  if (choice is AttachSource) {
    final files = await pickFiles(choice);
    if (files.isEmpty) return;
    final left = await attachments.addFiles(files);
    if (left > 0) messenger.showSnackBar(SnackBar(content: Text(capText)));
    return;
  }
  // Files already on the case: only ones it has finished reading can go with a message.
  final docs = await attachments.refresh();
  if (!context.mounted) return;
  final attached = {for (final a in attachments.items) a.id};
  final ready = [
    for (final d in docs)
      if (d['status'] == 'READY' &&
          d['id'] is String &&
          !attached.contains(d['id']))
        d,
  ];
  final picked = await showModalBottomSheet<Set<String>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _CaseFilePicker(docs: ready, room: attachments.room),
  );
  if (picked == null) return;
  for (final d in ready) {
    if (picked.contains(d['id'])) {
      attachments.addExisting(d['id'] as String, d['name'] as String? ?? '');
    }
  }
}

class _CaseFilePicker extends StatefulWidget {
  const _CaseFilePicker({required this.docs, required this.room});
  final List<Map<String, dynamic>> docs;
  final int room;
  @override
  State<_CaseFilePicker> createState() => _CaseFilePickerState();
}

class _CaseFilePickerState extends State<_CaseFilePicker> {
  final chosen = <String>{};
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
              child: Text(
                t('This case’s documents', '이 사건의 서류'),
                style: display(20).copyWith(color: b.text),
              ),
            ),
            if (widget.docs.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
                child: Text(
                  t(
                    'No documents ready to attach yet.',
                    '아직 첨부할 수 있는 서류가 없습니다.',
                  ),
                  style: TextStyle(color: b.muted),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in widget.docs)
                      InkWell(
                        key: ValueKey('attach-doc-${d['id']}'),
                        onTap:
                            !chosen.contains(d['id']) &&
                                chosen.length >= widget.room
                            ? null
                            : () => setState(
                                () => chosen.contains(d['id'])
                                    ? chosen.remove(d['id'])
                                    : chosen.add(d['id'] as String),
                              ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 2,
                          ),
                          child: Row(
                            children: [
                              ExcludeSemantics(
                                child: Checkbox(
                                  value: chosen.contains(d['id']),
                                  onChanged: null,
                                ),
                              ),
                              Expanded(
                                child: Semantics(
                                  checked: chosen.contains(d['id']),
                                  child: Text(
                                    d['name'] as String? ?? '',
                                    style: TextStyle(color: b.text),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
              child: FilledButton(
                key: const Key('attach-docs-done'),
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(context, chosen),
                child: Text(t('Attach', '첨부')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The files waiting to go with the next message.
class AttachmentChips extends StatelessWidget {
  const AttachmentChips({super.key, required this.attachments});
  final ChatAttachments attachments;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (i, a) in attachments.items.indexed)
            Container(
              key: ValueKey('attachment-$i'),
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsetsDirectional.only(start: 12),
              decoration: BoxDecoration(
                color: a.status == AttachmentStatus.failed
                    ? b.danger.withValues(alpha: .1)
                    : b.inverse,
                borderRadius: BorderRadius.circular(99),
                border: a.status == AttachmentStatus.failed
                    ? Border.all(color: b.danger.withValues(alpha: .5))
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    a.status == AttachmentStatus.failed
                        ? Icons.error_outline
                        : Icons.description_outlined,
                    size: 14,
                    color: a.status == AttachmentStatus.failed
                        ? b.danger
                        : b.onInverse,
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .55,
                    ),
                    child: Text(
                      switch (a.status) {
                        AttachmentStatus.uploading =>
                          '${a.name} · ${t('Uploading…', '업로드 중…')} ${(a.progress * 100).round()}%',
                        AttachmentStatus.reading =>
                          '${a.name} · ${t('Reading…', '읽는 중…')}',
                        AttachmentStatus.ready => a.name,
                        AttachmentStatus.failed =>
                          a.uploadFailed
                              ? t(
                                  'Couldn’t upload ${a.name}',
                                  '${a.name}을(를) 업로드하지 못했습니다',
                                )
                              : t(
                                  'Couldn’t read ${a.name}',
                                  '${a.name}을(를) 읽지 못했습니다',
                                ),
                      },
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: a.status == AttachmentStatus.failed
                            ? b.danger
                            : b.onInverse,
                      ),
                    ),
                  ),
                  if (a.uploadFailed)
                    IconButton(
                      key: ValueKey('attachment-retry-$i'),
                      tooltip: t('Try again', '다시 시도'),
                      onPressed: () => attachments.retry(a),
                      icon: Icon(Icons.refresh, size: 16, color: b.danger),
                    ),
                  IconButton(
                    key: ValueKey('attachment-remove-$i'),
                    tooltip: t('Remove ${a.name}', '${a.name} 삭제'),
                    onPressed: () => attachments.remove(a),
                    icon: Icon(
                      Icons.close,
                      size: 16,
                      color: a.status == AttachmentStatus.failed
                          ? b.danger
                          : b.onInverse,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The files sent with a message, under it.
class SentFiles extends StatelessWidget {
  const SentFiles({super.key, required this.ids, required this.names});
  final List<String> ids;
  final Map<String, String> names;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final id in ids)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: b.panel,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: b.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.description_outlined, size: 12, color: b.muted),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .6,
                    ),
                    child: Text(
                      names[id] ?? label(context, 'Document', '서류'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: b.muted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
