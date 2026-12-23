import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../design_system/brand_sheet.dart';
import '../../design_system/theme.dart';
import '../../design_system/toast.dart';
import '../cases/client_shell.dart';
import '../cases/voice_consent.dart';
import '../session/session_controller.dart';
import '../support/account_actions.dart';
import 'native_preferences.dart';

/// The Account tab: the client's profile, preferences, connected email, AI choices, help, and
/// privacy and legal, on one page. The old `/settings?section=…` pages stay as the targets
/// for Edit, Terms and Connect.
class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.tenant,
    required this.signOut,
    this.session,
    this.openClient,
  });
  final String tenant;
  final VoidCallback signOut;

  /// Loads the profile, email and consents; none (in a test), the page shows without them.
  final SessionController? session;
  final Future<bool> Function(Uri)? openClient;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Map? me;
  Map<String, Map> consents = const {};
  bool loadFailed = false;

  bool get kr => widget.tenant == 'KR';
  bool get ko => kr && Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String kr) => ko ? kr : en;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final session = widget.session;
    if (session == null) return;
    try {
      final results = await Future.wait([
        session.request('GET', '/users/me'),
        session.request('GET', '/consents').catchError((_) => const []),
      ]);
      if (!mounted) return;
      setState(() {
        loadFailed = false;
        me = results[0] is Map ? results[0] as Map : null;
        consents = {
          for (final row in (results[1] as List? ?? const []).whereType<Map>())
            if (row['purpose'] is String) row['purpose'] as String: row,
        };
      });
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  bool granted(String purpose) =>
      consents[purpose]?['status'] == 'granted' &&
      consents[purpose]?['outdated'] != true;

  String get region => switch (widget.tenant) {
    'KR' => t('South Korea', '대한민국'),
    'PH' => 'Philippines',
    _ => 'United Kingdom',
  };

  Future<void> disconnectGmail() async {
    final session = widget.session;
    if (session == null) return;
    final done = await showBrandSheet<bool>(
      context,
      page: SheetPage(
        title: 'Disconnect Gmail?',
        body: (_) => const Text(
          'Disconnecting withdraws your email-import consent. Documents already added stay in the case.',
        ),
        footer: (sheet) => _SheetAction(
          label: 'Disconnect',
          danger: true,
          run: () async {
            await session.request('DELETE', '/client/gmail');
            if (sheet.mounted) Navigator.of(sheet).pop(true);
          },
        ),
      ),
    );
    if (done == true && mounted) {
      showToast(context, 'Gmail disconnected');
      load();
    }
  }

  Future<void> complaint() async {
    final session = widget.session;
    if (session == null) return;
    final title = widget.tenant == 'PH'
        ? 'Complaint or privacy request'
        : 'Make a data protection complaint';
    await showBrandSheet<void>(
      context,
      page: SheetPage(
        title: title,
        body: (_) => _ComplaintForm(session: session),
      ),
    );
  }

  Future<void> exportData() async {
    final session = widget.session;
    if (session == null) return;
    final result = await showBrandSheet<String>(
      context,
      page: SheetPage(
        title: t('Export my data', '내 데이터 내려받기'),
        body: (sheet) => ExportDataPanel(
          session: session,
          ko: ko,
          onDone: (r) => Navigator.of(sheet).pop(r.ok ? r.text : null),
        ),
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      showToast(context, result);
    }
  }

  Future<void> deleteAccount() async {
    // UK: our team closes accounts.
    if (widget.tenant == 'UK') {
      context.push('/support?from=/settings');
      return;
    }
    final session = widget.session;
    if (session == null) return;
    await showBrandSheet<void>(
      context,
      page: SheetPage(
        title: t('Delete my account', '계정 삭제'),
        body: (sheet) => _UnderstandStep(
          ko: ko,
          onContinue: () => BrandSheet.of(sheet).push(
            SheetPage(
              title: t('Delete my account', '계정 삭제'),
              body: (inner) => CloseAccountPanel(
                session: session,
                ko: ko,
                onDone: (r) {
                  if (r.card == null) {
                    Navigator.of(inner).pop();
                    return;
                  }
                  BrandSheet.of(inner).push(
                    SheetPage(
                      title: t('Before you go', '해지 전에'),
                      body: (_) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (r.text case final text?)
                            Text(text, key: const ValueKey('close-result')),
                          const SizedBox(height: 12),
                          SupportCardView(card: r.card!, ko: ko),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> reviewConsents() async {
    final session = widget.session;
    if (session == null) return;
    await reviewVoiceConsent(context, session, source: 'settings');
    if (mounted) load();
  }

  void section(String name) => context.push('/settings?section=$name');

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final name = (me?['name'] ?? me?['username'] ?? '').toString().trim();
    final email = (me?['email'] ?? '').toString();
    final initials = name.isEmpty
        ? '·'
        : name
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .take(2)
              .map((w) => w.characters.first.toUpperCase())
              .join();
    final gmail = me?['gmailConnected'] == true;

    Widget group(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Eyebrow(title, padding: const EdgeInsets.fromLTRB(2, 22, 0, 10)),
        BrandPanel(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (final (i, row) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1, indent: 16),
                  row,
                ],
              ],
            ),
          ),
        ),
      ],
    );

    Widget row(
      String key,
      String title, {
      String? subtitle,
      Widget? trailing,
      VoidCallback? onTap,
      bool danger = false,
    }) => ListTile(
      key: ValueKey(key),
      minTileHeight: 56,
      title: Text(
        title,
        style: TextStyle(fontSize: 15, color: danger ? b.danger : b.text),
      ),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, style: TextStyle(fontSize: 13, color: b.muted)),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(Icons.chevron_right, size: 18, color: b.muted)),
      onTap: onTap,
    );

    Widget onOff(bool on) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          on ? t('On', '켜짐') : t('Off', '꺼짐'),
          style: TextStyle(fontSize: 13.5, color: on ? b.successInk : b.muted),
        ),
        const SizedBox(width: 4),
        Icon(Icons.chevron_right, size: 18, color: b.muted),
      ],
    );

    return ClientShell(
      tenant: widget.tenant,
      current: ClientTab.account,
      openClient: widget.openClient,
      appBar: const ClientHeader(),
      body: ListView(
        key: const Key('account-page'),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 36),
        children: [
          Semantics(
            header: true,
            child: Text(
              t('Account', '계정'),
              style: display(40).copyWith(color: b.text),
            ),
          ),
          Eyebrow(
            t('Profile', '프로필'),
            padding: const EdgeInsets.fromLTRB(2, 18, 0, 10),
          ),
          BrandPanel(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: b.accentSoft,
                  foregroundColor: b.accent,
                  child: Text(
                    initials,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? t('Your profile', '내 프로필') : name,
                        key: const Key('account-name'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: b.text,
                        ),
                      ),
                      if (email.isNotEmpty)
                        Text(
                          email,
                          key: const Key('account-email'),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: b.muted),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('account-edit'),
                  onPressed: () => section('profile'),
                  child: Text(t('Edit', '편집')),
                ),
              ],
            ),
          ),
          if (loadFailed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      t('Could not load your account.', '계정을 불러오지 못했습니다.'),
                      style: TextStyle(fontSize: 13, color: b.danger),
                    ),
                  ),
                  TextButton(onPressed: load, child: Text(t('Retry', '다시 시도'))),
                ],
              ),
            ),
          group(t('Preferences', '환경 설정'), [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('Theme', '화면 테마'),
                    style: TextStyle(fontSize: 15, color: b.text),
                  ),
                  const SizedBox(height: 8),
                  ListenableBuilder(
                    listenable: nativePreferences,
                    builder: (context, _) => SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        key: const Key('account-theme'),
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text(t('Light', '라이트')),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text(t('Dark', '다크')),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text(t('System', '시스템')),
                          ),
                        ],
                        selected: {nativePreferences.mode},
                        onSelectionChanged: (v) =>
                            nativePreferences.setMode(v.first),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (kr)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('Language', '언어'),
                      style: TextStyle(fontSize: 15, color: b.text),
                    ),
                    const SizedBox(height: 8),
                    ListenableBuilder(
                      listenable: nativePreferences,
                      builder: (context, _) => SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<String>(
                          key: const Key('account-language'),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'ko', label: Text('한국어')),
                            ButtonSegment(value: 'en', label: Text('English')),
                          ],
                          selected: {
                            nativePreferences.koreanLocale.languageCode,
                          },
                          onSelectionChanged: (v) =>
                              nativePreferences.setLanguage(v.first),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            row(
              'account-region',
              t('Country or region', '국가 또는 지역'),
              trailing: Text(
                region,
                style: TextStyle(fontSize: 14, color: b.muted),
              ),
            ),
          ]),
          if (!kr)
            group('Connected email', [
              row(
                'account-gmail',
                'Gmail',
                subtitle: gmail
                    ? 'Connected as ${me?['gmailEmail'] ?? 'your Gmail account'}'
                    : 'Find emails and attachments for your case.',
                trailing: gmail
                    ? TextButton(
                        key: const Key('account-gmail-disconnect'),
                        style: TextButton.styleFrom(foregroundColor: b.danger),
                        onPressed: disconnectGmail,
                        child: const Text('Disconnect'),
                      )
                    : TextButton(
                        key: const Key('account-gmail-connect'),
                        style: TextButton.styleFrom(foregroundColor: b.accent),
                        onPressed: () => section('connected-accounts'),
                        child: const Text('Connect'),
                      ),
              ),
            ]),
          group(t('AI use', 'AI 이용'), [
            row(
              'account-sensitive',
              t('Sensitive information', '민감정보 처리'),
              subtitle: t(
                'Lets the AI read your messages and documents.',
                'AI가 메시지와 문서를 읽을 수 있습니다.',
              ),
              trailing: onOff(granted('SENSITIVE_INFO')),
              onTap: reviewConsents,
            ),
            if (kr)
              row(
                'account-overseas',
                t('AI processing outside Korea', '국외 AI 처리'),
                trailing: onOff(granted('OVERSEAS_TRANSFER_AI')),
                onTap: reviewConsents,
              ),
          ]),
          group(t('Help', '도움말'), [
            row(
              'account-help',
              t('Help and support', '도움말 및 고객지원'),
              onTap: () => context.push('/support?from=/settings'),
            ),
          ]),
          group(t('Privacy and legal', '개인정보 및 약관'), [
            row(
              'account-terms',
              t('Terms & privacy', '약관 및 개인정보'),
              onTap: () => section(kr ? 'terms' : 'legal'),
            ),
            if (!kr)
              row(
                'account-complaint',
                widget.tenant == 'PH'
                    ? 'Complaint or privacy request'
                    : 'Make a data protection complaint',
                onTap: complaint,
              ),
            row(
              'account-export',
              t('Export my data', '내 데이터 내려받기'),
              onTap: exportData,
            ),
            row(
              'account-delete',
              t('Delete my account', '계정 삭제'),
              subtitle: widget.tenant == 'UK'
                  ? 'Our team closes accounts. Contact support to start.'
                  : null,
              danger: true,
              onTap: deleteAccount,
            ),
            row(
              'account-sign-out',
              t('Sign out', '로그아웃'),
              trailing: Icon(Icons.logout, size: 18, color: b.muted),
              onTap: widget.signOut,
            ),
          ]),
        ],
      ),
    );
  }
}

/// One primary action in a sheet's footer, busy while it runs, with its error under it.
class _SheetAction extends StatefulWidget {
  const _SheetAction({
    required this.label,
    required this.run,
    this.danger = false,
  });
  final String label;
  final Future<void> Function() run;
  final bool danger;
  @override
  State<_SheetAction> createState() => _SheetActionState();
}

class _SheetActionState extends State<_SheetAction> {
  bool busy = false;
  String? error;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: TextStyle(color: b.danger)),
          ),
        FilledButton(
          key: const Key('sheet-action'),
          style: widget.danger
              ? FilledButton.styleFrom(
                  backgroundColor: b.danger,
                  foregroundColor: Colors.white,
                )
              : null,
          onPressed: busy
              ? null
              : () async {
                  setState(() {
                    busy = true;
                    error = null;
                  });
                  try {
                    await widget.run();
                  } catch (e) {
                    if (mounted) {
                      error = e is ApiException
                          ? e.message
                          : 'Could not complete the request. Please try again.';
                    }
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: Text(widget.label),
        ),
      ],
    );
  }
}

/// The privacy complaint, written and sent from the sheet; the reference replaces the form.
class _ComplaintForm extends StatefulWidget {
  const _ComplaintForm({required this.session});
  final SessionController session;
  @override
  State<_ComplaintForm> createState() => _ComplaintFormState();
}

class _ComplaintFormState extends State<_ComplaintForm> {
  final message = TextEditingController();
  Map? receipt;
  String? previous, requestId;

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = message.text.trim();
    if (text.isEmpty) return;
    if (previous != text) {
      previous = text;
      requestId = const Uuid().v4();
    }
    final result = await widget.session.request(
      'POST',
      '/users/me/privacy-complaints',
      body: {'requestId': requestId, 'message': text},
    );
    if (mounted) setState(() => receipt = result as Map);
  }

  @override
  Widget build(BuildContext context) {
    if (receipt case final r?) {
      return SelectableText(
        'We received your request. Reference: ${r['id']}${r['dueAt'] == null ? '' : '\nAcknowledgment due: ${r['dueAt']}'}',
        key: const Key('complaint-receipt'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('complaint-message'),
          controller: message,
          maxLength: 4000,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Describe your privacy concern or request',
          ),
        ),
        const SizedBox(height: 8),
        _SheetAction(label: 'Send request', run: send),
      ],
    );
  }
}

/// KR and PH: what deleting means, and an “I understand” box before the steps.
class _UnderstandStep extends StatefulWidget {
  const _UnderstandStep({required this.ko, required this.onContinue});
  final bool ko;
  final VoidCallback onContinue;
  @override
  State<_UnderstandStep> createState() => _UnderstandStepState();
}

class _UnderstandStepState extends State<_UnderstandStep> {
  bool understood = false;
  String t(String en, String ko) => widget.ko ? ko : en;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t(
            'Your account, your cases and the files you uploaded are deleted 30 days after you confirm. You can download your data first.',
            '확인 후 30일이 지나면 계정, 사건, 올린 파일이 삭제됩니다. 먼저 데이터를 내려받을 수 있습니다.',
          ),
          style: TextStyle(color: b.text, height: 1.45),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          key: const Key('delete-understand'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: understood,
          onChanged: (v) => setState(() => understood = v ?? false),
          title: Text(t('I understand', '이해했습니다')),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('delete-continue'),
          onPressed: understood ? widget.onContinue : null,
          child: Text(t('Continue', '계속')),
        ),
      ],
    );
  }
}
