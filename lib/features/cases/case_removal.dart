import 'package:flutter/material.dart';
import '../../design_system/brand_sheet.dart';

import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'case_pages.dart' show caseDate;
import 'case_repository.dart';
import 'client_shell.dart';

// Archiving, restoring and deleting a case, as on the client web app (use-case-actions.tsx,
// remove-case-modal.tsx, pending-cases.tsx). KR archives before it deletes (#1087): Delete is
// only offered on an archived case, it is permanent at once, and a case with an open lawyer
// request can't be archived. The API refuses the same; the app only says it sooner.

/// KR: a case is archived before it can be deleted, and is then deleted for good at once.
bool archiveFirst(String tenant) => tenant == 'KR';

/// Whether a case's menu offers Delete: on KR only once it's archived.
bool offersDelete(String tenant, {required bool archived}) =>
    !archiveFirst(tenant) || archived;

/// PH has no lawyer requests yet, so its texts don't mention them.
bool _hasLawyerRequests(String tenant) => tenant != 'PH';

/// Why a case can't be archived.
enum ArchiveBlock { requestOpen, lawyerAccepted }

ArchiveBlock? archiveBlockFor(String? requestStatus) {
  if (requestStatus == null || closedRequestStatuses.contains(requestStatus)) {
    return null;
  }
  return const {'CONFIRMED', 'ENGAGED'}.contains(requestStatus)
      ? ArchiveBlock.lawyerAccepted
      : ArchiveBlock.requestOpen;
}

/// The same, from a refused archive or delete (the request was made after the screen loaded).
ArchiveBlock? archiveBlockFromCode(String? code) => switch (code) {
  'CASE_HAS_OPEN_REQUEST' => ArchiveBlock.requestOpen,
  'CASE_HAS_ACTIVE_ENGAGEMENT' => ArchiveBlock.lawyerAccepted,
  _ => null,
};

String archiveBlockText(
  BuildContext context,
  ArchiveBlock block,
) => switch (block) {
  ArchiveBlock.requestOpen => label(
    context,
    'This case has a lawyer request that is still waiting for a lawyer, so it can’t be archived. Withdraw the request in the Lawyer tab first.',
    '이 사건에는 아직 변호사의 답변을 기다리는 요청이 있어 보관할 수 없습니다. 먼저 변호사 탭에서 요청을 취소하세요.',
  ),
  ArchiveBlock.lawyerAccepted => label(
    context,
    'A lawyer has accepted this case, so it can’t be archived. End the engagement in the Lawyer tab first.',
    '변호사가 이 사건을 수락하여 보관할 수 없습니다. 먼저 변호사 탭에서 의뢰를 종료하세요.',
  ),
};

String _failed(BuildContext context) =>
    label(context, 'That didn’t work. Try again.', '처리되지 않았습니다. 다시 시도하세요.');

/// The client-facing text for a refused archive, restore or delete.
String removalFailure(BuildContext context, Object error) {
  if (error is! ApiException) return _failed(context);
  final block = archiveBlockFromCode(error.code);
  if (block != null) return archiveBlockText(context, block);
  return switch (error.code) {
    'CASE_ERASURE_UNAVAILABLE' => label(
      context,
      'We couldn’t delete this case right now. Nothing was deleted. Try again later.',
      '지금은 사건을 삭제하지 못했습니다. 아무것도 삭제되지 않았습니다. 나중에 다시 시도하세요.',
    ),
    'CASE_NOT_ARCHIVED' => label(
      context,
      'Archive this case first, then delete it from Archived.',
      '사건을 먼저 보관한 뒤 보관함에서 삭제할 수 있습니다.',
    ),
    _ =>
      error.statusCode == 404
          ? label(
              context,
              'This case is no longer available. Refresh your cases.',
              '이 사건을 더 이상 찾을 수 없습니다. 사건 목록을 새로고침하세요.',
            )
          : _failed(context),
  };
}

void _tell(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// What came of a removal dialog.
enum RemovalOutcome { done, openLawyerTab, cancelled }

/// Asks, then archives the case. Says so first when it can't be archived.
Future<RemovalOutcome> archiveCase(
  BuildContext context, {
  required CaseRepository repo,
  required String tenant,
  required String caseId,
  required String title,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = label(
    context,
    'Case archived. You can restore it from your cases list.',
    '사건을 보관했습니다. 사건 목록에서 복원할 수 있습니다.',
  );
  final outcome = await showDialog<RemovalOutcome>(
    context: context,
    builder: (_) => _ArchiveDialog(
      repo: repo,
      tenant: tenant,
      caseId: caseId,
      title: title,
    ),
  );
  if (outcome == RemovalOutcome.done) _tell(messenger, done);
  return outcome ?? RemovalOutcome.cancelled;
}

/// Asks, then deletes the case: after the restore period, or at once (always at once on KR).
Future<RemovalOutcome> deleteCase(
  BuildContext context, {
  required CaseRepository repo,
  required String tenant,
  required String caseId,
  required String title,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final result = await showDialog<(RemovalOutcome, String)>(
    context: context,
    builder: (_) =>
        _DeleteDialog(repo: repo, tenant: tenant, caseId: caseId, title: title),
  );
  if (result == null) return RemovalOutcome.cancelled;
  if (result.$1 == RemovalOutcome.done) _tell(messenger, result.$2);
  return result.$1;
}

/// Brings an archived case back to the Active list.
Future<bool> unarchiveCase(
  BuildContext context, {
  required CaseRepository repo,
  required String caseId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = label(context, 'Case restored.', '사건을 복원했습니다.');
  try {
    await repo.unarchive(caseId);
    _tell(messenger, done);
    return true;
  } catch (e) {
    if (context.mounted) _tell(messenger, removalFailure(context, e));
    return false;
  }
}

class _ArchiveDialog extends StatefulWidget {
  const _ArchiveDialog({
    required this.repo,
    required this.tenant,
    required this.caseId,
    required this.title,
  });
  final CaseRepository repo;
  final String tenant, caseId, title;
  @override
  State<_ArchiveDialog> createState() => _ArchiveDialogState();
}

class _ArchiveDialogState extends State<_ArchiveDialog> {
  // KR checks the case's lawyer request before offering the button.
  late bool checking = archiveFirst(widget.tenant);
  bool busy = false;
  ArchiveBlock? block;
  String? error;

  @override
  void initState() {
    super.initState();
    if (checking) {
      widget.repo
          .openRequestStatus(widget.caseId)
          .then<String?>((s) => s, onError: (_) => null)
          .then((status) {
            if (mounted) {
              setState(() {
                checking = false;
                block = archiveBlockFor(status);
              });
            }
          });
    }
  }

  Future<void> confirm() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repo.archive(widget.caseId);
      if (mounted) Navigator.pop(context, RemovalOutcome.done);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        block = e is ApiException ? archiveBlockFromCode(e.code) : null;
        if (block == null) error = removalFailure(context, e);
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final blocked = block;
    final text = blocked != null
        ? archiveBlockText(context, blocked)
        : archiveFirst(widget.tenant)
        ? label(
            context,
            'The case moves out of your list and stays safe, with its chat and documents. You can restore it any time, or delete it permanently from Archived.',
            '사건이 목록에서 빠지고 채팅과 서류는 안전하게 보관됩니다. 언제든 복구하거나, 보관함에서 영구 삭제할 수 있습니다.',
          )
        : _hasLawyerRequests(widget.tenant)
        ? label(
            context,
            'The case moves out of your list and stays safe, with its chat and documents. An open lawyer request is withdrawn. You can restore it any time.',
            '사건이 목록에서 빠지고 채팅과 서류는 안전하게 보관됩니다. 진행 중인 변호사 요청은 철회됩니다. 언제든 복원할 수 있습니다.',
          )
        : label(
            context,
            'The case moves out of your list. Its documents are kept, and you can restore it any time.',
            '사건이 목록에서 빠지고 서류는 보관됩니다. 언제든 복원할 수 있습니다.',
          );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          blocked != null
              ? label(
                  context,
                  'This case can’t be archived',
                  '이 사건은 보관할 수 없습니다',
                )
              : label(context, 'Archive this case?', '이 사건을 보관할까요?'),
        ),
        content: checking
            ? const SizedBox(
                height: 64,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Text(text, style: const TextStyle(height: 1.45)),
                  if (error != null)
                    Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(error!, style: TextStyle(color: b.danger)),
                      ),
                    ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () => Navigator.pop(context, RemovalOutcome.cancelled),
            child: Text(
              blocked != null
                  ? label(context, 'Close', '닫기')
                  : label(context, 'Cancel', '취소'),
            ),
          ),
          if (blocked != null)
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, RemovalOutcome.openLawyerTab),
              child: Text(label(context, 'Open the Lawyer tab', '변호사 탭 열기')),
            )
          else
            FilledButton(
              onPressed: busy || checking ? null : confirm,
              child: Text(
                busy
                    ? label(context, 'Working…', '처리 중…')
                    : label(context, 'Archive case', '사건 보관'),
              ),
            ),
        ],
      ),
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({
    required this.repo,
    required this.tenant,
    required this.caseId,
    required this.title,
  });
  final CaseRepository repo;
  final String tenant, caseId, title;
  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  bool busy = false, immediate = false, blockedByLawyer = false;
  String? error;
  bool get permanent => archiveFirst(widget.tenant);

  Future<void> confirm() async {
    final now = permanent || immediate;
    final done = now
        ? label(context, 'Case deleted.', '사건을 삭제했습니다.')
        : label(
            context,
            'Your case is pending deletion. You can restore it from Your cases.',
            '사건이 삭제 대기 중입니다. 내 사건에서 복원할 수 있습니다.',
          );
    setState(() {
      busy = true;
      error = null;
      blockedByLawyer = false;
    });
    try {
      await widget.repo.delete(widget.caseId, now: now);
      if (mounted) Navigator.pop(context, (RemovalOutcome.done, done));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        blockedByLawyer =
            e is ApiException && e.code == 'CASE_HAS_ACTIVE_ENGAGEMENT';
        error = removalFailure(context, e);
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final lawyers = _hasLawyerRequests(widget.tenant);
    Widget bullet(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  '),
          Expanded(child: Text(text, style: const TextStyle(height: 1.45))),
        ],
      ),
    );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(
          permanent
              ? label(
                  context,
                  'Are you sure you want to delete this case?',
                  '이 사건을 삭제하시겠습니까?',
                )
              : label(context, 'Delete this case?', '이 사건을 삭제할까요?'),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              if (permanent)
                Text(
                  label(
                    context,
                    'This archived case, its chat and its documents will be permanently deleted. This can’t be undone.',
                    '보관된 이 사건과 채팅, 서류가 영구적으로 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.',
                  ),
                  style: const TextStyle(height: 1.45),
                )
              else ...[
                bullet(
                  label(
                    context,
                    'Your case and its documents will be hidden. You have 30 days to restore them under Pending deletion in Your cases.',
                    '사건과 서류가 숨겨집니다. 30일 안에 내 사건의 삭제 대기에서 복원할 수 있습니다.',
                  ),
                ),
                if (lawyers)
                  bullet(
                    label(
                      context,
                      'Any open lawyer request on this case is withdrawn.',
                      '이 사건의 진행 중인 변호사 요청은 철회됩니다.',
                    ),
                  ),
                if (widget.tenant == 'UK')
                  bullet('A solicitor you hired may keep their own copy.'),
                CheckboxListTile(
                  key: const ValueKey('delete-now'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: immediate,
                  onChanged: busy
                      ? null
                      : (v) => setState(() => immediate = v ?? false),
                  title: Text(
                    label(
                      context,
                      'Delete now and give up my 30-day restore period.',
                      '지금 삭제하고 30일 복원 기간을 포기합니다.',
                    ),
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!, style: TextStyle(color: b.danger)),
                  ),
                ),
              if (blockedByLawyer && lawyers)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    label(
                      context,
                      'Open the Lawyer tab to end the engagement, then come back.',
                      '변호사 탭에서 의뢰를 종료한 뒤 다시 시도하세요.',
                    ),
                    style: TextStyle(fontSize: 13, color: b.muted),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(
              permanent
                  ? label(context, 'No', '아니요')
                  : label(context, 'Cancel', '취소'),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: b.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: busy ? null : confirm,
            child: Text(
              busy
                  ? (permanent
                        ? label(context, 'Deleting…', '삭제 중…')
                        : label(context, 'Working…', '처리 중…'))
                  : permanent
                  ? label(context, 'Yes, delete', '네, 삭제합니다')
                  : immediate
                  ? label(context, 'Delete now', '지금 삭제')
                  : label(context, 'Delete case', '사건 삭제'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Deleted cases still inside their restore period, with Restore and Delete now. KR deletes a
/// case for good at once, so it has none. Draws nothing while there are none.
class PendingDeletion extends StatefulWidget {
  const PendingDeletion({
    super.key,
    required this.repo,
    required this.tenant,
    this.now = DateTime.now,
  });
  final CaseRepository repo;
  final String tenant;
  final DateTime Function() now;
  @override
  State<PendingDeletion> createState() => _PendingDeletionState();
}

class _PendingDeletionState extends State<PendingDeletion> {
  Future<List<PendingCase>>? items;
  String? busy;

  @override
  void initState() {
    super.initState();
    if (!archiveFirst(widget.tenant)) items = widget.repo.pendingDeletion();
  }

  Future<void> run(String id, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = id);
    try {
      await action();
    } catch (e) {
      if (mounted) _tell(messenger, removalFailure(context, e));
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> deleteNow(PendingCase item) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label(context, 'Delete now?', '지금 삭제할까요?')),
        content: Text(
          '${item.name}\n\n${label(context, 'Delete now and give up my 30-day restore period.', '지금 삭제하고 30일 복원 기간을 포기합니다.')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(label(context, 'Cancel', '취소')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Brand.of(context).danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(label(context, 'Confirm deletion', '삭제 확인')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final done = label(context, 'Case deleted.', '사건을 삭제했습니다.');
    final messenger = ScaffoldMessenger.of(context);
    await run(item.id, () async {
      await widget.repo.delete(item.id, now: true);
      _tell(messenger, done);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pending = items;
    if (pending == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    return FutureBuilder<List<PendingCase>>(
      future: pending,
      builder: (context, snapshot) {
        final list = snapshot.data ?? const <PendingCase>[];
        if (list.isEmpty) return const SizedBox.shrink();
        final now = widget.now();
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  label(context, 'Pending deletion', '삭제 대기'),
                  style: display(20).copyWith(color: b.text),
                ),
              ),
              const SizedBox(height: 8),
              for (final item in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: BrandPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          item.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: b.text,
                          ),
                        ),
                        if (item.purgeAt != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              label(
                                context,
                                'Restore until ${caseDate(context, item.purgeAt!)}',
                                '${caseDate(context, item.purgeAt!)}까지 복원 가능',
                              ),
                              style: TextStyle(fontSize: 13, color: b.muted),
                            ),
                          ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            if (item.restorable(now))
                              OutlinedButton(
                                onPressed: busy != null
                                    ? null
                                    : () => run(
                                        item.id,
                                        () => widget.repo.restoreDeletion(
                                          item.id,
                                        ),
                                      ),
                                child: Text(label(context, 'Restore', '복원')),
                              ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: b.danger,
                              ),
                              onPressed: busy != null || item.purgeStarted
                                  ? null
                                  : () => deleteNow(item),
                              child: Text(
                                label(context, 'Delete now', '지금 삭제'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The ⋯ menu on a case: Archive and Delete on an active case; Restore and Delete on an
/// archived one (Delete on KR only once archived).
class CaseActionsMenu extends StatelessWidget {
  const CaseActionsMenu({
    super.key,
    required this.repo,
    required this.tenant,
    required this.caseId,
    required this.title,
    required this.archived,
    this.onRemoved,
    this.onOpenLawyerTab,
    this.onEdit,
    this.color,
  });
  final CaseRepository repo;
  final String tenant, caseId, title;
  final bool archived;

  /// After the case left the list it was shown in (archived, restored or deleted).
  final VoidCallback? onRemoved;

  /// When archiving was refused because of a lawyer request and the client chose to see it.
  final VoidCallback? onOpenLawyerTab;

  /// Offers "Edit details" on an active case.
  final VoidCallback? onEdit;
  final Color? color;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: ValueKey('case-actions-$caseId'),
    tooltip: label(context, 'Case options', '사건 메뉴'),
    icon: Icon(Icons.more_horiz, color: color),
    color: Brand.of(context).panel,
    onSelected: (action) => action == 'edit'
        ? onEdit?.call()
        : runCaseAction(
            context,
            action,
            repo: repo,
            tenant: tenant,
            caseId: caseId,
            title: title,
            onRemoved: onRemoved,
            onOpenLawyerTab: onOpenLawyerTab,
          ),
    itemBuilder: (context) => caseActionItems(
      context,
      tenant: tenant,
      archived: archived,
      edit: onEdit != null,
    ),
  );
}

/// The menu entries for archiving, restoring and deleting a case.
List<PopupMenuEntry<String>> caseActionItems(
  BuildContext context, {
  required String tenant,
  required bool archived,
  bool edit = false,
}) => [
  if (edit && !archived)
    PopupMenuItem(
      value: 'edit',
      child: Text(label(context, 'Edit details', '정보 수정')),
    ),
  if (archived)
    PopupMenuItem(
      value: 'unarchive',
      child: Text(label(context, 'Restore case', '사건 복원')),
    )
  else
    PopupMenuItem(
      value: 'archive',
      child: Text(label(context, 'Archive case', '사건 보관')),
    ),
  if (offersDelete(tenant, archived: archived))
    PopupMenuItem(
      value: 'delete',
      child: Text(
        label(context, 'Delete case', '사건 삭제'),
        style: TextStyle(color: Brand.of(context).danger),
      ),
    ),
];

/// Runs a menu entry from [caseActionItems]. Returns whether the case left its list.
Future<bool> runCaseAction(
  BuildContext context,
  String action, {
  required CaseRepository repo,
  required String tenant,
  required String caseId,
  required String title,
  VoidCallback? onRemoved,
  VoidCallback? onOpenLawyerTab,
}) async {
  final RemovalOutcome outcome;
  switch (action) {
    case 'archive':
      outcome = await archiveCase(
        context,
        repo: repo,
        tenant: tenant,
        caseId: caseId,
        title: title,
      );
    case 'delete':
      outcome = await deleteCase(
        context,
        repo: repo,
        tenant: tenant,
        caseId: caseId,
        title: title,
      );
    case 'unarchive':
      outcome = await unarchiveCase(context, repo: repo, caseId: caseId)
          ? RemovalOutcome.done
          : RemovalOutcome.cancelled;
    default:
      return false;
  }
  if (outcome == RemovalOutcome.openLawyerTab) onOpenLawyerTab?.call();
  if (outcome == RemovalOutcome.done) onRemoved?.call();
  return outcome == RemovalOutcome.done;
}

/// The same choices as [CaseActionsMenu], as a sheet: what tapping an archived case opens,
/// because an archived case is restored before it can be opened again.
Future<void> showCaseActionsSheet(
  BuildContext context, {
  required CaseRepository repo,
  required String tenant,
  required String caseId,
  required String title,
  required bool archived,
}) async {
  final b = Brand.of(context);
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: b.panel,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
            child: Text(title, style: display(20).copyWith(color: b.text)),
          ),
          if (archived)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                label(
                  context,
                  'Restore this case to open it again.',
                  '사건을 다시 열려면 먼저 복원하세요.',
                ),
                style: TextStyle(fontSize: 13.5, color: b.muted),
              ),
            ),
          for (final item in caseActionItems(
            context,
            tenant: tenant,
            archived: archived,
          ).whereType<PopupMenuItem<String>>())
            ListTile(
              title: item.child,
              onTap: () => Navigator.pop(context, item.value),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  await runCaseAction(
    context,
    action,
    repo: repo,
    tenant: tenant,
    caseId: caseId,
    title: title,
  );
}

/// The case page's ⋯: a brand sheet of what the case can do: the graph, adding proof, the
/// lawyer request, the guide, then editing, archiving and (where offered) removing the case.
/// Gives the chosen action's name, as [caseActionItems] names them.
Future<String?> showCaseMenu(BuildContext context, {required String tenant}) {
  String t(String en, String ko) => label(context, en, ko);
  return showBrandSheet<String>(
    context,
    page: SheetPage(
      title: t('This case', '이 사건'),
      body: (sheet) {
        final b = Brand.of(sheet);
        Widget row(
          String key,
          IconData icon,
          String text,
          String action, {
          bool danger = false,
        }) => ListTile(
          key: ValueKey(key),
          leading: Icon(icon, color: danger ? b.danger : b.accent),
          title: Text(
            text,
            style: TextStyle(color: danger ? b.danger : b.text),
          ),
          onTap: () => Navigator.pop(sheet, action),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(
              'case-menu-graph',
              Icons.hub_outlined,
              t('Graph', '관계도'),
              'graph',
            ),
            row(
              'case-menu-evidence',
              Icons.add_photo_alternate_outlined,
              t('Add proof', '증거 추가'),
              'evidence',
            ),
            if (tenant != 'PH')
              row(
                'case-menu-lawyer',
                Icons.gavel_outlined,
                t('Consultation request', '상담 요청'),
                'lawyer',
              ),
            row('case-guide', Icons.help_outline, t('Guide', '안내'), 'guide'),
            const Divider(),
            row(
              'case-menu-edit',
              Icons.edit_outlined,
              t('Edit the case name and details', '사건 이름과 정보 수정'),
              'edit',
            ),
            row(
              'case-menu-archive',
              Icons.archive_outlined,
              t('Archive case', '사건 보관'),
              'archive',
            ),
            if (offersDelete(tenant, archived: false))
              row(
                'case-menu-delete',
                Icons.delete_outline,
                t('Remove case', '사건 삭제'),
                'delete',
                danger: true,
              ),
          ],
        );
      },
    ),
  );
}
