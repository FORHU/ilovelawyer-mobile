import '../../design_system/readable_width.dart';
import 'package:flutter/material.dart';

import '../../design_system/auth_frame.dart';
import '../../design_system/load_states.dart';
import '../../design_system/theme.dart';
import '../cases/voice_consent.dart';
import 'session_controller.dart';

/// Where New case is, and where it starts on the form instead of the story.
const firstCasePath = '/cases/new';
const firstCaseFormPath = '/cases/new?mode=form';

/// A short reading of what's agreed to. Display only: the answer is recorded against the full
/// text, one tap away under "Read the full text".
const _inShort = [
  'Our AI reads what you tell us and upload, to ask questions and prepare your case.',
  'It may include sensitive information, like your health or a criminal record.',
  'A lawyer sees your full case only once you engage them.',
  'You can change your mind at any time in Settings, or ask us to delete your data, apart from records we must keep.',
];

/// The law each market's clients are protected under (KR's step shows its own choices).
const _protectedUnder = {
  'UK': 'Protected under UK data protection law (UK GDPR).',
  'PH': 'Protected under the Philippine Data Privacy Act of 2012 (RA 10173).',
};

/// Where every sign-in lands first, as the web's afterSignInPath decides. A client with a case
/// goes on to [next]. One with none never lands on an empty list: it goes through the new-client
/// flow's step 2 of 2, agreeing before anything is told that the AI may read sensitive
/// information (SENSITIVE_INFO, source "first_login"; on KR, the AI choices), then on to its first
/// case. "Not now" goes to the form, which the AI doesn't need to read; nothing is saved, so the
/// app asks again before the AI first reads anything. A UK or PH client who already agreed goes
/// straight on.
class OnboardingPrivacyPage extends StatefulWidget {
  const OnboardingPrivacyPage({
    super.key,
    required this.session,
    required this.listCases,
    required this.next,
    required this.go,
    required this.onPrivacy,
  });
  final SessionController session;

  /// The account's cases, open or (with archived) archived.
  final Future<List<Object?>> Function({bool archived}) listCases;

  /// Where a client with a case goes.
  final String next;
  final void Function(String path) go;
  final VoidCallback onPrivacy;
  @override
  State<OnboardingPrivacyPage> createState() => _OnboardingPrivacyPageState();
}

enum _Stage { checking, failed, ask }

class _OnboardingPrivacyPageState extends State<OnboardingPrivacyPage> {
  _Stage stage = _Stage.checking;
  bool agreed = false, fullText = false, saving = false, saveFailed = false;
  bool get kr => widget.session.tenantCode == 'KR';
  bool get ko => kr && Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String korean) => ko ? korean : en;

  @override
  void initState() {
    super.initState();
    check();
  }

  /// Whether the account has a case, open or archived. Null when it couldn't be checked: the
  /// sign-in then lands as a returning client's.
  Future<bool?> hasAnyCase() async {
    try {
      if ((await widget.listCases()).isNotEmpty) return true;
      return (await widget.listCases(archived: true)).isNotEmpty;
    } catch (_) {
      return null;
    }
  }

  Future<void> check() async {
    setState(() => stage = _Stage.checking);
    final hasCases = await hasAnyCase();
    if (!mounted) return;
    if (hasCases != false) return widget.go(widget.next);
    if (kr) return setState(() => stage = _Stage.ask);
    try {
      final rows = await widget.session.request('GET', '/consents');
      if (!mounted) return;
      final answer = (rows as List).whereType<Map>().where(
        (row) => row['purpose'] == 'SENSITIVE_INFO',
      );
      final granted =
          answer.isNotEmpty &&
          answer.first['status'] == 'granted' &&
          answer.first['outdated'] != true;
      if (granted) return widget.go(firstCasePath);
      setState(() => stage = _Stage.ask);
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.failed);
    }
  }

  Future<void> agree() async {
    if (saving) return;
    setState(() {
      saving = true;
      saveFailed = false;
    });
    try {
      await widget.session.request(
        'PUT',
        '/consents/SENSITIVE_INFO',
        body: {'granted': true, 'source': 'first_login'},
      );
      if (mounted) widget.go(firstCasePath);
    } catch (_) {
      if (mounted) setState(() => saveFailed = true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    if (stage == _Stage.ask && kr) {
      return Scaffold(
        body: ReadableWidth(
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: StepBar(step: 2, total: 2),
                ),
                Expanded(
                  child: AiConsentChoices(
                    session: widget.session,
                    source: 'first_login',
                    onContinue: () => widget.go(firstCasePath),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return PopScope(
      canPop: false,
      child: AuthFrame(
        progress: (2, 2),
        eyebrow: t('Your privacy', '개인정보 보호'),
        title: t('Before you start', '시작하기 전에'),
        subtitle: stage == _Stage.ask
            ? 'What you tell us about your problem may be sensitive. Here’s how we handle it.'
            : null,
        children: switch (stage) {
          _Stage.checking => [
            LoadingNote(message: t('Loading', '불러오는 중')),
          ],
          _Stage.failed => [
            LoadError(
              title: t(
                'We couldn’t load this step.',
                '이 단계를 불러오지 못했어요.',
              ),
              hint: t(
                'Check your connection and try again.',
                '인터넷 연결을 확인하고 다시 시도해 주세요.',
              ),
              retryLabel: t('Try again', '다시 시도'),
              onRetry: check,
            ),
          ],
          _Stage.ask => askChildren(b),
        },
      ),
    );
  }

  List<Widget> askChildren(Brand b) => [
    // The design's green-ticked promises: the short reading, then the law for this market.
    for (final line in _inShort)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 1),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: b.successSoft,
              ),
              child: Icon(Icons.check, size: 14, color: b.successInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                line,
                style: TextStyle(fontSize: 15, height: 1.5, color: b.text),
              ),
            ),
          ],
        ),
      ),
    if (_protectedUnder[widget.session.tenantCode] case final law?)
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Container(
          key: const ValueKey('privacy-law'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: b.sunk,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.verified_user_outlined, size: 16, color: b.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  law,
                  style: TextStyle(fontSize: 13, height: 1.4, color: b.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const ValueKey('privacy-full-text'),
        onPressed: () => setState(() => fullText = !fullText),
        icon: AnimatedRotation(
          turns: fullText ? .5 : 0,
          duration: const Duration(milliseconds: 200),
          child: const Icon(Icons.expand_more, size: 18),
        ),
        iconAlignment: IconAlignment.end,
        label: const Text('Read the full text'),
      ),
    ),
    if (fullText)
      Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: b.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sensitiveInfoFullText,
              style: TextStyle(fontSize: 14, height: 1.55, color: b.muted),
            ),
            TextButton(
              onPressed: widget.onPrivacy,
              child: const Text('Read the Privacy Policy'),
            ),
          ],
        ),
      ),
    const SizedBox(height: 6),
    // A Material, not a coloured box, so the tile's ink still shows on the panel colour.
    Material(
      color: b.panel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: agreed ? b.accent : b.line),
      ),
      child: CheckboxListTile(
        key: const ValueKey('privacy-agree'),
        controlAffinity: ListTileControlAffinity.leading,
        value: agreed,
        onChanged: saving ? null : (v) => setState(() => agreed = v ?? false),
        title: const Text(
          'I agree to how my sensitive information is handled',
          style: TextStyle(fontSize: 15, height: 1.45),
        ),
      ),
    ),
    if (saveFailed)
      Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            'Couldn’t save your answer. Try again.',
            style: TextStyle(color: b.danger),
          ),
        ),
      ),
    const SizedBox(height: 18),
    FilledButton(
      key: const ValueKey('privacy-continue'),
      onPressed: agreed && !saving ? agree : null,
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      child: Text(saving ? 'Saving…' : 'Continue'),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        'Next, you can talk or type what happened.',
        key: const ValueKey('privacy-next-hint'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, height: 1.45, color: b.muted),
      ),
    ),
    // A small link, so the form stays a way out without competing with Continue.
    Center(
      child: TextButton(
        key: const ValueKey('privacy-not-now'),
        onPressed: saving ? null : () => widget.go(firstCaseFormPath),
        style: TextButton.styleFrom(
          foregroundColor: b.muted,
          textStyle: const TextStyle(
            fontSize: 13,
            decoration: TextDecoration.underline,
          ),
        ),
        child: const Text('Not now, I’ll fill in a form instead'),
      ),
    ),
  ];
}
