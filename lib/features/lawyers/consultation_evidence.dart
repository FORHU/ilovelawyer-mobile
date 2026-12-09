import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../cases/client_shell.dart';
import '../cases/case_repository.dart';
import 'evidence.dart';
import 'evidence_file_card.dart';

class EvidenceFeed<T> extends StatefulWidget {
  const EvidenceFeed({
    super.key,
    required this.request,
    required this.path,
    required this.parse,
    required this.row,
    required this.empty,
    this.revision = 0,
  });
  final CaseRequest request;
  final String path, empty;
  final int revision;
  final T Function(dynamic) parse;
  final Widget Function(T, bool) row;
  @override
  State<EvidenceFeed<T>> createState() => _EvidenceFeedState<T>();
}

class _EvidenceFeedState<T> extends State<EvidenceFeed<T>> {
  final items = <T>[];
  final cursors = <String>{};
  String? cursor, error;
  bool busy = false, revalidating = false;
  int request = 0, pages = 0;

  @override
  void initState() {
    super.initState();
    load(reset: true);
  }

  @override
  void didUpdateWidget(EvidenceFeed<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        (oldWidget.revision != widget.revision && !revalidating)) {
      load(reset: true, refresh: true);
    }
  }

  Future<void> load({bool reset = false, bool refresh = false}) async {
    if (busy && !refresh) return;
    final target = ++request;
    final nextItems = reset ? <T>[] : [...items];
    final nextCursors = reset ? <String>{} : {...cursors};
    final pageCount = refresh && pages > 0 ? pages : 1;
    var nextCursor = reset ? null : cursor;
    var loaded = reset ? 0 : pages;
    final clock = Stopwatch()..start();
    bool current() => mounted && target == request;
    setState(() {
      busy = true;
      revalidating = reset;
      error = null;
    });
    try {
      for (var i = 0; i < pageCount; i++) {
        final data = await widget
            .request('GET', EvidencePage.path(widget.path, nextCursor))
            .timeout(const Duration(seconds: 8) - clock.elapsed);
        if (!current()) return;
        final page = EvidencePage<T>(data, widget.parse);
        nextItems.addAll(page.items);
        if (page.next != null && !nextCursors.add(page.next!)) {
          throw const FormatException();
        }
        nextCursor = page.next;
        loaded++;
        if (nextCursor == null) break;
      }
      items
        ..clear()
        ..addAll(nextItems);
      cursors
        ..clear()
        ..addAll(nextCursors);
      cursor = nextCursor;
      pages = loaded;
    } catch (e) {
      if (mounted && target == request) {
        if (reset ||
            e is ApiException && [401, 403, 404].contains(e.statusCode)) {
          items.clear();
          cursors.clear();
          cursor = null;
          pages = 0;
        }
        error = e is ApiException
            ? e.message
            : label(context, 'Could not load files.', '파일을 불러올 수 없습니다.');
      }
    } finally {
      if (current()) {
        setState(() {
          busy = false;
          revalidating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final item in items) widget.row(item, !revalidating),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Text(error!),
      if (!busy && items.isEmpty && error == null) Text(widget.empty),
      if (!busy && (cursor != null || error != null))
        TextButton(
          onPressed: load,
          child: Text(
            error != null
                ? label(context, 'Retry', '다시 시도')
                : label(context, 'Load more', '더 보기'),
          ),
        ),
      if (!busy && error == null)
        TextButton(
          onPressed: () => load(reset: true),
          child: Text(label(context, 'Reload files', '파일 새로고침')),
        ),
    ],
  );
}

class ConsultationEvidence extends StatefulWidget {
  const ConsultationEvidence({
    super.key,
    required this.path,
    required this.request,
    required this.access,
    required this.refresh,
    required this.refreshEvidence,
    required this.revision,
    required this.fresh,
    required this.actionsReady,
    required this.repo,
  });
  final String path;
  final CaseRequest request;
  final EvidenceAccess access;
  final EvidenceRepository repo;
  final Future<void> Function() refresh, refreshEvidence;
  final int revision;
  final bool fresh, actionsReady;
  @override
  State<ConsultationEvidence> createState() => _ConsultationEvidenceState();
}

class _ConsultationEvidenceState extends State<ConsultationEvidence> {
  bool busy = false, expanded = false, withdrawing = false;
  String? error, withdrawalError;

  Future<void> confirmWithdrawal(SharedFile file) async {
    final recipient = widget.access.recipientId!;
    final generation = widget.repo.session.generation;
    final revision = widget.revision;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Withdraw sharing?', '공유를 철회할까요?')),
        content: Text(
          '${file.filename}\n${t('Version', '버전')} ${file.revisionId}\n${widget.access.recipientName}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Withdraw', '철회')),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !widget.access.send ||
        !widget.fresh ||
        !widget.actionsReady ||
        generation != widget.repo.session.generation ||
        recipient != widget.access.recipientId ||
        revision != widget.revision ||
        widget.repo.withdrawn(widget.path, file)) {
      return;
    }
    final pending = (file, recipient);
    widget.repo.pendingWithdrawals[widget.path] = pending;
    await withdraw(pending);
  }

  Future<void> withdraw((SharedFile, String) pending) async {
    if (withdrawing ||
        !widget.access.send ||
        pending.$2 != widget.access.recipientId) {
      return;
    }
    final repo = widget.repo;
    final path = widget.path;
    final generation = repo.session.generation;
    setState(() {
      withdrawing = true;
      withdrawalError = null;
    });
    try {
      await repo.withdraw(path, pending.$1);
      if (generation == repo.session.generation) {
        repo.pendingWithdrawals.remove(path);
      }
    } on ApiException catch (e) {
      if (generation != repo.session.generation) return;
      if (e.statusCode >= 400 &&
          e.statusCode < 500 &&
          ![408, 429].contains(e.statusCode)) {
        repo.pendingWithdrawals.remove(path);
      }
      if (mounted) {
        setState(
          () => withdrawalError = switch (e.statusCode) {
            409 => t(
              'This share changed. Select it again.',
              '공유가 변경되었습니다. 다시 선택하세요.',
            ),
            401 ||
            403 ||
            404 => t('This share is unavailable.', '이 공유를 사용할 수 없습니다.'),
            _ => t(
              'Could not confirm withdrawal. Retry withdrawal.',
              '철회를 확인할 수 없습니다. 다시 시도하세요.',
            ),
          },
        );
      }
    } finally {
      if (mounted && generation == repo.session.generation) {
        await widget.refreshEvidence();
        if (mounted) setState(() => withdrawing = false);
      }
    }
  }

  String t(String en, String ko) => label(context, en, ko);
  Future<void> pick() async {
    final generation = widget.repo.session.generation;
    final file = await showDialog<EligibleFile>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Choose one file', '파일 한 개 선택')),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: EvidenceFeed<EligibleFile>(
              request: widget.request,
              path: '${widget.path}/evidence/eligible',
              parse: EligibleFile.fromJson,
              empty: t('No eligible files.', '공유할 수 있는 파일이 없습니다.'),
              row: (file, _) => ListTile(
                title: Text(file.filename),
                subtitle: Text(file.revisionId),
                onTap: () => Navigator.pop(ctx, file),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('Cancel', '취소')),
          ),
        ],
      ),
    );
    if (file == null ||
        !mounted ||
        !widget.access.send ||
        widget.repo.session.generation != generation) {
      return;
    }
    final recipient = widget.access.recipientId!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          t(
            'Send to ${widget.access.recipientName}?',
            '${widget.access.recipientName}님에게 보낼까요?',
          ),
        ),
        content: Text(
          '${file.filename}\n${t('Version', '버전')} ${file.revisionId}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Send file', '파일 보내기')),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !widget.access.send ||
        widget.repo.session.generation != generation ||
        widget.access.recipientId != recipient) {
      return;
    }
    final share = PendingShare(file, recipient);
    widget.repo.pending[widget.path] = share;
    await send(share);
  }

  Future<void> send(PendingShare share) async {
    if (busy ||
        !widget.fresh ||
        !widget.actionsReady ||
        !widget.access.send ||
        share.recipientId != widget.access.recipientId) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repo.send(widget.path, share);
      if (!mounted) return;
      widget.repo.pending.remove(widget.path);
      await widget.refresh();
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException &&
          [400, 401, 403, 404, 409, 422].contains(e.statusCode)) {
        widget.repo.pending.remove(widget.path);
      }
      error = switch (e) {
        ApiException(code: 'EVIDENCE_REVISION_STALE') => t(
          'This selection is no longer current. Choose a file again.',
          '현재 버전의 파일을 다시 선택하세요.',
        ),
        ApiException(code: 'EVIDENCE_KEY_CONFLICT') => t(
          'This send conflicts with an earlier send. Refresh the conversation before choosing again.',
          '이전 전송과 충돌합니다. 새로고침 후 다시 선택하세요.',
        ),
        ApiException(code: 'EVIDENCE_SHARE_INPUT') => t(
          'The selection could not be verified. Choose a file again.',
          '파일을 확인할 수 없습니다. 다시 선택하세요.',
        ),
        ApiException(statusCode: 404) => t(
          'This file or consultation is unavailable.',
          '이 파일 또는 상담을 이용할 수 없습니다.',
        ),
        ApiException(statusCode: 503) => t(
          'File storage is temporarily unavailable. Retry this send.',
          '파일 저장소를 일시적으로 이용할 수 없습니다. 다시 시도하세요.',
        ),
        _ => t('Could not confirm the send.', '전송을 확인할 수 없습니다.'),
      };
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.repo.pending[widget.path];
    final withdrawal = widget.repo.pendingWithdrawals[widget.path];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.access.send) ...[
          Text(
            t(
              'Choose one file from your private Documents to send to this lawyer.',
              '변호사에게 보낼 파일 한 개를 내 비공개 문서에서 선택하세요.',
            ),
          ),
          if (pending != null &&
              pending.recipientId == widget.access.recipientId) ...[
            Text(
              '${pending.file.filename} · ${pending.file.revisionId} → ${widget.access.recipientName}',
            ),
            OutlinedButton(
              onPressed: busy || !widget.fresh || !widget.actionsReady
                  ? null
                  : () => send(pending),
              child: Text(t('Retry send', '다시 보내기')),
            ),
          ] else
            OutlinedButton.icon(
              onPressed: busy || !widget.fresh || !widget.actionsReady
                  ? null
                  : pick,
              icon: const Icon(Icons.attach_file),
              label: Text(t('Share a case file', '사건 파일 공유')),
            ),
          if (error != null) Text(error!),
          if (busy) const LinearProgressIndicator(),
        ],
        if (widget.access.enabled) ...[
          TextButton(
            onPressed: () => setState(() => expanded = !expanded),
            child: Text(t('Shared evidence', '공유된 증거')),
          ),
          if (expanded && withdrawalError != null) Text(withdrawalError!),
          if (expanded &&
              withdrawal != null &&
              withdrawal.$2 == widget.access.recipientId)
            TextButton(
              onPressed: withdrawing || !widget.actionsReady
                  ? null
                  : () => withdraw(withdrawal),
              child: Text(t('Retry withdrawal', '철회 다시 시도')),
            ),
          if (expanded)
            EvidenceFeed<SharedFile>(
              request: widget.request,
              path: '${widget.path}/evidence',
              revision: widget.revision,
              parse: SharedFile.fromJson,
              empty: t('No shared files.', '공유된 파일이 없습니다.'),
              row: (file, rowFresh) => EvidenceFileCard(
                key: ValueKey(file.shareId),
                file: file,
                path: widget.path,
                read: widget.access.enabled && widget.fresh,
                actionsReady: widget.actionsReady && rowFresh,
                onAccessLost: widget.refreshEvidence,
                onWithdraw:
                    widget.access.send &&
                        widget.fresh &&
                        !withdrawing &&
                        withdrawal == null &&
                        file.withdrawable
                    ? () => confirmWithdrawal(file)
                    : null,
                repo: widget.repo,
              ),
            ),
        ],
      ],
    );
  }
}
