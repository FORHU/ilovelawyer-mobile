import 'original_preview.dart';
import 'package:go_router/go_router.dart';
import '../../design_system/theme.dart';
import '../cases/client_shell.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import 'documents_repository.dart';
export 'documents_repository.dart'
    show DocumentsRepository, DocumentActionException;

class CaseDocuments extends StatelessWidget {
  const CaseDocuments({
    super.key,
    required this.caseId,
    required this.repository,
    this.pickFiles = openFiles,
    this.takeInitialFiles,
    this.inCaseWorkspace = false,
  });
  final List<XFile> Function()? takeInitialFiles;
  final bool inCaseWorkspace;
  final String caseId;
  final DocumentsRepository repository;
  final Future<List<XFile>> Function() pickFiles;
  @override
  Widget build(BuildContext context) => _LibraryScreen(
    key: ValueKey(caseId),
    caseId: caseId,
    inCaseWorkspace: inCaseWorkspace,
    repo: repository,
    pickFiles: pickFiles,
    takeInitialFiles: takeInitialFiles,
  );
}

class _LibraryScreen extends StatefulWidget {
  const _LibraryScreen({
    super.key,
    required this.caseId,
    required this.repo,
    required this.pickFiles,
    required this.takeInitialFiles,
    required this.inCaseWorkspace,
  });
  final List<XFile> Function()? takeInitialFiles;
  final String caseId;
  final bool inCaseWorkspace;
  final DocumentsRepository repo;
  final Future<List<XFile>> Function() pickFiles;
  @override
  State<_LibraryScreen> createState() => _LibraryState();
}

enum _Stage { queued, sending, confirming, failed, cancelled }

class _Entry {
  _Entry(this.item);
  final PendingEvidence item;
  UploadControl control = UploadControl();
  _Stage stage = _Stage.queued;
  int percent = 0;
  DocumentProblem? failure;
}

class _LibraryState extends State<_LibraryScreen> {
  CaseLibrary? library;
  final queue = <_Entry>[];
  String? folder;
  bool loadFailed = false;
  AppLocalizations get strings => AppLocalizations.of(context)!;
  String explain(DocumentProblem problem) => switch (problem) {
    DocumentProblem.cancelled => strings.docCancelled,
    DocumentProblem.originalUnavailable => strings.docNoOriginal,
    DocumentProblem.openFailed => strings.docOpenFail,
    DocumentProblem.secureAddress => strings.docSecureUrl,
    DocumentProblem.storageFailed => strings.docStorageFail,
  };
  String statusLabel(String status) => switch (status) {
    "READY" => strings.docReady,
    "PROCESSING" => strings.docProcessing,
    "PENDING" => strings.docPending,
    "FAILED" => strings.docFailed,
    _ => '',
  };
  String query = '';
  bool unfiledOnly = false, draining = false, picking = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    reload();
    final files = widget.takeInitialFiles?.call() ?? const <XFile>[];
    if (files.isNotEmpty) {
      enqueue(files, null, {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(drain());
      });
    }
  }

  @override
  void dispose() {
    for (final row in queue) {
      row.control.cancel();
    }
    super.dispose();
  }

  Future<void> reload() async {
    final attempt = ++revision;
    try {
      final result = await widget.repo.load(widget.caseId);
      if (mounted && attempt == revision) {
        setState(() {
          library = result;
          loadFailed = false;
          if (folder != null && !result.folders.contains(folder)) folder = null;
        });
      }
    } catch (_) {
      if (mounted && attempt == revision) {
        setState(() => loadFailed = true);
      }
    }
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> addFolder() async {
    var name = '';
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.docCreateFolder),
        content: TextField(
          autofocus: true,
          maxLength: 200,
          decoration: InputDecoration(labelText: strings.docFolderName),
          onChanged: (val) => name = val.trim(),
          onSubmitted: (val) {
            if (val.trim().isNotEmpty) Navigator.pop(ctx, val.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () {
              if (name.isNotEmpty) Navigator.pop(ctx, name);
            },
            child: Text(strings.docCreate),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      final created = await widget.repo.createFolder(widget.caseId, chosen);
      if (!mounted) return;
      setState(() {
        folder = created;
        unfiledOnly = false;
      });
      await reload();
    } catch (_) {
      if (mounted) notice(strings.docCreateFail);
    }
  }

  Future<void> move(EvidenceFile file) async {
    final choices = <String?>[null, ...?library?.folders];
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                strings.docMove(file.name),
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            for (final (i, name) in choices.indexed)
              ListTile(
                title: Text(name ?? strings.docUnfiled),
                trailing: name == file.folder ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, i),
              ),
          ],
        ),
      ),
    );
    if (index == null || !mounted || choices[index] == file.folder) return;
    try {
      await widget.repo.move(widget.caseId, file.id, choices[index]);
      await reload();
    } catch (_) {
      if (mounted) notice(strings.docMoveFail);
    }
  }

  Future<void> open(EvidenceFile file) async {
    try {
      await showCaseOriginal(
        context,
        widget.repo,
        widget.caseId,
        file.id,
        file.name,
      );
    } on DocumentActionException catch (e) {
      if (mounted) notice(explain(e.problem));
    } catch (_) {
      if (mounted) notice(strings.docOpenFail);
    }
  }

  void enqueue(List<XFile> files, String? destination, Set<String> paths) {
    for (final file in files) {
      if (file.path.isEmpty || paths.add(file.path)) {
        queue.add(_Entry(PendingEvidence(file, destination)));
      }
    }
  }

  Future<void> pick() async {
    if (picking) return;
    final destination = folder;
    // Include uploads that may finish while the picker is open.
    final paths = {
      for (final row in queue)
        if (row.item.folder == destination) row.item.file.path,
    };
    setState(() => picking = true);
    try {
      final files = await widget.pickFiles();
      if (!mounted || files.isEmpty) return;
      setState(() => enqueue(files, destination, paths));
      unawaited(drain());
    } catch (_) {
      if (mounted) notice(strings.docPickFail);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> drain() async {
    if (draining) return;
    draining = true;
    var refresh = false;
    try {
      while (mounted) {
        final row = queue.where((e) => e.stage == _Stage.queued).firstOrNull;
        if (row == null) break;
        setState(() => row.stage = _Stage.sending);
        try {
          await widget.repo.upload(
            widget.caseId,
            row.item,
            row.control,
            progress: (bytes, total) {
              final percent = total == 0
                  ? 0
                  : (100 * bytes / total).floor().clamp(0, 100);
              if (mounted && percent != row.percent) {
                setState(() => row.percent = percent);
              }
            },
            confirming: () {
              if (mounted) setState(() => row.stage = _Stage.confirming);
            },
          );
          if (!mounted) return;
          setState(() => queue.remove(row));
          refresh = true;
        } catch (e) {
          if (!mounted) return;
          setState(() {
            row.stage = row.control.cancelled
                ? _Stage.cancelled
                : _Stage.failed;
            row.failure = e is DocumentActionException ? e.problem : null;
          });
          if (row.item.needsConfirmation) refresh = true;
        }
      }
    } finally {
      draining = false;
      if (refresh && mounted) await reload();
    }
  }

  Widget uploadRow(_Entry row) {
    final retry = row.stage == _Stage.failed || row.stage == _Stage.cancelled;
    final status = switch (row.stage) {
      _Stage.queued => strings.docWaiting,
      _Stage.sending => strings.docSending(row.percent),
      _Stage.confirming => strings.docConfirming,
      _Stage.cancelled => strings.docCancelled,
      _Stage.failed =>
        row.item.needsConfirmation
            ? strings.docAmbiguous
            : row.failure == null
            ? strings.docUploadFail
            : explain(row.failure!),
    };
    return ListTile(
      leading: const Icon(Icons.upload_file),
      title: Text(row.item.file.name),
      subtitle: Text(status),
      trailing: retry
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: strings.docRetryUpload,
                  icon: const Icon(Icons.refresh),
                  onPressed: () {
                    setState(() {
                      row.control = UploadControl();
                      row.stage = _Stage.queued;
                      row.percent = 0;
                    });
                    unawaited(drain());
                  },
                ),
                IconButton(
                  tooltip: strings.docDismissUpload,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => queue.remove(row)),
                ),
              ],
            )
          : row.stage == _Stage.confirming
          ? null
          : IconButton(
              tooltip: strings.docCancelUpload,
              icon: const Icon(Icons.close),
              onPressed: () {
                row.control.cancel();
                if (row.stage == _Stage.queued) {
                  setState(() => row.stage = _Stage.cancelled);
                }
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = library;
    final term = query.trim().toLowerCase();
    final files =
        data?.files
            .where(
              (f) =>
                  (folder != null
                      ? f.folder == folder
                      : !unfiledOnly || f.folder == null) &&
                  (term.isEmpty ||
                      f.name.toLowerCase().contains(term) ||
                      (f.note ?? '').toLowerCase().contains(term)),
            )
            .toList() ??
        [];
    final recent = [...?data?.files]
      ..sort(
        (a, b) => (b.added?.millisecondsSinceEpoch ?? 0).compareTo(
          a.added?.millisecondsSinceEpoch ?? 0,
        ),
      );
    final casePath = '/cases/${Uri.encodeComponent(widget.caseId)}';
    return Scaffold(
      appBar: AppBar(
        title: Text(data?.title ?? strings.documents, style: display(22)),
        bottom: widget.inCaseWorkspace
            ? PreferredSize(
                preferredSize: const Size.fromHeight(45),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton(
                      onPressed: () => context.go(casePath),
                      child: Text(label(context, 'Interview', '인터뷰')),
                    ),
                    TextButton(
                      onPressed: () => context.go('$casePath?tab=overview'),
                      child: Text(label(context, 'Overview', '개요')),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: Brand.of(context).accent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(strings.documents),
                      ),
                    ),
                  ],
                ),
              )
            : null,
        actions: [
          IconButton(
            tooltip: strings.docRefresh,
            icon: const Icon(Icons.refresh),
            onPressed: reload,
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: reload,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: SliverList.list(
                  children: [
                    if (widget.inCaseWorkspace) ...[
                      FolderCover(strings.documents),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: strings.docSearch,
                              border: const OutlineInputBorder(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(14),
                                ),
                              ),
                            ),
                            onChanged: (v) => setState(() => query = v),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.icon(
                          onPressed: picking ? null : pick,
                          icon: const Icon(Icons.upload, size: 18),
                          label: Text(strings.docAdd),
                        ),
                      ],
                    ),
                    if (data != null &&
                        widget.inCaseWorkspace &&
                        query.isEmpty &&
                        folder == null &&
                        !unfiledOnly &&
                        recent.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        label(context, 'Recent files', '최근 파일'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final f in recent.take(5))
                              Card(
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => open(f),
                                  child: SizedBox(
                                    width: 140,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        ColoredBox(
                                          color: Brand.of(
                                            context,
                                          ).danger.withValues(alpha: .14),
                                          child: Padding(
                                            padding: EdgeInsets.all(20),
                                            child: Icon(
                                              Icons.insert_drive_file_outlined,
                                              color: Brand.of(context).danger,
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Text(
                                            f.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            label(context, 'Folders', '폴더'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: addFolder,
                          icon: const Icon(Icons.add),
                          label: Text(strings.docCreateFolder),
                        ),
                      ],
                    ),
                    if (data != null) ...[
                      if (widget.inCaseWorkspace && data.folders.isNotEmpty)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final f in data.folders)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(f),
                                    avatar: const Icon(
                                      Icons.folder_outlined,
                                      size: 18,
                                    ),
                                    selected: folder == f,
                                    onSelected: (on) => setState(() {
                                      folder = on ? f : null;
                                      unfiledOnly = false;
                                    }),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (widget.inCaseWorkspace)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            label(context, 'All documents', '전체 서류'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      DropdownMenu<int>(
                        key: ValueKey((
                          folder,
                          unfiledOnly,
                          data.folders.join('\u0000'),
                        )),
                        expandedInsets: EdgeInsets.zero,
                        label: Text(strings.docFolder),
                        initialSelection: folder == null
                            ? (unfiledOnly ? 1 : 0)
                            : data.folders.indexOf(folder!) + 2,
                        dropdownMenuEntries: [
                          DropdownMenuEntry(
                            value: 0,
                            label: strings.docAllFiles,
                          ),
                          DropdownMenuEntry(
                            value: 1,
                            label: strings.docUnfiled,
                          ),
                          for (final (i, n) in data.folders.indexed)
                            DropdownMenuEntry(value: i + 2, label: n),
                        ],
                        onSelected: (n) {
                          if (n != null) {
                            setState(() {
                              unfiledOnly = n == 1;
                              folder = n < 2 ? null : data.folders[n - 2];
                            });
                          }
                        },
                      ),
                    ],
                    if (loadFailed)
                      ListTile(
                        title: Text(strings.docLoad),
                        trailing: TextButton(
                          onPressed: reload,
                          child: Text(strings.retry),
                        ),
                      ),
                    if (data == null && !loadFailed)
                      const LinearProgressIndicator(),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: queue.length,
                itemBuilder: (_, i) => uploadRow(queue[i]),
              ),
              if (data != null && files.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      term.isEmpty ? strings.docEmpty : strings.docNoMatch,
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: files.length,
                itemBuilder: (_, i) {
                  final f = files[i];
                  return ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(f.name),
                    subtitle: Text(
                      [
                        f.folder ?? strings.docUnfiled,
                        statusLabel(f.status),
                      ].where((s) => s.isNotEmpty).join(' · '),
                    ),
                    onTap: () => open(f),
                    trailing: IconButton(
                      tooltip: strings.docMove(f.name),
                      icon: const Icon(Icons.drive_file_move_outline),
                      onPressed: () => move(f),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
