import '../../design_system/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:uuid/uuid.dart';
import '../cases/voice_consent.dart';
import '../session/session_controller.dart';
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
  Map? user, receipt, thread;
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
      thread = null;
      error = null;
      user = null;
      load();
    }
  }

  Future<void> load() async {
    final section = widget.section;
    if (!['connected-accounts', 'profile', 'account'].contains(section)) return;
    setState(() => loading = true);
    try {
      if (section == 'account') {
        final data = await widget.session.request(
          'GET',
          '/client/support/ticket',
        );
        if (mounted && widget.section == section) thread = data as Map?;
      } else {
        final data = await widget.session.request('GET', '/users/me');
        if (mounted && widget.section == section) user = data as Map;
      }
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

  Future<void> support() async {
    final text = message.text.trim();
    if (text.isEmpty) return;
    final reply = await widget.session.request(
      'POST',
      '/client/support/ticket/messages',
      body: {
        'body': text,
        'context': {'page': '/settings'},
      },
    );
    if (mounted) {
      thread = reply as Map;
      message.clear();
    }
  }

  Future<void> closure() async {
    final check = await widget.session.request(
      'GET',
      '/client/support/actions/deletion-check',
    );
    if (!mounted) return;
    final blocked = check['blocking'] as List;
    if (blocked.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Review open lawyer requests first'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in blocked)
                  ListTile(
                    title: Text(item['caseTitle']),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.push(
                        '/cases/${Uri.encodeComponent(item['caseId'])}?tab=lawyer',
                      );
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Back'),
            ),
          ],
        ),
      );
      return;
    }
    String password = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Your account is scheduled for deletion after 30 days. Signing in before then cancels the request. Financial records may be retained separately.',
            ),
            if (check['hasPassword'] == true)
              TextField(
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
                onChanged: (s) => password = s,
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep account'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Schedule deletion'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    if (check['hasPassword'] == true && password.isEmpty) {
      error = 'Your current password is required.';
      return;
    }
    await widget.session.request(
      'DELETE',
      '/users/me',
      body: {if (password.isNotEmpty) 'password': password},
    );
    await widget.session.signOut();
  }

  static Future<void>? googleReady;
  static const googleId = String.fromEnvironment(
    'MOBILE_GOOGLE_SERVER_CLIENT_ID',
  );
  static const iosId = String.fromEnvironment('MOBILE_GOOGLE_IOS_CLIENT_ID');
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
    if (googleId.isEmpty ||
        (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            iosId.isEmpty)) {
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
    final google = GoogleSignIn.instance;
    try {
      await (googleReady ??= google.initialize(
        serverClientId: googleId,
        clientId: iosId.isEmpty ? null : iosId,
      ));
    } catch (_) {
      googleReady = null;
      rethrow;
    }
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
        widgets.add(button(tr('Sign out', '로그아웃'), widget.session.signOut));
        if (widget.tenant == 'PH') {
          widgets.add(button('Close account…', closure));
        }
        widgets.addAll([
          const SizedBox(height: 16),
          Text(
            tr('Contact support', '고객 지원'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final m in thread?['messages'] ?? [])
            ListTile(title: Text(m['body']), subtitle: Text(m['author'])),
          TextField(
            controller: message,
            enabled: !busy,
            maxLines: 3,
            maxLength: 2000,
            decoration: InputDecoration(
              labelText: tr('Message to support', '문의 내용'),
            ),
          ),
          button(tr('Send message', '보내기'), support),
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
