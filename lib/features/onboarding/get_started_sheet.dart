import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../design_system/brand_sheet.dart';
import '../../design_system/password_field.dart';
import '../../design_system/theme.dart';
import '../landing/client_handoff.dart';
import '../session/session_controller.dart';
import '../session/signup_controller.dart';
import 'onboarding_words.dart';

/// What the welcome sheet's buttons do. The app supplies them, so the sheet knows nothing of
/// routes or the session.
class GetStartedActions {
  const GetStartedActions({
    required this.onGoogle,
    required this.onLogIn,
    required this.readTerms,
    required this.createAccount,
    required this.onCreated,
    this.agreeKr,
    this.onTerms,
    this.onPrivacy,
  });

  /// Continue with Google: the sign-up screen's account chooser.
  final ValueChanged<Market> onGoogle;

  /// "Already have an account? Log in".
  final ValueChanged<Market> onLogIn;

  /// The Terms, to be read to the end; true when the client agreed there.
  final Future<bool> Function(Market market) readTerms;

  /// KR's agreement page (every required item, the 18+ line among them); true when all are
  /// agreed. Without it KR asks with the same two boxes as UK and PH.
  final Future<bool> Function(Market market)? agreeKr;

  /// Makes the account (signup_controller's [createAccount]); throws [ApiException].
  final Future<void> Function(
    Market market, {
    required String name,
    required String email,
    required String password,
  })
  createAccount;

  /// The account exists: the emailed code comes next.
  final void Function(Market market, String email) onCreated;

  /// The Terms and Privacy Policy, to read.
  final ValueChanged<Market>? onTerms, onPrivacy;
}

/// Opens the Get started sheet over the welcome.
Future<void> showGetStartedSheet(
  BuildContext context, {
  required Market market,
  required GetStartedActions actions,
}) {
  final w = OnboardingWords(market);
  return showBrandSheet<void>(
    context,
    page: SheetPage(
      title: w.t('Get started', '시작하기'),
      body: (_) => _GetStarted(market: market, actions: actions),
    ),
  );
}

/// The sheet's first page: the mark, the promise, three ways in, the promises and the terms.
class _GetStarted extends StatelessWidget {
  const _GetStarted({required this.market, required this.actions});
  final Market market;
  final GetStartedActions actions;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final w = OnboardingWords(market);
    void leave(ValueChanged<Market> then) {
      Navigator.of(context).pop();
      then(market);
    }

    return Column(
      key: const Key('get-started-sheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Image.asset(
            'assets/orbit/mark-gold.png',
            width: 44,
            height: 44,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          w.t(
            'Your story and your proof, kept together and private.',
            '내 이야기와 증거를 한곳에, 안전하게.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, height: 1.45, color: b.muted),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          key: const Key('get-started-google'),
          onPressed: () => leave(actions.onGoogle),
          icon: const _GoogleG(),
          label: Text(w.t('Continue with Google', 'Google로 계속하기')),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton(
          key: const Key('get-started-create'),
          onPressed: () => BrandSheet.of(context).push(
            SheetPage(
              title: w.t('Create your account', '계정 만들기'),
              body: (_) => SignUpForm(market: market, actions: actions),
            ),
          ),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          child: Text(w.t('Create account', '계정 만들기')),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            key: const Key('get-started-login'),
            onPressed: () => leave(actions.onLogIn),
            child: Text.rich(
              TextSpan(
                text: w.t('Already have an account? ', '이미 계정이 있나요? '),
                children: [
                  TextSpan(
                    text: w.t('Log in', '로그인'),
                    style: TextStyle(
                      color: b.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _Promises(
          words: w,
          onLearnMore: actions.onPrivacy == null
              ? null
              : () => leave(actions.onPrivacy!),
        ),
        const SizedBox(height: 14),
        _TermsLine(
          words: w,
          onTerms: actions.onTerms == null
              ? null
              : () => leave(actions.onTerms!),
          onPrivacy: actions.onPrivacy == null
              ? null
              : () => leave(actions.onPrivacy!),
        ),
      ],
    );
  }
}

/// Google's "G", drawn, so no brand image ships with the app.
class _GoogleG extends StatelessWidget {
  const _GoogleG();
  @override
  Widget build(BuildContext context) => const Text(
    'G',
    style: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w800,
      color: Color(0xff4285f4),
    ),
  );
}

/// The promises pill: three short promises, one at a time, with dots and Learn more.
class _Promises extends StatefulWidget {
  const _Promises({required this.words, this.onLearnMore});
  final OnboardingWords words;
  final VoidCallback? onLearnMore;
  @override
  State<_Promises> createState() => _PromisesState();
}

class _PromisesState extends State<_Promises> {
  int shown = 0;
  Timer? timer;

  List<(IconData, String)> get promises {
    final w = widget.words;
    return [
      (
        Icons.lock_outline,
        w.t('Only you can see your case.', '내 사건은 나만 볼 수 있어요.'),
      ),
      (
        Icons.handshake_outlined,
        w.t(
          'A lawyer sees it only when you share it.',
          '내가 공유할 때만 변호사가 볼 수 있어요.',
        ),
      ),
      (
        Icons.delete_outline,
        w.t('Delete your account and it all goes.', '계정을 삭제하면 모든 기록이 지워져요.'),
      ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    timer?.cancel();
    timer = null;
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      timer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (mounted) setState(() => shown = (shown + 1) % 3);
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final (icon, text) = promises[shown];
    return Container(
      key: const Key('get-started-promises'),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: b.sunk,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: b.successInk),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    text,
                    key: ValueKey('promise-$shown'),
                    style: TextStyle(fontSize: 13.5, color: b.text),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      GestureDetector(
                        key: Key('promise-dot-$i'),
                        onTap: () => setState(() => shown = i),
                        child: Container(
                          margin: const EdgeInsets.only(right: 5),
                          width: i == shown ? 14 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == shown ? b.text : b.line,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.onLearnMore != null)
            TextButton(
              key: const Key('get-started-learn-more'),
              onPressed: widget.onLearnMore,
              child: Text(widget.words.t('Learn more', '자세히')),
            ),
        ],
      ),
    );
  }
}

/// "By continuing you agree to the Terms and the Privacy Policy", both tappable.
class _TermsLine extends StatefulWidget {
  const _TermsLine({required this.words, this.onTerms, this.onPrivacy});
  final OnboardingWords words;
  final VoidCallback? onTerms, onPrivacy;
  @override
  State<_TermsLine> createState() => _TermsLineState();
}

class _TermsLineState extends State<_TermsLine> {
  late final terms = TapGestureRecognizer()..onTap = widget.onTerms;
  late final privacy = TapGestureRecognizer()..onTap = widget.onPrivacy;

  @override
  void dispose() {
    terms.dispose();
    privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final w = widget.words;
    final link = TextStyle(color: b.text, decoration: TextDecoration.underline);
    return Text.rich(
      key: const Key('get-started-terms'),
      textAlign: TextAlign.center,
      TextSpan(
        style: TextStyle(fontSize: 12.5, height: 1.5, color: b.muted),
        children: w.korean
            ? [
                const TextSpan(text: '계속하면 '),
                TextSpan(text: '이용약관', style: link, recognizer: terms),
                const TextSpan(text: ' 및 '),
                TextSpan(text: '개인정보처리방침', style: link, recognizer: privacy),
                const TextSpan(text: '에 동의하게 됩니다.'),
              ]
            : [
                const TextSpan(text: 'By continuing you agree to the '),
                TextSpan(text: 'Terms', style: link, recognizer: terms),
                const TextSpan(text: ' and the '),
                TextSpan(
                  text: 'Privacy Policy',
                  style: link,
                  recognizer: privacy,
                ),
                const TextSpan(text: '.'),
              ],
      ),
    );
  }
}

/// Sign-up inside the sheet: name, email, password, the Terms read to the end and the 18+ box
/// (for KR, its agreement page), then the account is made and the emailed code comes next.
class SignUpForm extends StatefulWidget {
  const SignUpForm({super.key, required this.market, required this.actions});
  final Market market;
  final GetStartedActions actions;
  @override
  State<SignUpForm> createState() => _SignUpFormState();
}

class _SignUpFormState extends State<SignUpForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  bool busy = false, terms = false, termsRead = false, adult = false;
  String? error;

  bool get kr => widget.market == Market.kr;
  bool get krPage => kr && widget.actions.agreeKr != null;
  OnboardingWords get w => OnboardingWords(widget.market);

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> readTerms() async {
    if (busy) return;
    final agreed = await widget.actions.readTerms(widget.market);
    if (agreed && mounted) {
      setState(() {
        termsRead = terms = true;
        error = null;
      });
    }
  }

  Future<void> agreeKr() async {
    if (busy) return;
    final agreed = await widget.actions.agreeKr!(widget.market);
    if (mounted) {
      setState(() {
        terms = adult = termsRead = agreed;
        if (agreed) error = null;
      });
    }
  }

  Future<void> submit() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (!(form.currentState?.validate() ?? false)) return;
    final missing = !terms
        ? (krPage
              ? '필수 약관에 모두 동의해 주세요.'
              : w.t(
                  'You must agree to the Terms of Service.',
                  '이용약관에 동의해야 합니다.',
                ))
        : !adult
        ? w.t(
            'Confirm that you are 18 or older to create an account.',
            '계정을 만들려면 만 18세 이상임을 확인해 주세요.',
          )
        : null;
    if (missing != null) {
      setState(() => error = missing);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final address = email.text.trim().toLowerCase();
    try {
      await widget.actions.createAccount(
        widget.market,
        name: name.text,
        email: address,
        password: password.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.actions.onCreated(widget.market, address);
    } on ApiException catch (e) {
      if (mounted) {
        setState(
          () => error = accountFailure(e, kr: kr, stage: AccountStage.signup),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget check(
    bool value,
    ValueChanged<bool> onChanged,
    String text, {
    String? hint,
    Key? key,
  }) => CheckboxListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    dense: true,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: busy ? null : (v) => onChanged(v ?? false),
    title: Text(text, style: const TextStyle(fontSize: 14.5)),
    subtitle: hint == null
        ? null
        : Text(hint, style: const TextStyle(fontSize: 12.5)),
  );

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Form(
      key: form,
      child: AutofillGroup(
        child: Column(
          key: const Key('signup-sheet-form'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('signup-name'),
              controller: name,
              enabled: !busy,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.name],
              decoration: InputDecoration(labelText: w.t('Your name', '이름')),
              validator: (v) => (v ?? '').trim().isEmpty
                  ? w.t('Enter your name.', '이름을 입력해 주세요.')
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('signup-email'),
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              decoration: InputDecoration(
                labelText: w.t('Email address', '이메일 주소'),
                hintText: 'you@example.com',
              ),
              validator: (v) => checkEmail(v, kr: kr),
            ),
            const SizedBox(height: 12),
            PasswordField(
              key: const Key('signup-password'),
              controller: password,
              label: w.t('Create a password', '비밀번호 만들기'),
              hint: w.t('At least 10 characters', '10자 이상'),
              ko: kr,
              enabled: !busy,
              rules: PasswordRule.standard(ko: kr),
              autofillHints: const [AutofillHints.newPassword],
              validator: (v) => checkNewPassword(v, kr: kr),
            ),
            const SizedBox(height: 8),
            if (krPage)
              _KrAgreementRow(
                agreed: terms && adult,
                onTap: busy ? null : agreeKr,
              )
            else ...[
              // Ticked by agreeing at the end of the Terms; until they're read, it opens them.
              check(
                terms,
                (v) => termsRead ? setState(() => terms = v) : readTerms(),
                w.t('I agree to the Terms of Service.', '이용약관에 동의합니다.'),
                hint: termsRead
                    ? null
                    : w.t(
                        'Tap to read the Terms to the end first.',
                        '먼저 이용약관을 끝까지 읽어 주세요.',
                      ),
                key: const Key('signup-terms'),
              ),
              check(
                adult,
                (v) => setState(() => adult = v),
                w.t(
                  'I confirm that I am 18 years of age or older.',
                  '본인은 만 18세 이상임을 확인합니다.',
                ),
                key: const Key('signup-adult'),
              ),
            ],
            if (error != null)
              Container(
                key: const Key('signup-error'),
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: b.dangerSoft,
                  border: Border.all(color: b.dangerLine),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  error!,
                  style: TextStyle(color: b.danger, fontSize: 14),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('signup-submit'),
              onPressed: busy ? null : submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              child: busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(w.t('Create account', '계정 만들기')),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(child: Divider(color: b.line)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      w.t('or', '또는'),
                      style: TextStyle(color: b.muted, fontSize: 13),
                    ),
                  ),
                  Expanded(child: Divider(color: b.line)),
                ],
              ),
            ),
            OutlinedButton.icon(
              key: const Key('signup-google'),
              onPressed: busy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.actions.onGoogle(widget.market);
                    },
              icon: const _GoogleG(),
              label: Text(w.t('Continue with Google', 'Google로 계속하기')),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// KR's one agreement row: opens the agreement page; ticked once every required item is.
class _KrAgreementRow extends StatelessWidget {
  const _KrAgreementRow({required this.agreed, this.onTap});
  final bool agreed;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Material(
      color: agreed ? b.successSoft : b.sunk,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('signup-kr-terms'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(
                agreed ? Icons.check_circle : Icons.radio_button_unchecked,
                color: agreed ? b.successInk : b.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  agreed ? '필수 약관에 동의했습니다' : '약관 동의 (필수)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: b.muted),
            ],
          ),
        ),
      ),
    );
  }
}
