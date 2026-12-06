import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../documents/documents_repository.dart';

/// Early picks stay on the device until the client places each in the evidence space.
class StoryAttachments extends ChangeNotifier {
  StoryAttachments(this.caseId, this.repository, List<XFile> files)
    : items = files.map((file) => PendingEvidence(file, null)).toList();
  final String caseId;
  final DocumentsRepository repository;
  final List<PendingEvidence> items;
  final _active = <PendingEvidence, UploadControl>{};

  Future<void> stage(PendingEvidence item) async {
    if (!items.contains(item) || _active.containsKey(item)) return;
    final control = _active[item] = UploadControl();
    try {
      await repository.stageStoryFile(caseId, item, control);
      if (control.cancelled) return;
      items.remove(item);
      notifyListeners();
    } finally {
      _active.remove(item);
    }
  }

  void discard(PendingEvidence item) {
    if (_active.containsKey(item)) return;
    items.remove(item);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final control in _active.values) {
      control.cancel();
    }
    super.dispose();
  }
}

class StoryAttachmentStatus extends StatelessWidget {
  const StoryAttachmentStatus({
    super.key,
    required this.attachments,
    required this.korean,
    this.onStage,
    this.onOpen,
  });
  final StoryAttachments attachments;
  final bool korean;
  final void Function(PendingEvidence)? onStage;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: attachments,
    builder: (_, _) => Column(
      children: [
        for (final item in attachments.items)
          ListTile(
            title: Text(item.file.name),
            subtitle: Text(korean ? '기기에서 선택됨' : 'Selected on this device'),
            onTap: onOpen,
            trailing: onOpen != null
                ? IconButton(
                    icon: const Icon(Icons.folder_open),
                    tooltip: korean ? '증거 공간 열기' : 'Open evidence space',
                    onPressed: onOpen,
                  )
                : Wrap(
                    children: [
                      TextButton(
                        onPressed: onStage == null
                            ? null
                            : () => onStage!(item),
                        child: Text(korean ? '증거 공간에 넣기' : 'Place in space'),
                      ),
                      IconButton(
                        onPressed: onStage == null
                            ? null
                            : () => attachments.discard(item),
                        icon: const Icon(Icons.close),
                        tooltip: korean ? '제거' : 'Remove',
                      ),
                    ],
                  ),
          ),
      ],
    ),
  );
}
