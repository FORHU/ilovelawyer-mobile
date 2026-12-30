import '../../design_system/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../cases/voice_consent.dart';
import '../session/google_auth.dart';
import '../session/session_controller.dart';
import '../support/account_actions.dart';
import 'native_policy.dart';
import 'native_preferences.dart';
export 'native_policy.dart';
export 'native_preferences.dart';

class NativeSettingsPage extends StatefulWidget {
  const NativeSettingsPage({
    super.key,
    required this.tenant,
    required this.section,
    required this.session,
  });
  final String tenant, section;
  final SessionController session;
  @override
  State<NativeSettingsPage> createState() => _SettingsState();
}

class _SettingsState extends State<NativeSettingsPage> {
  final message = TextEditingController();
  Map? user, receipt;
  bool busy = false, loading = false;
  String? error, previous, requestId;
  bool get ko =>
      widget.tenant == 'KR' &&
      Localizations.localeOf(context).languageCode == 'ko';
  String tr(String en, String kr) => ko ? kr : en;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(NativeSettingsPage old) {
    super.didUpdateWidget(old);
    if (old.section != widget.section || old.tenant != widget.tenant) {
      message.clear();
      receipt = null;
      error = null;
      user = null;
      load();
    }
  }

  Future<void> load() async {
    final section = widget.section;
    if (!['connected-accounts', 'profile'].contains(section)) return;
    setState(() => loading = true);
    try {
      final data = await widget.session.request('GET', '/users/me');
      if (mounted && widget.section == section) user = data as Map;
      if (mounted && widget.section == section) error = null;
    } catch (_) {
      if (mounted && widget.section == section) {
        error = tr('Could not load your account.', '계정을 불러오지 못했습니다.');
      }
    } finally {
      if (mounted && widget.section == section) setState(() => loading = false);
    }
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        error = e is ApiException
            ? e.message
            : tr(
                'Could not complete the request. Please try again.',
                '요청을 완료하지 못했습니다. 다시 시도해 주세요.',
              );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool> confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Confirm', '확인')),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> complaint() async {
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
    if (mounted) {
      receipt = result as Map;
      message.clear();
    }
  }

  Future<void> gmail() async {
    if (user?['gmailConnected'] == true) {
      if (!await confirm(
        'Disconnect Gmail?',
        'Disconnecting withdraws your email-import consent. Documents already added stay in the case.',
      )) {
        return;
      }
      final data = await widget.session.request('DELETE', '/client/gmail');
      if (mounted) user = data as Map;
      return;
    }
    if (NativeGoogle.serverClientId.isEmpty ||
        (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            NativeGoogle.iosClientId.isEmpty)) {
      error =
          'Google account linking requires a configured mobile OAuth client for this build.';
      return;
    }
    final consents = await widget.session.request('GET', '/consents');
    if (!mounted) return;
    if (!(consents as List).any(
      (c) =>
          c['purpose'] == 'EMAIL_IMPORT' &&
          c['status'] == 'granted' &&
          c['outdated'] != true,
    )) {
      if (!await confirm(
        'Allow read-only Gmail access?',
        'We can’t send, change or delete email. We read Gmail when you search, open a message or use Suggest by AI. Suggestions send the sender, recipients, subject, date and a short preview to AI. Only the emails you select are stored with your case and can be read by AI and your lawyer. You may disconnect at any time. Documents already added stay in your case.',
      )) {
        return;
      }
      await widget.session.request(
        'PUT',
        '/consents/EMAIL_IMPORT',
        body: {'granted': true, 'source': 'gmail'},
      );
    }
    final google = await NativeGoogle.ready();
    if (!google.supportsAuthenticate()) {
      error =
          'Google account selection is available in the Android and iOS app.';
      return;
    }
    const scopes = ['https://www.googleapis.com/auth/gmail.readonly'];
    final account = await google.authenticate(scopeHint: scopes);
    final grant = await account.authorizationClient.authorizeServer(scopes);
    if (grant == null) {
      error = 'Google did not grant mailbox access.';
      return;
    }
    final data = await widget.session.request(
      'POST',
      '/client/gmail/connect',
      body: {'code': grant.serverAuthCode, 'client': 'native'},
    );
    if (mounted) user = data as Map;
  }

  /// The longest name the API takes (its updateMeSchema), as on the web.
  static const nameMaxLength = 100;

  /// Settings > Profile: the client changes the name their account shows (PATCH /users/me).
  Future<void> editName() async {
    final current = (user?['name'] as String?)?.trim() ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(current: current, tr: tr),
    );
    if (name == null || name == current || !mounted) return;
    await action(() async {
      final saved = await widget.session.request(
        'PATCH',
        '/users/me',
        body: {'name': name},
      );
      if (!mounted) return;
      user = saved is Map ? saved : {...?user, 'name': name};
    });
  }

  Widget button(String text, Future<void> Function() fn) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: OutlinedButton(
      onPressed: busy ? null : () => action(fn),
      child: Text(text),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final names = {
      'profile': tr('Profile', '프로필'),
      'language': tr('Language', '언어'),
      'appearance': tr('Appearance', '화면 설정'),
      'account': tr('Account', '계정'),
      'connected-accounts': 'Connected accounts',
      'legal': tr('Terms & privacy', '약관 및 개인정보'),
      'terms': widget.tenant == 'KR'
          ? tr('Terms & privacy', '약관 및 개인정보')
          : 'Complaint or privacy request',
      'ai-use': tr('AI use', 'AI 이용'),
    };
    final widgets = <Widget>[];
    switch (widget.section) {
      case 'profile':
        if (user != null) {
          widgets.addAll([
            ListTile(
              title: Text(tr('Name', '이름')),
              subtitle: Text(
                (user!['name'] ?? user!['username'] ?? '').toString(),
              ),
              trailing: TextButton(
                key: const ValueKey('profile-edit-name'),
                onPressed: busy ? null : editName,
                child: Text(
                  tr('Edit', '수정'),
                  semanticsLabel: tr('Edit name', '이름 수정'),
                ),
              ),
            ),
            ListTile(
              title: Text(tr('Email address', '이메일 주소')),
              subtitle: SelectableText((user!['email'] ?? '').toString()),
            ),
          ]);
        }
      case 'appearance':
        for (final mode in ThemeMode.values) {
          widgets.add(
            ListTile(
              title: Text(
                mode == ThemeMode.light
                    ? tr('Light', '라이트')
                    : mode == ThemeMode.dark
                    ? tr('Dark', '다크')
                    : tr('System', '시스템'),
              ),
              trailing: nativePreferences.mode == mode
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => action(() => nativePreferences.setMode(mode)),
            ),
          );
        }
      case 'language':
        if (widget.tenant == 'KR') {
          for (final code in ['ko', 'en']) {
            widgets.add(
              ListTile(
                title: Text(code == 'ko' ? '한국어' : 'English'),
                trailing: nativePreferences.koreanLocale.languageCode == code
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => action(() => nativePreferences.setLanguage(code)),
              ),
            );
          }
        }
      case 'ai-use':
        widgets.add(
          button(
            tr('Review your AI choices', 'AI 이용 동의 관리'),
            () =>
                reviewVoiceConsent(context, widget.session, source: 'settings'),
          ),
        );
      case 'terms' when widget.tenant != 'KR':
        if (receipt == null) {
          widgets.addAll([
            TextField(
              controller: message,
              enabled: !busy,
              maxLength: 4000,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Describe your privacy concern or request',
              ),
            ),
            button('Send request', complaint),
          ]);
        } else {
          widgets.add(
            SelectableText(
              'We received your request. Reference: ${receipt!['id']}${receipt!['dueAt'] == null ? '' : '\nAcknowledgment due: ${receipt!['dueAt']}'}',
            ),
          );
        }
      case 'legal':
      case 'terms':
        for (final entry in {
          'terms': tr('Terms of Service', '이용약관'),
          'privacy': tr('Privacy Policy', '개인정보처리방침'),
          'refunds': tr('Refunds Policy', '환불 정책'),
        }.entries) {
          widgets.add(
            ListTile(
              title: Text(entry.value),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NativePolicyPage(
                    tenant: widget.tenant,
                    path: entry.key,
                    session: widget.session,
                  ),
                ),
              ),
            ),
          );
        }
      case 'connected-accounts':
        if (widget.tenant != 'KR' && user != null) {
          widgets.addAll([
            const Text('Gmail'),
            Text(
              user!['gmailConnected'] == true
                  ? 'Connected as ${user!['gmailEmail'] ?? 'your Gmail account'}'
                  : 'Find emails and attachments for your case.',
            ),
            button(
              user!['gmailConnected'] == true
                  ? 'Disconnect Gmail'
                  : 'Connect Gmail',
              gmail,
            ),
          ]);
        }
      case 'account':
        void page(Widget child) => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => child));
        Widget item(
          String key,
          IconData icon,
          String title,
          String subtitle,
          VoidCallback onTap, {
          bool danger = false,
        }) => ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: danger ? Brand.of(context).danger : null),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: busy ? null : onTap,
        );
        widgets.addAll([
          item(
            'settings-help',
            Icons.support_agent,
            tr('Help and support', '도움말 및 고객지원'),
            tr('Find answers, or talk to the team.', '답을 찾거나 담당 팀과 이야기하세요.'),
            () => context.push('/support?from=/settings'),
          ),
          item(
            'settings-export',
            Icons.download,
            tr('Download my data', '내 데이터 내려받기'),
            tr(
              'A ZIP file with your account, your cases and the files you uploaded.',
              '계정, 사건, 올린 파일이 담긴 ZIP 파일입니다.',
            ),
            () => page(ExportDataPage(session: widget.session, ko: ko)),
          ),
          if (widget.tenant == 'UK')
            item(
              'settings-close-account',
              Icons.person_off_outlined,
              tr('Close account', '계정 해지'),
              tr(
                'Self-service account closure is currently unavailable. Contact support for help with your account.',
                '현재 직접 계정을 해지할 수 없습니다. 계정 관련 도움은 고객지원에 문의해 주세요.',
              ),
              () => context.push('/support?from=/settings'),
            )
          else
            item(
              'settings-close-account',
              Icons.person_off_outlined,
              tr('Close account', '계정 해지'),
              tr(
                'Schedule your account for deletion after 30 days.',
                '30일 후 계정이 삭제되도록 예약합니다.',
              ),
              () => page(CloseAccountPage(session: widget.session, ko: ko)),
              danger: true,
            ),
          const SizedBox(height: 16),
          button(tr('Sign out', '로그아웃'), widget.session.signOut),
        ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Settings', '설정'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FolderCover(names[widget.section] ?? tr('Settings', '설정')),
          const SizedBox(height: 16),
          if (loading || busy) const LinearProgressIndicator(),
          if (error != null) ...[
            Text(error!),
            if (!busy)
              TextButton(onPressed: load, child: Text(tr('Reload', '새로고침'))),
          ],
          ...widgets,
        ],
      ),
    );
  }
}

/// The name field: owns its controller, so it lives until the dialog has closed.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.current, required this.tr});
  final String current;
  final String Function(String en, String ko) tr;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final field = TextEditingController(text: widget.current);

  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void save() {
    final name = field.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final empty = field.text.trim().isEmpty;
    return AlertDialog(
      title: Text(tr('Edit name', '이름 수정')),
      content: TextField(
        key: const ValueKey('profile-name'),
        controller: field,
        autofocus: true,
        maxLength: _SettingsState.nameMaxLength,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: tr('Name', '이름')),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel', '취소')),
        ),
        FilledButton(
          key: const ValueKey('profile-name-save'),
          onPressed: empty ? null : save,
          child: Text(tr('Save', '저장')),
        ),
      ],
    );
  }
}
