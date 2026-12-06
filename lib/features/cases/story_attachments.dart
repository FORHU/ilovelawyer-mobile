import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../documents/documents_repository.dart';

enum _Status { uploading, saved, failed }

class _Attachment {
  _Attachment(XFile file) : evidence = PendingEvidence(file, null);
  final PendingEvidence evidence;
  final control = UploadControl();
  _Status status = _Status.uploading;
}

/// Owned by the signed-in app so navigating away from Building doesn't stop a transfer.
class StoryAttachments extends ChangeNotifier {
  StoryAttachments(
    this.caseId,
    this.repository,
    List<XFile> files,
    this.onSaved,
  ) : _items = files.map(_Attachment.new).toList();
  final String caseId;
  final DocumentsRepository repository;
  final VoidCallback onSaved;
  final List<_Attachment> _items;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    for (final item in _items) {
      unawaited(_save(item));
    }
  }

  Future<void> _save(_Attachment item) async {
    try {
      await repository.saveStoryFile(caseId, item.evidence, item.control);
      if (item.control.cancelled) return;
      item.status = _Status.saved;
      onSaved();
    } catch (_) {
      if (item.control.cancelled) return;
      item.status = _Status.failed;
    }
    notifyListeners();
  }

  void _retry(_Attachment item) {
    if (item.status != _Status.failed || item.control.cancelled) return;
    item.status = _Status.uploading;
    notifyListeners();
    unawaited(_save(item));
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.control.cancel();
    }
    super.dispose();
  }
}

class StoryAttachmentStatus extends StatelessWidget {
  const StoryAttachmentStatus({
    super.key,
    required this.attachments,
    required this.korean,
  });
  final StoryAttachments attachments;
  final bool korean;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: attachments,
    builder: (_, _) => Column(
      children: [
        for (final item in attachments._items)
          ListTile(
            leading: Icon(switch (item.status) {
              _Status.saved => Icons.check_circle_outline,
              _Status.uploading => Icons.upload_file,
              _Status.failed => Icons.error_outline,
            }),
            title: Text(item.evidence.file.name),
            subtitle: Text(switch (item.status) {
              _Status.saved => korean ? '내 사건에 저장됨' : 'Saved to your case',
              _Status.uploading =>
                korean ? '내 사건에 저장 중' : 'Saving to your case…',
              _Status.failed =>
                korean ? '파일을 저장하지 못했습니다.' : 'This file could not be saved.',
            }),
            trailing: item.status == _Status.failed
                ? TextButton(
                    onPressed: () => attachments._retry(item),
                    child: Text(korean ? '다시 시도' : 'Retry'),
                  )
                : null,
          ),
      ],
    ),
  );
}
