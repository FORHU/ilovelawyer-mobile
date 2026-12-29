import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../session/session_controller.dart';

// The notices the client web app's shell shows a signed-in client on every page
// (components/shell/app-shell.tsx):
// - the AI provider notice for Philippine clients (ph-ai-model-notice.tsx), as a warning that closes
//   by itself, once a session and again as soon as the notices change;
// - a changed privacy notice (privacy-notice-banner.tsx), as a banner until the client dismisses
//   it, which records that they were shown that revision.

/// The privacy notice revision this app shows at /privacy for a market and language, from the same
/// bundled copy NativePolicyPage reads; null while the market's notice is still being prepared.
Future<String?> bundledPrivacyVersion(String tenant, String lang) async {
  try {
    final data = jsonDecode(
      await rootBundle.loadString('assets/client-policies.json'),
    );
    final copy = data['$tenant-$lang'] ?? data['$tenant-en'];
    final version = copy?['privacy']?['version'];
    return version is String && version.isNotEmpty && version != 'preparing'
        ? version
        : null;
  } catch (_) {
    return null;
  }
}

class AiModelNotice {
  AiModelNotice.fromJson(Map json)
    : audience = '${json['audience'] ?? ''}',
      model = '${json['model'] ?? ''}',
      effectiveAfter = DateTime.tryParse('${json['effectiveAfter'] ?? ''}'),
      active = json['active'] == true;
  final String audience, model;
  final DateTime? effectiveAfter;
  final bool active;
}

/// What the notices say: the same list isn't shown twice, but a change shows at once.
String noticeSignature(List<AiModelNotice> notices) =>
    (notices
            .map(
              (n) =>
                  '${n.model}:${n.active ? 'active' : n.effectiveAfter?.toUtc().toIso8601String()}',
            )
            .toList()
          ..sort())
        .join('|');

String _when(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// Long enough to read three lines and reach the privacy link.
const aiNoticeDuration = Duration(seconds: 15);

class ClientNotices extends StatefulWidget {
  const ClientNotices({
    super.key,
    required this.session,
    required this.child,
    required this.openPath,
    this.privacyVersion = bundledPrivacyVersion,
    this.pollEvery = const Duration(seconds: 30),
    this.recheck,
  });
  final SessionController session;
  final Widget child;

  /// Opens one of the app's pages, such as /privacy?market=PH.
  final ValueChanged<String> openPath;
  final Future<String?> Function(String tenant, String lang) privacyVersion;

  /// How often a PH client's AI provider notices are checked for a change.
  final Duration pollEvery;

  /// Fires when the API says the market's notices changed (a push to its topic): both are
  /// checked again at once.
  final Listenable? recheck;
  @override
  State<ClientNotices> createState() => _ClientNoticesState();
}

class _ClientNoticesState extends State<ClientNotices>
    with WidgetsBindingObserver {
  String? account;
  Timer? poll;

  /// What was last shown for each account this run of the app.
  final shownAi = <String, String>{};
  String? bannerFor;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(changed);
    widget.recheck?.addListener(checkAgain);
    WidgetsBinding.instance.addPostFrameCallback((_) => changed());
  }

  @override
  void didUpdateWidget(ClientNotices old) {
    super.didUpdateWidget(old);
    if (old.recheck != widget.recheck) {
      old.recheck?.removeListener(checkAgain);
      widget.recheck?.addListener(checkAgain);
    }
  }

  void checkAgain() {
    final now = account;
    if (!mounted || now == null) return;
    checkPrivacy(now);
    if (widget.session.tenantCode == 'PH') checkAi();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(changed);
    widget.recheck?.removeListener(checkAgain);
    poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && account != null) checkAi();
  }

  bool get ko =>
      widget.session.tenantCode == 'KR' &&
      Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String kr) => ko ? kr : en;

  void changed() {
    if (!mounted) return;
    final s = widget.session;
    final now = s.signedIn ? '${s.tenantCode}/${s.userId}' : null;
    if (now == account) return;
    account = now;
    poll?.cancel();
    if (bannerFor != null) {
      ScaffoldMessenger.maybeOf(context)?.hideCurrentMaterialBanner();
      bannerFor = null;
    }
    if (now == null) return;
    checkPrivacy(now);
    if (s.tenantCode == 'PH') {
      checkAi();
      poll = Timer.periodic(widget.pollEvery, (_) => checkAi());
    }
  }

  Future<void> checkPrivacy(String forAccount) async {
    try {
      final me = await widget.session.request('GET', '/users/me');
      if (!mounted || account != forAccount || me is! Map) return;
      if (me['role'] != null && me['role'] != 'USER') return;
      if (me['privacyNoticeNeedsReview'] != true) return;
      final tenant = widget.session.tenantCode!;
      final version = await widget.privacyVersion(tenant, ko ? 'ko' : 'en');
      if (!mounted || account != forAccount) return;
      // Only the revision this app can show is the one the client is asked to read.
      if (version == null || version != me['privacyNoticeCurrentVersion']) {
        return;
      }
      showPrivacy(forAccount, tenant, version);
    } catch (_) {
      // Asked again at the next sign-in.
    }
  }

  void showPrivacy(
    String forAccount,
    String tenant,
    String version, {
    String? error,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    if (bannerFor != null) messenger.hideCurrentMaterialBanner();
    bannerFor = forAccount;
    messenger.showMaterialBanner(
      MaterialBanner(
        key: const ValueKey('privacy-notice-banner'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              t(
                'Please review the current privacy notice.',
                '현재 개인정보처리방침을 확인해 주세요.',
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  error,
                  key: const ValueKey('privacy-notice-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
        leading: const Icon(Icons.privacy_tip_outlined),
        actions: [
          TextButton(
            key: const ValueKey('privacy-notice-read'),
            onPressed: () => widget.openPath(
              Uri(
                path: '/privacy',
                queryParameters: {'market': tenant},
              ).toString(),
            ),
            child: Text(t('Read the Privacy Policy', '개인정보처리방침 읽기')),
          ),
          TextButton(
            key: const ValueKey('privacy-notice-dismiss'),
            onPressed: () => dismissPrivacy(forAccount, tenant, version),
            child: Text(t('Dismiss', '닫기')),
          ),
        ],
      ),
    );
  }

  Future<void> dismissPrivacy(
    String forAccount,
    String tenant,
    String version,
  ) async {
    if (saving) return;
    saving = true;
    try {
      await widget.session.request(
        'POST',
        '/users/me/privacy-notice-seen',
        body: {'version': version},
      );
      if (!mounted || account != forAccount) return;
      ScaffoldMessenger.maybeOf(context)?.hideCurrentMaterialBanner();
      bannerFor = null;
    } catch (e) {
      if (!mounted || account != forAccount) return;
      if (e is ApiException && e.code == 'PRIVACY_NOTICE_VERSION_CHANGED') {
        // The notice changed meanwhile: ask about the current one instead.
        ScaffoldMessenger.maybeOf(context)?.hideCurrentMaterialBanner();
        bannerFor = null;
        checkPrivacy(forAccount);
      } else {
        showPrivacy(
          forAccount,
          tenant,
          version,
          error: t(
            "Couldn’t save your answer. Try again.",
            '답변을 저장하지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      }
    } finally {
      saving = false;
    }
  }

  Future<void> checkAi() async {
    final forAccount = account;
    if (forAccount == null || widget.session.tenantCode != 'PH') return;
    try {
      final data = await widget.session.request(
        'GET',
        '/users/me/ai-model-notices',
      );
      if (!mounted || account != forAccount || data is! Map) return;
      final notices = [
        for (final n in (data['notices'] as List? ?? const []).whereType<Map>())
          AiModelNotice.fromJson(n),
      ].where((n) => n.audience == 'clients').toList();
      if (notices.isEmpty) return;
      final signature = noticeSignature(notices);
      if (shownAi[forAccount] == signature) return;
      shownAi[forAccount] = signature;
      showAi(notices);
    } catch (_) {
      // Checked again at the next poll.
    }
  }

  void showAi(List<AiModelNotice> notices) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        key: const ValueKey('ph-ai-model-notice'),
        duration: aiNoticeDuration,
        // A toast that closes by itself, though it carries the privacy link.
        persist: false,
        showCloseIcon: true,
        behavior: SnackBarBehavior.floating,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            const Text(
              'AI provider notice for Philippine clients',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final n in notices)
              Text(
                '${n.model}: ${n.active || n.effectiveAfter == null ? 'Enabled.' : 'May be enabled on or after ${_when(n.effectiveAfter!)}.'}',
              ),
            const Text(
              'When an enabled DeepSeek model is used, relevant case or document text when your AI processing choices allow it may be sent to DeepSeek in China.',
            ),
          ],
        ),
        action: SnackBarAction(
          label: 'Read the privacy notice',
          onPressed: () => widget.openPath('/privacy?market=PH'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
