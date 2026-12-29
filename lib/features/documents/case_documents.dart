import 'original_preview.dart';
import 'package:go_router/go_router.dart';
import '../../design_system/theme.dart';
import '../../design_system/load_states.dart';
import '../cases/client_shell.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/app_socket.dart';
import '../../core/network/api_client.dart';
import 'documents_repository.dart';
import 'feed_threads.dart';
import 'folder_tree.dart';
import 'proof_email_picker.dart';
import 'add_proof_sheet.dart';
import 'document_views.dart';
import '../cases/timeline_events.dart';
import '../graph/thumb_cache.dart';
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
    this.embedded = false,
    this.tenant,
  });
  final List<XFile> Function()? takeInitialFiles;
  final bool inCaseWorkspace;

  /// Inside the case page's Documents tab, which has the header and tabs: no app bar of its own.
  final bool embedded;
  final String caseId;

  /// The client's site: Gmail import is offered on UK and PH.
  final String? tenant;
  final DocumentsRepository repository;
  final Future<List<XFile>> Function() pickFiles;
  @override
  Widget build(BuildContext context) => _LibraryScreen(
    key: ValueKey(caseId),
    caseId: caseId,
    inCaseWorkspace: inCaseWorkspace,
    embedded: embedded,
    tenant: tenant,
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
    this.embedded = false,
    this.tenant,
  });
  final List<XFile> Function()? takeInitialFiles;
  final String caseId;
  final bool inCaseWorkspace, embedded;
  final String? tenant;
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

enum _FileAction { open, move, retry, remove }

/// A load's value or its error, so loads started side by side never go unhandled.
typedef _Settled<T> = ({T? value, Object? error});
Future<_Settled<T>> _settle<T>(Future<T> work) => work.then(
  (value) => (value: value, error: null),
  onError: (Object e) => (value: null, error: e),
);

class _LibraryState extends State<_LibraryScreen> {
  CaseLibrary? library;
  final queue = <_Entry>[];

  /// The open folder (null = the top level), its breadcrumb and its subfolders.
  String? folderId;
  List<FolderCrumb> path = const [];
  List<CaseFolder>? level;
  List<CaseFolder> archived = const [];
  bool loadFailed = false, levelFailed = false;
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

  /// Why a FAILED file couldn't be read.
  String failureText(EvidenceFile f) => switch (f.failureReason) {
    'CORRUPTED' => label(
      context,
      'This file is corrupted and cannot be processed.',
      '이 파일은 손상되어 처리할 수 없습니다.',
    ),
    'UNSUPPORTED' => label(
      context,
      'This file format is not supported.',
      '지원하지 않는 파일 형식입니다.',
    ),
    _ => label(
      context,
      'We couldn’t read this file. Try again, or upload a PDF or a clearer scan.',
      '이 파일을 읽지 못했습니다. 다시 시도하거나 PDF 또는 더 선명한 스캔본을 올려 주세요.',
    ),
  };
  String query = '';
  bool draining = false, picking = false;

  /// The case's open evidence gaps and the one worth adding next (null until loaded, or where
  /// the API doesn't offer them).
  MissingEvidence? gaps;
  int revision = 0;

  /// The design's views and filter: the view is remembered per case on this phone.
  DocView view = DocView.feed;
  DocShow show = DocShow.all;

  /// The files the overview cites, once asked for by "Used in overview".
  Set<String>? cited;

  /// The case's timeline events, for the Timeline view's dates.
  List<TimelineEvent>? events;
  bool eventsAsked = false;

  /// The lawyers' comments on the case's files and the client's answers (B6), by file. KR has
  /// none: the lawyer there sees frozen copies, not the client's files.
  Map<String, List<DocumentComment>> comments = const {};
  StreamSubscription<LiveEvent>? liveEvents;
  AppSocket? liveSocket;
  bool get commentsOffered => widget.tenant != 'KR';

  /// Photo and page previews for the Feed and Boxes.
  late final ThumbCache thumbs = ThumbCache(
    caseId: widget.caseId,
    fetch: (id) => widget.repo.previewOriginal(widget.caseId, id),
  )..addListener(_thumbReady);
  void _thumbReady() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    DocViewMemory.read(widget.caseId).then((v) {
      if (mounted) setState(() => view = v);
    });
    reload();
    unawaited(loadGaps());
    final files = widget.takeInitialFiles?.call() ?? const <XFile>[];
    if (files.isNotEmpty) {
      enqueue(files, null, {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(drain());
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final socket = LiveUpdates.maybeOf(context);
    if (identical(socket, liveSocket)) return;
    liveEvents?.cancel();
    liveSocket = socket;
    // A lawyer's new comment shows on its file at once.
    liveEvents = socket?.events.listen((event) {
      if (event.name != 'document:comment' ||
          event.data['caseId'] != widget.caseId ||
          !commentsOffered) {
        return;
      }
      final comment = event.data['comment'];
      if (comment is Map) {
        addComment(DocumentComment.fromJson(comment.cast<String, dynamic>()));
      }
    });
  }

  /// Adds [c] to its file's comments, once.
  void addComment(DocumentComment c) {
    if (!mounted) return;
    final list = comments[c.documentId] ?? const [];
    if (list.any((x) => x.id == c.id)) return;
    setState(
      () => comments = {
        ...comments,
        c.documentId: [...list, c],
      },
    );
  }

  /// The client's answer to a lawyer's comment, shown once the API has it.
  Future<void> replyTo(DocumentComment to, String body) async {
    final sent = await widget.repo.replyToComment(
      widget.caseId,
      to.documentId,
      to.id,
      body,
    );
    addComment(sent);
  }

  @override
  void dispose() {
    liveEvents?.cancel();
    for (final row in queue) {
      row.control.cancel();
    }
    thumbs
      ..removeListener(_thumbReady)
      ..dispose();
    super.dispose();
  }

  Future<void> filters() async {
    final chosen = await showDocumentFilters(context, view: view, show: show);
    if (chosen == null || !mounted) return;
    setState(() {
      view = chosen.$1;
      show = chosen.$2;
    });
    unawaited(DocViewMemory.write(widget.caseId, view));
    if (show == DocShow.overview && cited == null) {
      try {
        final intake = await widget.repo.request(
          'GET',
          '/client/cases/${Uri.encodeComponent(widget.caseId)}/intake',
        );
        if (mounted) setState(() => cited = citedDocuments(intake));
      } catch (_) {
        if (mounted) setState(() => cited = const {});
      }
    }
  }

  Future<void> loadEvents() async {
    eventsAsked = true;
    try {
      final list = await TimelineApi(widget.repo.request).events(widget.caseId);
      if (mounted) setState(() => events = list);
    } catch (_) {
      if (mounted) setState(() => events = const []);
    }
  }

  /// Upload documents: the shared Add proof sheet at the top level; inside a folder, the phone's
  /// picker, so the files land in that folder.
  Future<void> uploadDocuments() async {
    final tenant = widget.tenant;
    if (tenant != null && folderId == null) {
      if (await showAddProofSheet(
        context,
        documents: widget.repo,
        caseId: widget.caseId,
        tenant: tenant,
      )) {
        await reload();
        if (mounted) await loadGaps();
      }
      return;
    }
    await pick();
  }

  /// The case's files, and the open folder's subfolders and breadcrumb, side by side: a folder
  /// that won't load doesn't hide the files.
  Future<void> reload() async {
    final attempt = ++revision;
    final at = folderId;
    final repo = widget.repo, caseId = widget.caseId;
    final files = _settle(repo.load(caseId));
    final folders = _settle(repo.folders(caseId, at));
    final crumbs = _settle(
      at == null
          ? Future.value(const <FolderCrumb>[])
          : repo.folderPath(caseId, at),
    );
    final shelved = _settle(
      at == null ? repo.archivedFolders(caseId) : Future.value(archived),
    );
    final said = commentsOffered
        ? _settle(repo.documentComments(caseId))
        : null;
    bool current() => mounted && attempt == revision;
    final loaded = await files;
    if (!current()) return;
    setState(() {
      if (loaded.value case final result?) library = result;
      loadFailed = loaded.error != null;
    });
    final (list, trail, gone) = (await folders, await crumbs, await shelved);
    if (!current()) return;
    setState(() {
      levelFailed = list.error != null || trail.error != null;
      if (list.value case final l?) level = l;
      if (trail.value case final t?) path = t;
      if (gone.value case final g?) archived = g;
    });
    // Comments are extra: a list that won't load leaves the files as they are.
    final notes = await said;
    if (!current()) return;
    if (notes?.value case final list?) {
      setState(() => comments = commentsByDocument(list));
    }
  }

  Future<void> loadGaps() async {
    final next = await widget.repo.missingEvidence(widget.caseId);
    if (mounted) setState(() => gaps = next);
  }

  /// Adds a file for the suggested gap: it goes into the upload list like any other and the
  /// API links it to the gap.
  Future<void> uploadForGap(EvidenceGap gap) async {
    if (picking) return;
    setState(() => picking = true);
    try {
      final files = await widget.pickFiles();
      if (!mounted || files.isEmpty) return;
      setState(
        () => queue.add(
          _Entry(
            PendingEvidence(
              files.first,
              null,
              folderId: folderId,
              missingEvidenceId: gap.id,
            ),
          ),
        ),
      );
      unawaited(drain());
    } catch (_) {
      if (mounted) notice(strings.docPickFail);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Widget gapBanner(EvidenceGap gap) {
    final b = Brand.of(context);
    final ask = gaps?.message;
    return Card(
      key: const ValueKey('evidence-gap-banner'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lightbulb_outline, size: 18, color: b.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: label(
                            context,
                            'Worth adding: ',
                            '추가하면 좋은 자료: ',
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: ask != null && ask.trim().isNotEmpty
                              ? ask
                              : gap.label,
                        ),
                        if (gap.detail case final detail?
                            when detail.trim().isNotEmpty)
                          TextSpan(text: ' ($detail)'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('evidence-gap-upload'),
                  onPressed: picking ? null : () => uploadForGap(gap),
                  icon: const Icon(Icons.upload, size: 18),
                  label: Text(label(context, 'Upload', '업로드')),
                ),
                if (widget.inCaseWorkspace && gmailOffered(widget.tenant))
                  OutlinedButton.icon(
                    key: const ValueKey('evidence-gap-gmail'),
                    onPressed: () async {
                      final added = await importFromGmail(
                        context,
                        widget.repo,
                        widget.caseId,
                        tenant: widget.tenant!,
                        missingEvidenceId: gap.id,
                      );
                      if (added && mounted) {
                        await reload();
                        await loadGaps();
                      }
                    },
                    icon: const Icon(Icons.mail_outline, size: 18),
                    label: Text(label(context, 'Add from Gmail', 'Gmail에서 추가')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  String errorText(Object e, String fallback) =>
      e is ApiException && e.message.isNotEmpty ? e.message : fallback;

  /// Goes into a folder (null = the top level), showing its name straight away.
  void openFolder(String? id, {String? name, String? parentId}) {
    if (id == folderId) return;
    setState(() {
      folderId = id;
      level = null;
      levelFailed = false;
      final at = path.indexWhere((c) => c.id == id);
      path = id == null
          ? const []
          : at >= 0
          ? path.sublist(0, at + 1)
          : [...path, (id: id, name: name ?? '…', parentId: parentId)];
    });
    reload();
  }

  Future<void> run(Future<void> Function() work, String failed) async {
    try {
      await work();
    } catch (e) {
      if (mounted) notice(errorText(e, failed));
    }
    if (mounted) await reload();
  }

  Future<void> addFolder() async {
    final name = await askFolderName(
      context,
      title: strings.docCreateFolder,
      action: strings.docCreate,
      fieldLabel: strings.docFolderName,
      cancel: strings.cancel,
    );
    if (name == null || !mounted) return;
    await run(
      () => widget.repo.createFolderIn(widget.caseId, name, folderId),
      strings.docCreateFail,
    );
  }

  Future<void> folderAction(CaseFolder f, FolderAction action) async {
    switch (action) {
      case FolderAction.rename:
        final name = await askFolderName(
          context,
          title: label(context, 'Rename folder', '폴더 이름 바꾸기'),
          action: label(context, 'Rename', '이름 바꾸기'),
          fieldLabel: strings.docFolderName,
          cancel: strings.cancel,
          initial: f.name,
        );
        if (name == null || !mounted) return;
        await run(
          () => widget.repo.renameFolder(widget.caseId, f.id, name),
          label(
            context,
            'Could not rename the folder. Try again.',
            '폴더 이름을 바꾸지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      case FolderAction.move:
        final to = await pickFolder(
          context,
          repo: widget.repo,
          caseId: widget.caseId,
          title: strings.docMove(f.name),
          start: f.parentId,
          hidden: {f.id},
        );
        if (to == null || !mounted) return;
        await run(
          () => widget.repo.moveFolder(widget.caseId, f.id, to.folderId),
          label(
            context,
            'Could not move the folder. Try again.',
            '폴더를 이동하지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      case FolderAction.archive:
        if (!await confirmFolder(context, delete: false, folder: f)) return;
        if (!mounted) return;
        await run(
          () => widget.repo.archiveFolder(widget.caseId, f.id),
          label(
            context,
            'Could not archive the folder. Try again.',
            '폴더를 보관하지 못했습니다. 다시 시도해 주세요.',
          ),
        );
    }
  }

  Future<void> restoreFolder(CaseFolder f) => run(
    () => widget.repo.unarchiveFolder(widget.caseId, f.id),
    label(
      context,
      'Could not restore the folder. Try again.',
      '폴더를 복구하지 못했습니다. 다시 시도해 주세요.',
    ),
  );

  Future<void> deleteFolder(CaseFolder f) async {
    if (!await confirmFolder(context, delete: true, folder: f)) return;
    if (!mounted) return;
    await run(
      () => widget.repo.deleteFolder(widget.caseId, f.id),
      label(
        context,
        'Could not delete the folder. Try again.',
        '폴더를 삭제하지 못했습니다. 다시 시도해 주세요.',
      ),
    );
  }

  Future<void> fileAction(EvidenceFile file, _FileAction action) async {
    switch (action) {
      case _FileAction.open:
        await open(file);
      case _FileAction.move:
        await move(file);
      case _FileAction.retry:
        await run(
          () => widget.repo.retryDocument(widget.caseId, file.id),
          label(
            context,
            'Could not read the file again. Try again.',
            '파일을 다시 읽지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      case _FileAction.remove:
        await remove(file);
    }
  }

  Future<void> move(EvidenceFile file) async {
    final to = await pickFolder(
      context,
      repo: widget.repo,
      caseId: widget.caseId,
      title: strings.docMove(file.name),
      start: file.folderId,
    );
    if (to == null || !mounted) return;
    try {
      await widget.repo.moveToFolder(widget.caseId, [file.id], to.folderId);
      if (mounted) notice(label(context, 'Moved.', '이동했습니다.'));
    } catch (_) {
      if (mounted) notice(strings.docMoveFail);
    }
    if (mounted) await reload();
  }

  Future<void> remove(EvidenceFile file) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(file.name),
        content: Text(
          label(
            ctx,
            'Remove this document? The overview will need updating.',
            '이 서류를 삭제할까요? 개요를 다시 업데이트해야 합니다.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('file-remove-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Brand.of(ctx).danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label(ctx, 'Remove', '삭제')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await run(
      () => widget.repo.deleteDocument(widget.caseId, file.id),
      label(
        context,
        'Could not remove the document. Try again.',
        '서류를 삭제하지 못했습니다. 다시 시도해 주세요.',
      ),
    );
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
        queue.add(_Entry(PendingEvidence(file, null, folderId: destination)));
      }
    }
  }

  /// Files over 100 MB can use a lot of mobile data, so they go up only after a yes. There's
  /// no size limit; a no keeps the smaller files in the pick.
  Future<List<XFile>> confirmLarge(List<XFile> files) async {
    final sizes = await Future.wait(files.map((f) => f.length()));
    var total = 0, count = 0;
    for (final size in sizes) {
      if (size > widget.repo.largeFiles) {
        total += size;
        count++;
      }
    }
    if (count == 0 || !mounted) return files;
    final size = formatBytes(total);
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('large-upload-prompt'),
        title: Text(label(context, 'Large upload', '큰 파일 업로드')),
        content: Text(
          count == 1
              ? label(
                  context,
                  'This file is $size. It can use a lot of mobile data, so Wi-Fi is best. Keep the app open until it finishes.',
                  '이 파일은 $size입니다. 모바일 데이터를 많이 쓸 수 있으니 Wi-Fi를 권장합니다. 끝날 때까지 앱을 열어 두세요.',
                )
              : label(
                  context,
                  'These $count files come to $size. They can use a lot of mobile data, so Wi-Fi is best. Keep the app open until they finish.',
                  '이 파일 $count개는 모두 $size입니다. 모바일 데이터를 많이 쓸 수 있으니 Wi-Fi를 권장합니다. 끝날 때까지 앱을 열어 두세요.',
                ),
        ),
        actions: [
          TextButton(
            key: const Key('large-upload-skip'),
            onPressed: () => Navigator.pop(context, false),
            child: Text(label(context, 'Not now', '나중에')),
          ),
          FilledButton(
            key: const Key('large-upload-go'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(label(context, 'Upload', '업로드')),
          ),
        ],
      ),
    );
    if (go == true) return files;
    return [
      for (var i = 0; i < files.length; i++)
        if (sizes[i] <= widget.repo.largeFiles) files[i],
    ];
  }

  Future<void> pick() async {
    if (picking) return;
    final destination = folderId;
    // Include uploads that may finish while the picker is open.
    final paths = {
      for (final row in queue)
        if (row.item.folderId == destination) row.item.file.path,
    };
    setState(() => picking = true);
    try {
      var files = await widget.pickFiles();
      if (!mounted || files.isEmpty) return;
      files = await confirmLarge(files);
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
      if (refresh && mounted) {
        await reload();
        if (mounted) await loadGaps();
      }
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

  Widget fileRow(EvidenceFile f) {
    final b = Brand.of(context);
    final failed = f.status == 'FAILED';
    return ListTile(
      key: ValueKey('file-${f.id}'),
      leading: Icon(
        failed ? Icons.error_outline : Icons.insert_drive_file_outlined,
        color: failed ? b.danger : null,
      ),
      title: Text(f.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              f.folderName ?? strings.docUnfiled,
              statusLabel(f.status),
              if (f.size case final size?) formatBytes(size),
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
          ...fileNotes(f),
        ],
      ),
      onTap: () => open(f),
      trailing: fileMenu(f),
    );
  }

  Widget fileMenu(EvidenceFile f) {
    final failed = f.status == 'FAILED';
    return PopupMenuButton<_FileAction>(
      key: ValueKey('file-menu-${f.id}'),
      tooltip: label(context, 'File actions for ${f.name}', '${f.name} 파일 작업'),
      onSelected: (action) => fileAction(f, action),
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: _FileAction.open,
          child: Text(label(ctx, 'Open', '열기')),
        ),
        PopupMenuItem(
          value: _FileAction.move,
          child: Text(label(ctx, 'Move to folder', '폴더로 이동')),
        ),
        if (failed)
          PopupMenuItem(
            value: _FileAction.retry,
            child: Text(label(ctx, 'Retry reading', '다시 읽기')),
          ),
        PopupMenuItem(
          value: _FileAction.remove,
          child: Text(
            label(ctx, 'Remove', '삭제'),
            style: TextStyle(color: Brand.of(ctx).danger),
          ),
        ),
      ],
    );
  }

  /// The lines under a file: why it failed, and the gap it was added for.
  List<Widget> fileNotes(EvidenceFile f) {
    final b = Brand.of(context);
    return [
      if (f.status == 'FAILED')
        Text(failureText(f), style: TextStyle(fontSize: 12, color: b.danger)),
      if (gaps?.filledBy(f.id) case final gap?)
        Text(
          label(context, 'Added for: ${gap.label}', '요청 자료: ${gap.label}'),
          key: ValueKey('file-gap-${f.id}'),
          style: TextStyle(fontSize: 12, color: b.accent),
        ),
    ];
  }

  /// A Feed post: the kind, title and day, the file itself, then the client's note.
  Widget feedPost(EvidenceFile f) {
    final b = Brand.of(context);
    final kind = kindOfFile(f);
    thumbs.want(f.id, null, f.name);
    final meta = [
      if (f.added case final at?) fileDay(context, at),
      statusLabel(f.status),
      ?f.folderName,
    ].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: b.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: b.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('file-${f.id}'),
          onTap: () => open(f),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 4, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: b.accent.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(kindIcon(kind), size: 18, color: b.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: b.text,
                            ),
                          ),
                          if (meta.isNotEmpty)
                            Text(
                              meta,
                              style: TextStyle(fontSize: 12, color: b.muted),
                            ),
                        ],
                      ),
                    ),
                    fileMenu(f),
                  ],
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: FeedMedia(file: f, thumb: thumbs.thumbOf(f.id)),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: FeedNote(file: f),
                ),
                if (f.question != null && f.answer != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10, top: 10),
                    child: FeedQuestion(file: f),
                  ),
                if (comments[f.id] case final said? when said.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 10, top: 2),
                    child: FeedComments(
                      documentId: f.id,
                      comments: said,
                      onReply: replyTo,
                    ),
                  ),
                ...fileNotes(f),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A Boxes square: the picture or the kind's icon, a green tick once it's explained.
  Widget box(EvidenceFile f) {
    final b = Brand.of(context);
    thumbs.want(f.id, null, f.name);
    final thumb = thumbs.thumbOf(f.id);
    return Material(
      color: b.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: b.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('file-${f.id}'),
        onTap: () => open(f),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumb is PictureThumb)
                    RawImage(image: thumb.image, fit: BoxFit.cover)
                  else
                    ColoredBox(
                      color: b.accent.withValues(alpha: .08),
                      child: Icon(
                        kindIcon(kindOfFile(f)),
                        size: 30,
                        color: b.accent,
                      ),
                    ),
                  if (explained(f))
                    Positioned(
                      top: 6,
                      right: 6,
                      child: CircleAvatar(
                        key: ValueKey('box-explained-${f.id}'),
                        radius: 10,
                        backgroundColor: b.success,
                        child: const Icon(
                          Icons.check,
                          size: 13,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Text(
                f.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: b.text),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = library;
    final term = query.trim().toLowerCase();
    final browsing = term.isEmpty;
    final files =
        data?.files
            .where(
              (f) => browsing
                  ? folderId == null || f.folderId == folderId
                  : [
                      f.name,
                      f.note,
                      f.folderName,
                      f.folder,
                    ].any((s) => (s ?? '').toLowerCase().contains(term)),
            )
            .where((f) => showsFile(f, show, cited ?? const {}))
            .toList() ??
        [];
    if (view == DocView.timeline && !eventsAsked) unawaited(loadEvents());
    final b = Brand.of(context);
    final folders = level ?? const <CaseFolder>[];
    final casePath = '/cases/${Uri.encodeComponent(widget.caseId)}';
    final listName = !browsing
        ? label(context, 'Search results', '검색 결과')
        : folderId == null
        ? label(context, 'All documents', '전체 서류')
        : (path.lastOrNull?.name ?? '…');
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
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
                            onPressed: () =>
                                context.go('$casePath?tab=overview'),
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
      // The design's sticky dark Upload button, with what it takes.
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                key: const ValueKey('documents-upload'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: b.inverse,
                  foregroundColor: b.onInverse,
                ),
                onPressed: picking ? null : uploadDocuments,
                icon: const Icon(Icons.upload, size: 18),
                label: Text(label(context, 'Upload documents', '서류 올리기')),
              ),
              const SizedBox(height: 6),
              Text(
                label(
                  context,
                  'PDF, Word, Excel, photos, audio and video',
                  'PDF, Word, Excel, 사진, 오디오, 동영상',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: b.muted),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        top: !widget.embedded,
        child: PopScope(
          // Back goes up a folder before it leaves the Documents tab.
          canPop: folderId == null,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && folderId != null) {
              final parent = path.length > 1 ? path[path.length - 2] : null;
              openFolder(parent?.id);
            }
          },
          child: RefreshIndicator(
            onRefresh: () => Future.wait([reload(), loadGaps()]),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  sliver: SliverList.list(
                    children: [
                      // The title with its count, then search and Filter.
                      Row(
                        key: const ValueKey('documents-title'),
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            strings.documents,
                            style: display(26).copyWith(color: b.text),
                          ),
                          if (data != null) ...[
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '${data.files.length}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: b.muted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('documents-search'),
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search),
                                hintText: strings.docSearch,
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(color: b.line),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(color: b.line),
                                ),
                              ),
                              onChanged: (v) => setState(() => query = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Badge(
                            isLabelVisible: show != DocShow.all,
                            backgroundColor: b.accent,
                            smallSize: 9,
                            child: OutlinedButton.icon(
                              key: const ValueKey('documents-filter'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 46),
                                side: BorderSide(color: b.line),
                              ),
                              onPressed: filters,
                              icon: const Icon(Icons.tune, size: 18),
                              label: Text(label(context, 'Filter', '필터')),
                            ),
                          ),
                        ],
                      ),
                      if (browsing && folderId == null)
                        if (gaps?.next case final gap?
                            when gap.filledByDocumentId == null)
                          gapBanner(gap),
                      if (widget.inCaseWorkspace &&
                          gmailOffered(widget.tenant)) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const ValueKey('documents-gmail'),
                            onPressed: () async {
                              final added = await importFromGmail(
                                context,
                                widget.repo,
                                widget.caseId,
                                tenant: widget.tenant!,
                              );
                              if (added && mounted) await reload();
                            },
                            icon: const Icon(Icons.mail_outline, size: 18),
                            label: Text(
                              label(
                                context,
                                'Find emails in Gmail',
                                'Gmail에서 이메일 찾기',
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (browsing && folderId != null) ...[
                        const SizedBox(height: 8),
                        FolderBreadcrumbs(path: path, open: openFolder),
                      ],
                      if (browsing) ...[
                        const SizedBox(height: 12),
                        FolderChips(
                          folders: folders,
                          openId: folderId,
                          onOpen: (f) => f == null
                              ? openFolder(null)
                              : openFolder(
                                  f.id,
                                  name: f.name,
                                  parentId: f.parentId,
                                ),
                          onAction: folderAction,
                          onCreate: addFolder,
                        ),
                        if (levelFailed)
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  label(
                                    context,
                                    'Could not load folders.',
                                    '폴더를 불러오지 못했습니다.',
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: reload,
                                child: Text(strings.retry),
                              ),
                            ],
                          ),
                      ],
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          data == null
                              ? listName
                              : '$listName (${files.length})',
                          key: const ValueKey('documents-list-name'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (loadFailed)
                        LoadError(
                          title: strings.docLoad,
                          hint: label(
                            context,
                            'Check your connection, then try again. Your files are safe.',
                            '인터넷 연결을 확인한 뒤 다시 시도해 주세요. 파일은 안전하게 보관되어 있습니다.',
                          ),
                          retryLabel: strings.retry,
                          onRetry: reload,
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
                        !browsing
                            ? strings.docNoMatch
                            : show != DocShow.all
                            ? label(
                                context,
                                'Nothing matches this filter.',
                                '이 필터에 맞는 파일이 없습니다.',
                              )
                            : folderId != null
                            ? label(
                                context,
                                'This folder is empty. Upload files here or move files into it.',
                                '빈 폴더입니다. 파일을 업로드하거나 다른 폴더에서 옮겨 주세요.',
                              )
                            : strings.docEmpty,
                      ),
                    ),
                  ),
                ...switch (view) {
                  DocView.list => [
                    SliverList.builder(
                      itemCount: files.length,
                      itemBuilder: (_, i) => fileRow(files[i]),
                    ),
                  ],
                  DocView.feed => [
                    SliverList.builder(
                      itemCount: files.length,
                      itemBuilder: (_, i) => feedPost(files[i]),
                    ),
                  ],
                  DocView.boxes => [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 130,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: .8,
                            ),
                        itemCount: files.length,
                        itemBuilder: (_, i) => box(files[i]),
                      ),
                    ),
                  ],
                  DocView.timeline => [
                    if (events == null && files.isNotEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: LinearProgressIndicator(),
                        ),
                      )
                    else
                      for (final group in groupByDay(
                        context,
                        files,
                        events ?? const [],
                      )) ...[
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
                            child: Text(
                              group.heading,
                              style: eyebrowStyle(context),
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: group.files.length,
                          itemBuilder: (_, i) => fileRow(group.files[i]),
                        ),
                      ],
                  ],
                },
                if (browsing && folderId == null)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: SliverToBoxAdapter(
                      child: ArchivedFolders(
                        folders: archived,
                        onRestore: restoreFolder,
                        onDelete: deleteFolder,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
