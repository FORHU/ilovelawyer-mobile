import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../design_system/theme.dart';
import '../session/session_controller.dart';
import 'support_engine.dart';

// The two account actions that need the client's say-so, as the client web app's export-flow.tsx
// and delete-account-flow.tsx: downloading everything the account holds, and scheduling the
// account's closure. Both are shown in the support chat when a topic asks for them, and from
// Settings > Account.

/// Saves a file the client chose to keep, through the system's own Save dialog. True when saved.
typedef SaveFile = Future<bool> Function(Uint8List bytes, String name);

const _exportChannel = MethodChannel('ilovelawyer/evidence_export');

/// The phone's Save dialog (Android's "Save to", iOS's Files), from a copy in the app's cache.
Future<bool> saveWithSystem(Uint8List bytes, String name) async {
  final root = await getTemporaryDirectory();
  final folder = await root.createTemp('shared-evidence-');
  final safe = name.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*/\\]'), '_');
  final file = File('${folder.path}/$safe');
  try {
    await file.writeAsBytes(bytes, flush: true);
    return await _exportChannel.invokeMethod<bool>('save', {
          'path': file.path,
          'name': safe,
          'id': const Uuid().v4(),
          'recheck': false,
        }) ==
        true;
  } finally {
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // The cache is cleared by the system in time.
    }
  }
}

/// What stands between the client and closing the account (GET deletion-check).
class DeletionCheck {
  DeletionCheck.fromJson(Map json)
    : hasPassword = json['hasPassword'] == true,
      blocking = [
        for (final r
            in (json['blocking'] as List? ?? const []).whereType<Map>())
          r.cast<String, dynamic>(),
      ];
  final bool hasPassword;
  final List<Map<String, dynamic>> blocking;
}

Future<DeletionCheck> deletionCheck(SessionController session) async =>
    DeletionCheck.fromJson(
      await session.request('GET', '/client/support/actions/deletion-check')
          as Map,
    );

/// A wrong password is told apart: the field can be tried again.
bool isWrongPassword(Object e) =>
    e is ApiException &&
    e.statusCode == 400 &&
    RegExp(
      'password',
      caseSensitive: false,
    ).hasMatch('${e.details?['message'] ?? ''} ${e.details?['error'] ?? ''}');

/// The open lawyer requests a refused closure carries (409 OPEN_LAWYER_REQUESTS), or null.
List<Map<String, dynamic>>? blockingFromError(Object e) {
  if (e is! ApiException ||
      e.statusCode != 409 ||
      e.code != 'OPEN_LAWYER_REQUESTS') {
    return null;
  }
  return [
    for (final r
        in (e.details?['requests'] as List? ?? const []).whereType<Map>())
      r.cast<String, dynamic>(),
  ];
}

String blockedText(bool ko) => ko
    ? '아직 계정을 삭제할 수 없습니다. 아래 변호사 요청이 아직 진행 중입니다. 요청을 취소하거나 의뢰를 종료한 뒤 다시 오시면 삭제를 도와드리겠습니다.'
    : "I can't delete your account yet. These lawyer requests are still open. Once they're withdrawn or ended, come back and I'll take you through it.";

String closureNotice(bool ko) => ko
    ? '30일 후 계정이 삭제될 예정이며, 그 전에 로그인하면 요청이 취소됩니다. 거래 기록은 별도로 보관될 수 있습니다.'
    : 'Your account is scheduled for deletion after 30 days. Signing in before then cancels the request. Financial records may be retained separately.';

/// Downloads the account's data and saves it: a password account confirms with its password.
Future<void> downloadMyData(
  SessionController session,
  SaveFile save, {
  String? password,
}) async {
  final file = await session.download(
    'POST',
    '/users/me/export',
    body: {'password': ?password},
  );
  final saved = await save(
    file.bytes,
    file.filename ?? 'ilovelawyer-my-data.zip',
  );
  if (!saved) throw const _SaveCanceled();
}

class _SaveCanceled implements Exception {
  const _SaveCanceled();
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children, this.danger = false});
  final List<Widget> children;
  final bool danger;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: danger ? b.danger.withValues(alpha: .5) : b.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: children,
      ),
    );
  }
}

Widget _error(BuildContext context, String text) => Text(
  text,
  key: const ValueKey('account-action-error'),
  style: TextStyle(color: Brand.of(context).danger),
);

Widget _password(
  TextEditingController controller,
  String label,
  String hint,
  VoidCallback changed,
) => TextField(
  key: const ValueKey('account-action-password'),
  controller: controller,
  obscureText: true,
  autofillHints: const [AutofillHints.password],
  onChanged: (_) => changed(),
  decoration: InputDecoration(
    labelText: label,
    helperText: hint,
    helperMaxLines: 3,
  ),
);

/// "Export my data": a ZIP of the account, its cases and the files uploaded.
class ExportDataPanel extends StatefulWidget {
  const ExportDataPanel({
    super.key,
    required this.session,
    required this.onDone,
    required this.ko,
    this.save = saveWithSystem,
  });
  final SessionController session;
  final ValueChanged<ActionResult> onDone;
  final bool ko;
  final SaveFile save;
  @override
  State<ExportDataPanel> createState() => _ExportState();
}

class _ExportState extends State<ExportDataPanel> {
  final password = TextEditingController();
  DeletionCheck? check;
  bool failed = false, busy = false;
  String? error;
  String t(String en, String ko) => widget.ko ? ko : en;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => failed = false);
    try {
      final c = await deletionCheck(widget.session);
      if (mounted) setState(() => check = c);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> submit() async {
    final c = check;
    if (busy || c == null || (c.hasPassword && password.text.isEmpty)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await downloadMyData(
        widget.session,
        widget.save,
        password: c.hasPassword ? password.text : null,
      );
      widget.onDone(
        ActionResult(true, text: t('Your data is saved.', '데이터를 저장했습니다.')),
      );
    } on _SaveCanceled {
      if (mounted) {
        setState(() {
          busy = false;
          error = t('Nothing was saved. Try again.', '저장하지 않았습니다. 다시 시도하세요.');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = isWrongPassword(e)
              ? t(
                  "That password isn't right. Try again.",
                  '비밀번호가 올바르지 않습니다. 다시 시도하세요.',
                )
              : t(
                  "Couldn't prepare your download. Try again.",
                  '다운로드를 준비하지 못했습니다. 다시 시도하세요.',
                );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = check;
    if (failed) {
      return _Panel(
        children: [
          _error(
            context,
            t("I couldn't check your account just now.", '지금은 계정을 확인하지 못했습니다.'),
          ),
          OutlinedButton(onPressed: load, child: Text(t('Try again', '다시 시도'))),
        ],
      );
    }
    return _Panel(
      children: [
        Text(
          t(
            'A ZIP file with your account, your cases and the files you uploaded. It can take a moment to prepare.',
            '계정, 사건, 올린 파일이 담긴 ZIP 파일입니다. 준비하는 데 잠시 걸릴 수 있습니다.',
          ),
        ),
        if (c?.hasPassword == true)
          _password(
            password,
            t('Password', '비밀번호'),
            t(
              'We ask for your password before we hand over your data.',
              '데이터를 내려받기 전에 비밀번호를 확인합니다.',
            ),
            () => setState(() {}),
          ),
        if (error != null) _error(context, error!),
        FilledButton(
          key: const ValueKey('export-download'),
          onPressed:
              busy || c == null || (c.hasPassword && password.text.isEmpty)
              ? null
              : submit,
          child: Text(
            busy
                ? t('Preparing your download…', '다운로드 준비 중…')
                : t('Download my data', '내 데이터 내려받기'),
          ),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => widget.onDone(
                  ActionResult(
                    false,
                    text: t(
                      'No problem. Nothing has been downloaded.',
                      '알겠습니다. 아무것도 내려받지 않았습니다.',
                    ),
                  ),
                ),
          child: Text(t('Never mind', '그만두기')),
        ),
      ],
    );
  }
}

enum _CloseStep { warn, export, password, confirm }

/// "Delete my account": the warning, a chance to download the data first, a check that no lawyer
/// request is still open, the password (a password account only), and one last red button.
class CloseAccountPanel extends StatefulWidget {
  const CloseAccountPanel({
    super.key,
    required this.session,
    required this.onDone,
    required this.ko,
    this.save = saveWithSystem,
  });
  final SessionController session;
  final ValueChanged<ActionResult> onDone;
  final bool ko;
  final SaveFile save;
  @override
  State<CloseAccountPanel> createState() => _CloseState();
}

class _CloseState extends State<CloseAccountPanel> {
  final password = TextEditingController();
  var step = _CloseStep.warn;
  DeletionCheck? check;
  bool failed = false, busy = false, downloaded = false;
  String? error;
  String t(String en, String ko) => widget.ko ? ko : en;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<DeletionCheck?> load() async {
    setState(() => failed = false);
    try {
      final c = await deletionCheck(widget.session);
      if (mounted) setState(() => check = c);
      return c;
    } catch (_) {
      if (mounted) setState(() => failed = true);
      return null;
    }
  }

  void unchanged() => widget.onDone(
    ActionResult(
      false,
      text: t(
        "No problem. Your account hasn't been changed.",
        '알겠습니다. 계정은 변경되지 않았습니다.',
      ),
    ),
  );

  void blocked(List<Map<String, dynamic>> rows) => widget.onDone(
    ActionResult(
      false,
      text: blockedText(widget.ko),
      card: SupportCard('BLOCKING', rows),
    ),
  );

  Future<void> next() async {
    setState(() {
      busy = true;
      error = null;
    });
    final fresh = await load();
    if (!mounted) return;
    setState(() => busy = false);
    if (fresh == null) {
      setState(
        () => error = t(
          "I couldn't check your account just now. Try again.",
          '지금은 계정을 확인하지 못했습니다. 다시 시도하세요.',
        ),
      );
      return;
    }
    if (fresh.blocking.isNotEmpty) return blocked(fresh.blocking);
    password.clear();
    setState(
      () => step = fresh.hasPassword ? _CloseStep.password : _CloseStep.confirm,
    );
  }

  Future<void> download() async {
    final needs = check?.hasPassword ?? false;
    if (busy || (needs && password.text.isEmpty)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await downloadMyData(
        widget.session,
        widget.save,
        password: needs ? password.text : null,
      );
      if (!mounted) return;
      password.clear();
      setState(() {
        downloaded = true;
        step = _CloseStep.warn;
      });
    } on _SaveCanceled {
      if (mounted) {
        setState(
          () => error = t(
            'Nothing was saved. Try again.',
            '저장하지 않았습니다. 다시 시도하세요.',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = isWrongPassword(e)
              ? t(
                  "That password isn't right. Try again.",
                  '비밀번호가 올바르지 않습니다. 다시 시도하세요.',
                )
              : t(
                  "Couldn't prepare your download. Try again.",
                  '다운로드를 준비하지 못했습니다. 다시 시도하세요.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> close() async {
    if (busy || (step == _CloseStep.password && password.text.isEmpty)) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.request(
        'DELETE',
        '/users/me',
        body: {if (step == _CloseStep.password) 'password': password.text},
      );
      await widget.session.signOut();
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      final requests = blockingFromError(e);
      if (requests != null) return blocked(requests);
      setState(
        () => error = isWrongPassword(e)
            ? t(
                "That password isn't right. Try again.",
                '비밀번호가 올바르지 않습니다. 다시 시도하세요.',
              )
            : t(
                "We couldn't confirm your account closure request. Try again in a moment.",
                '계정 삭제 요청을 확인하지 못했습니다. 잠시 후 다시 시도하세요.',
              ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (failed && check == null) {
      return _Panel(
        children: [
          _error(
            context,
            t("I couldn't check your account just now.", '지금은 계정을 확인하지 못했습니다.'),
          ),
          OutlinedButton(onPressed: load, child: Text(t('Try again', '다시 시도'))),
          TextButton(
            onPressed: unchanged,
            child: Text(t('Never mind', '그만두기')),
          ),
        ],
      );
    }
    final heading = switch (step) {
      _CloseStep.warn => t('Before you delete your account', '계정을 삭제하기 전에'),
      _CloseStep.export => t('Download your data first', '먼저 내 데이터를 내려받으세요'),
      _CloseStep.password => t('Confirm with your password', '비밀번호로 확인'),
      _CloseStep.confirm => t('Schedule account closure?', '계정 삭제를 예약할까요?'),
    };
    final hasPassword = check?.hasPassword ?? false;
    return _Panel(
      danger: true,
      children: [
        Text(
          heading,
          key: const ValueKey('close-heading'),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: b.text,
          ),
        ),
        if (step != _CloseStep.export) Text(closureNotice(widget.ko)),
        if (step == _CloseStep.warn) ...[
          if (downloaded)
            Text(
              t('Your data is saved.', '데이터를 저장했습니다.'),
              style: TextStyle(color: b.success),
            ),
          if (error != null) _error(context, error!),
          OutlinedButton.icon(
            key: const ValueKey('close-download-first'),
            onPressed: check == null || busy
                ? null
                : () => hasPassword
                      ? setState(() => step = _CloseStep.export)
                      : download(),
            icon: const Icon(Icons.download, size: 18),
            label: Text(t('Download my data first', '먼저 내 데이터 내려받기')),
          ),
          FilledButton(
            key: const ValueKey('close-continue'),
            onPressed: check == null || busy ? null : next,
            child: Text(busy ? t('Checking…', '확인 중…') : t('Continue', '계속')),
          ),
          TextButton(
            onPressed: busy ? null : unchanged,
            child: Text(t('Never mind', '그만두기')),
          ),
        ],
        if (step == _CloseStep.export) ...[
          _password(
            password,
            t('Password', '비밀번호'),
            t(
              'We ask for your password before we hand over your data.',
              '데이터를 내려받기 전에 비밀번호를 확인합니다.',
            ),
            () => setState(() {}),
          ),
          if (error != null) _error(context, error!),
          FilledButton(
            onPressed: busy || password.text.isEmpty ? null : download,
            child: Text(
              busy
                  ? t('Preparing your download…', '다운로드 준비 중…')
                  : t('Download my data', '내 데이터 내려받기'),
            ),
          ),
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    password.clear();
                    error = null;
                    step = _CloseStep.warn;
                  }),
            child: Text(t('Back', '뒤로')),
          ),
        ],
        if (step == _CloseStep.password || step == _CloseStep.confirm) ...[
          if (step == _CloseStep.password)
            _password(
              password,
              t('Password', '비밀번호'),
              t(
                'We ask for your password so nobody else can close your account.',
                '다른 사람이 계정을 삭제하지 못하도록 비밀번호를 확인합니다.',
              ),
              () => setState(() {}),
            ),
          if (error != null) _error(context, error!),
          FilledButton(
            key: const ValueKey('close-schedule'),
            style: FilledButton.styleFrom(
              backgroundColor: b.danger,
              foregroundColor: Colors.white,
            ),
            onPressed:
                busy || (step == _CloseStep.password && password.text.isEmpty)
                ? null
                : close,
            child: Text(
              busy
                  ? t('Scheduling…', '예약 중…')
                  : t('Schedule account closure', '계정 삭제 예약'),
            ),
          ),
          OutlinedButton(
            onPressed: busy ? null : unchanged,
            child: Text(t('Keep my account', '계정 유지')),
          ),
        ],
      ],
    );
  }
}

/// What an action found, under the assistant's message: payments, credits, lawyer requests, or
/// the open requests that stop the account being closed.
class SupportCardView extends StatelessWidget {
  const SupportCardView({
    super.key,
    required this.card,
    required this.ko,
    this.onOpen,
  });
  final SupportCard card;
  final bool ko;

  /// Opens a page in the app (a case, its Lawyer tab).
  final ValueChanged<String>? onOpen;

  String t(String en, String kr) => ko ? kr : en;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    void go(String path) => onOpen != null ? onOpen!(path) : context.push(path);
    Widget row(List<Widget> children, {bool danger = false}) => Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: danger ? b.danger.withValues(alpha: .5) : b.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: children,
      ),
    );
    Widget link(String text, String path) => InkWell(
      onTap: () => go(path),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: b.text,
          decoration: TextDecoration.underline,
        ),
      ),
    );
    String caseOf(Map r) => Uri.encodeComponent('${r['caseId'] ?? ''}');
    final muted = TextStyle(fontSize: 13, color: b.muted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final r in card.rows)
          switch (card.kind) {
            'PAYMENTS' => row([
              Text(
                r['kind'] == 'CASE'
                    ? t('New case', '새 사건')
                    : t('Chat Credits top-up', '채팅 크레딧 충전'),
                style: muted,
              ),
              Text(
                _money(r['amount']),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: b.text,
                ),
              ),
              Text(
                switch (r['status']) {
                  'SUCCEEDED' => t('Paid', '결제 완료'),
                  'PENDING' => t('Waiting for payment', '결제 대기 중'),
                  _ => t("Didn't go through", '결제 실패'),
                },
                style: TextStyle(
                  color: r['status'] == 'SUCCEEDED'
                      ? b.success
                      : r['status'] == 'FAILED'
                      ? b.danger
                      : b.notice,
                ),
              ),
              if (r['caseId'] != null)
                link(
                  '${r['caseTitle'] ?? t('Open the case', '사건 열기')}',
                  '/cases/${caseOf(r)}',
                ),
              if (r['status'] == 'FAILED' && r['failureReason'] != null)
                Text('${r['failureReason']}', style: muted),
            ]),
            'CREDITS' => row([
              link('${r['title'] ?? ''}', '/cases/${caseOf(r)}'),
              Text(
                t('${r['credits']} credits', '크레딧 ${r['credits']}개'),
                style: muted,
              ),
            ]),
            'REQUESTS' => row([
              link('${r['caseTitle'] ?? ''}', '/cases/${caseOf(r)}?tab=lawyer'),
              Text('${r['status'] ?? ''}', style: muted),
              if (r['lawyerName'] != null)
                Text(
                  t('With ${r['lawyerName']}', '${r['lawyerName']} 변호사'),
                  style: muted,
                ),
            ]),
            _ => row(danger: true, [
              Text(
                '${r['caseTitle'] ?? ''}',
                style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
              ),
              Text('${r['status'] ?? ''}', style: muted),
              OutlinedButton(
                onPressed: () => go('/cases/${caseOf(r)}?tab=lawyer'),
                child: Text(switch (r['action']) {
                  'WITHDRAW' => t('Withdraw', '취소'),
                  'END' => t('End', '의뢰 종료'),
                  _ => t('Review', '확인하기'),
                }),
              ),
            ]),
          },
      ],
    );
  }
}

String _money(Object? amount) {
  if (amount is! Map) return '';
  final minor = (amount['amountMinor'] as num?)?.toInt() ?? 0;
  final currency = '${amount['currency'] ?? ''}'.toUpperCase();
  final symbol = switch (currency) {
    'GBP' => '£',
    'PHP' => '₱',
    'KRW' => '₩',
    _ => '$currency ',
  };
  if (currency == 'KRW') return '$symbol$minor';
  return '$symbol${(minor / 100).toStringAsFixed(2)}';
}

/// Settings > Account > Close account…, on a page of its own. The outcome (unchanged, or the open
/// lawyer requests to deal with first) replaces the steps.
class CloseAccountPage extends StatefulWidget {
  const CloseAccountPage({
    super.key,
    required this.session,
    required this.ko,
    this.save = saveWithSystem,
  });
  final SessionController session;
  final bool ko;
  final SaveFile save;
  @override
  State<CloseAccountPage> createState() => _CloseAccountPageState();
}

class _CloseAccountPageState extends State<CloseAccountPage> {
  ActionResult? result;
  @override
  Widget build(BuildContext context) {
    final done = result;
    final ko = widget.ko;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '계정 해지' : 'Close your account')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (done == null)
            CloseAccountPanel(
              session: widget.session,
              ko: ko,
              save: widget.save,
              onDone: (r) => r.card == null
                  ? Navigator.of(context).maybePop()
                  : setState(() => result = r),
            )
          else ...[
            if (done.text case final text?)
              Text(text, key: const ValueKey('close-result')),
            if (done.card case final card?) SupportCardView(card: card, ko: ko),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(ko ? '뒤로' : 'Back'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Settings > Account > Download my data, on a page of its own.
class ExportDataPage extends StatefulWidget {
  const ExportDataPage({
    super.key,
    required this.session,
    required this.ko,
    this.save = saveWithSystem,
  });
  final SessionController session;
  final bool ko;
  final SaveFile save;
  @override
  State<ExportDataPage> createState() => _ExportDataPageState();
}

class _ExportDataPageState extends State<ExportDataPage> {
  ActionResult? result;
  @override
  Widget build(BuildContext context) {
    final ko = widget.ko;
    return Scaffold(
      appBar: AppBar(title: Text(ko ? '내 데이터 내려받기' : 'Download my data')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (result == null)
            ExportDataPanel(
              session: widget.session,
              ko: ko,
              save: widget.save,
              onDone: (r) => r.ok
                  ? setState(() => result = r)
                  : Navigator.of(context).maybePop(),
            )
          else ...[
            Text(result!.text ?? '', key: const ValueKey('export-result')),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(ko ? '뒤로' : 'Back'),
            ),
          ],
        ],
      ),
    );
  }
}
