import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import '../cases/client_shell.dart';
import 'documents_repository.dart';

// The case's nested folders on the Documents tab, as the client web app's folder-grid.tsx and
// folder-dialogs.tsx: folder cards with Rename / Move to… / Archive, the breadcrumb back up,
// a "Move to…" browser, and the archived folders with Restore and Delete.

String filesCount(BuildContext context, int n) =>
    label(context, n == 1 ? '$n file' : '$n files', '파일 $n개');

/// A folder name can't be empty, longer than 255, or hold a slash (it separates uploaded paths).
bool validFolderName(String name) {
  final trimmed = name.trim();
  return trimmed.isNotEmpty &&
      trimmed.length <= 255 &&
      !RegExp(r'[/\\]').hasMatch(trimmed);
}

/// Asks for a folder's name: a new one ([initial] empty) or a rename. Null when cancelled.
Future<String?> askFolderName(
  BuildContext context, {
  required String title,
  required String action,
  required String fieldLabel,
  required String cancel,
  String initial = '',
}) => showDialog<String>(
  context: context,
  builder: (_) => _FolderNameDialog(
    title: title,
    action: action,
    fieldLabel: fieldLabel,
    cancel: cancel,
    initial: initial,
  ),
);

class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({
    required this.title,
    required this.action,
    required this.fieldLabel,
    required this.cancel,
    required this.initial,
  });
  final String title, action, fieldLabel, cancel, initial;
  @override
  State<_FolderNameDialog> createState() => _FolderNameState();
}

class _FolderNameState extends State<_FolderNameDialog> {
  late final name = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  bool get ready =>
      validFolderName(name.text) && name.text.trim() != widget.initial;

  void save() {
    if (ready) Navigator.pop(context, name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final text = name.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('folder-name'),
        controller: name,
        autofocus: true,
        maxLength: 255,
        decoration: InputDecoration(
          labelText: widget.fieldLabel,
          errorText: text.isNotEmpty && !validFolderName(text)
              ? label(
                  context,
                  'A folder name can’t contain / or \\.',
                  '폴더 이름에는 / 또는 \\를 쓸 수 없습니다.',
                )
              : null,
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.cancel),
        ),
        TextButton(
          key: const ValueKey('folder-name-save'),
          onPressed: ready ? save : null,
          child: Text(widget.action),
        ),
      ],
    );
  }
}

/// Confirms archiving or deleting a folder, saying how much it reaches. Delete can't be undone.
Future<bool> confirmFolder(
  BuildContext context, {
  required bool delete,
  required CaseFolder folder,
}) async {
  final n = folder.documentCount;
  final name = folder.name;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            delete
                ? label(ctx, 'Delete “$name”?', '“$name”을(를) 삭제할까요?')
                : label(ctx, 'Archive “$name”?', '“$name”을(를) 보관할까요?'),
          ),
          content: Text(
            delete
                ? label(
                    ctx,
                    'This deletes the folder, its subfolders and $n files in them for good. It can’t be undone.',
                    '폴더와 하위 폴더, 그 안의 파일 $n개가 영구히 삭제됩니다. 되돌릴 수 없습니다.',
                  )
                : label(
                    ctx,
                    'The folder, its subfolders and $n files in them move to Archived folders. You can restore them later.',
                    '폴더와 하위 폴더, 그 안의 파일 $n개가 보관된 폴더로 이동합니다. 나중에 복원할 수 있습니다.',
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(label(ctx, 'Cancel', '취소')),
            ),
            FilledButton(
              key: const ValueKey('folder-confirm'),
              style: delete
                  ? FilledButton.styleFrom(
                      backgroundColor: Brand.of(ctx).danger,
                      foregroundColor: Colors.white,
                    )
                  : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                delete
                    ? label(ctx, 'Delete folder', '폴더 삭제')
                    : label(ctx, 'Archive folder', '폴더 보관'),
              ),
            ),
          ],
        ),
      ) ??
      false;
}

/// Where something moves to: a folder's id, or null for the top level.
typedef FolderChoice = ({String? folderId});

/// "Move to…": browse the case's folders and pick where the item goes. [hidden] folders (the one
/// being moved) aren't offered, so nothing moves into itself. Null when cancelled.
Future<FolderChoice?> pickFolder(
  BuildContext context, {
  required DocumentsRepository repo,
  required String caseId,
  required String title,
  required String? start,
  Set<String> hidden = const {},
}) => Navigator.of(context).push<FolderChoice>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _FolderPicker(
      repo: repo,
      caseId: caseId,
      title: title,
      start: start,
      hidden: hidden,
    ),
  ),
);

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({
    required this.repo,
    required this.caseId,
    required this.title,
    required this.start,
    required this.hidden,
  });
  final DocumentsRepository repo;
  final String caseId, title;
  final String? start;
  final Set<String> hidden;
  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  /// The way down to the folder being looked at; empty at the top level.
  List<FolderCrumb> trail = [];
  List<CaseFolder>? folders;
  bool failed = false;
  int revision = 0;
  String? get current => trail.isEmpty ? null : trail.last.id;

  @override
  void initState() {
    super.initState();
    final start = widget.start;
    if (start == null) {
      load();
    } else {
      widget.repo
          .folderPath(widget.caseId, start)
          .then(
            (path) {
              if (!mounted) return;
              trail = path;
              load();
            },
            onError: (_) {
              load();
            },
          );
    }
  }

  Future<void> load() async {
    final attempt = ++revision;
    setState(() {
      folders = null;
      failed = false;
    });
    try {
      final list = await widget.repo.folders(widget.caseId, current);
      if (mounted && attempt == revision) setState(() => folders = list);
    } catch (_) {
      if (mounted && attempt == revision) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final visible = [
      for (final f in folders ?? const <CaseFolder>[])
        if (!widget.hidden.contains(f.id)) f,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: trail.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        label(context, 'All documents', '전체 서류'),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: b.text,
                        ),
                      ),
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const ValueKey('folder-picker-up'),
                        onPressed: () {
                          setState(() => trail = [...trail]..removeLast());
                          load();
                        },
                        icon: const Icon(Icons.arrow_back, size: 16),
                        label: Text(trail.last.name),
                      ),
                    ),
            ),
            Expanded(
              child: failed
                  ? Center(
                      child: TextButton(
                        onPressed: load,
                        child: Text(
                          label(
                            context,
                            'Could not load folders. Try again',
                            '폴더를 불러오지 못했습니다. 다시 시도',
                          ),
                        ),
                      ),
                    )
                  : folders == null
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                  ? Center(
                      child: Text(
                        label(context, 'No folders here.', '폴더가 없습니다.'),
                        style: TextStyle(color: b.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final f in visible)
                          InkWell(
                            key: ValueKey('folder-picker-${f.id}'),
                            onTap: () {
                              setState(
                                () => trail = [
                                  ...trail,
                                  (
                                    id: f.id,
                                    name: f.name,
                                    parentId: f.parentId,
                                  ),
                                ],
                              );
                              load();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.folder, color: b.accent),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      f.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: b.text),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, color: b.muted),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(label(context, 'Cancel', '취소')),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('folder-picker-here'),
                    onPressed: current == widget.start
                        ? null
                        : () => Navigator.pop<FolderChoice>(context, (
                            folderId: current,
                          )),
                    child: Text(label(context, 'Move here', '여기로 이동')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum FolderAction { rename, move, archive }

/// One folder: tap to go in, ⋯ to rename, move or archive it. Folders the AI made say so.
class FolderCard extends StatelessWidget {
  const FolderCard({
    super.key,
    required this.folder,
    required this.onOpen,
    required this.onAction,
  });
  final CaseFolder folder;
  final VoidCallback onOpen;
  final ValueChanged<FolderAction> onAction;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final f = folder;
    return Container(
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: b.line),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('folder-${f.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
            child: Row(
              children: [
                Icon(Icons.folder, color: b.accent, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              f.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: b.text,
                              ),
                            ),
                          ),
                          if (f.origin == 'AI')
                            Tooltip(
                              message: label(
                                context,
                                'Sorted by AI',
                                'AI가 분류함',
                              ),
                              child: Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: b.line.withValues(alpha: .6),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  'AI',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: b.muted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Text(
                        [
                          filesCount(context, f.documentCount),
                          if (f.totalBytes > 0) formatBytes(f.totalBytes),
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: b.muted),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<FolderAction>(
                  key: ValueKey('folder-menu-${f.id}'),
                  tooltip: label(
                    context,
                    'Folder actions for ${f.name}',
                    '${f.name} 폴더 작업',
                  ),
                  onSelected: onAction,
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: FolderAction.rename,
                      child: Text(label(ctx, 'Rename', '이름 바꾸기')),
                    ),
                    PopupMenuItem(
                      value: FolderAction.move,
                      child: Text(label(ctx, 'Move to…', '이동…')),
                    ),
                    PopupMenuItem(
                      value: FolderAction.archive,
                      child: Text(label(ctx, 'Archive folder', '폴더 보관')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "All documents › Evidence › 2024": the way back up from the open folder.
class FolderBreadcrumbs extends StatelessWidget {
  const FolderBreadcrumbs({super.key, required this.path, required this.open});
  final List<FolderCrumb> path;
  final ValueChanged<String?> open;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    Widget step(String text, VoidCallback? onTap, Key key) => onTap == null
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              text,
              key: key,
              style: TextStyle(fontWeight: FontWeight.w700, color: b.text),
            ),
          )
        : TextButton(
            key: key,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(0, 44),
              foregroundColor: b.muted,
            ),
            onPressed: onTap,
            child: Text(text),
          );
    return Semantics(
      container: true,
      label: label(context, 'Folder path', '폴더 경로'),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          step(
            label(context, 'All documents', '전체 서류'),
            () => open(null),
            const ValueKey('crumb-root'),
          ),
          for (final (i, c) in path.indexed) ...[
            Icon(Icons.chevron_right, size: 16, color: b.muted),
            step(
              c.name,
              i == path.length - 1 ? null : () => open(c.id),
              ValueKey('crumb-${c.id}'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Archived folders, with Restore and Delete. Like a document, a folder can only be deleted once
/// it's archived. Folded until opened.
class ArchivedFolders extends StatelessWidget {
  const ArchivedFolders({
    super.key,
    required this.folders,
    required this.onRestore,
    required this.onDelete,
  });
  final List<CaseFolder> folders;
  final ValueChanged<CaseFolder> onRestore, onDelete;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (folders.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: b.line),
      ),
      child: ExpansionTile(
        key: const ValueKey('archived-folders'),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.inventory_2_outlined, color: b.muted),
        title: Text(
          label(
            context,
            'Archived folders (${folders.length})',
            '보관된 폴더 (${folders.length})',
          ),
          style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
        ),
        children: [
          for (final f in folders)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
              child: Row(
                children: [
                  Icon(Icons.folder_outlined, color: b.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          f.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: b.text,
                          ),
                        ),
                        Text(
                          filesCount(context, f.documentCount),
                          style: TextStyle(fontSize: 12, color: b.muted),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: ValueKey('restore-${f.id}'),
                    onPressed: () => onRestore(f),
                    child: Text(label(context, 'Restore', '복구')),
                  ),
                  TextButton(
                    key: ValueKey('delete-folder-${f.id}'),
                    style: TextButton.styleFrom(foregroundColor: b.danger),
                    onPressed: () => onDelete(f),
                    child: Text(label(context, 'Delete', '삭제')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
