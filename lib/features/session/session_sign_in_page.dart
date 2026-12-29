import '../../design_system/theme.dart';
import '../../l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/password_field.dart';
import 'package:go_router/go_router.dart';
import 'google_auth.dart';
import 'session_controller.dart';
import 'sign_in_code_page.dart';
import 'signup_controller.dart' show checkEmail;

class SessionSignInPage extends StatefulWidget {
  const SessionSignInPage({
    super.key,
    required this.session,
    this.initialTenant,
    this.onAccount,
    this.onTerms,
    this.googleIdToken,
  });
  final SessionController session;
  final String? initialTenant;
  final Future<void> Function(String tenant, Uri target)? onAccount;

  /// Shows the market's Terms to be read to the end; true when the client agreed there. Asked
  /// when Google would create a new account (TERMS_ACCEPTANCE_REQUIRED).
  final Future<bool> Function(String tenant)? onTerms;

  /// Where the Google ID token comes from; the native Google SDK unless a test supplies one.
  final GoogleIdTokenSource? googleIdToken;
  @override
  State<SessionSignInPage> createState() => _SessionSignInPageState();
}

class _SessionSignInPageState extends State<SessionSignInPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(), password = TextEditingController();
  static const markets = {
    'KR': 'South Korea',
    'UK': 'United Kingdom',
    'PH': 'Philippines',
  };
  late String? tenant = markets.containsKey(widget.initialTenant)
      ? widget.initialTenant
      : null;
  bool remember = false, busy = false;
  String? error;

  /// The refusal was a wrong email or password: shown with a way to reset it.
  bool mismatch = false;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
      mismatch = false;
    });
    try {
      await widget.session.signIn(
        tenant: tenant!,
        email: email.text,
        password: password.text,
        remember: remember,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 428) {
        await openAccount('/update-required-password');
      } else if (e.code == 'EMAIL_NOT_VERIFIED') {
        // Right password, unverified email: the code step sends a new code, and verifying it
        // finishes this sign-in, keeping the session only if "Keep me signed in" was ticked.
        await openAccount('/verify-email', extra: {'remember': '$remember'});
      } else {
        setState(() {
          error = e.message;
          mismatch = e.statusCode == 401;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = AppLocalizations.of(context)!.signInFailure);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// "Email me a sign-in code instead": the code page for the email typed, on the chosen market.
  Future<void> emailCode() async {
    if (busy) return;
    final market = tenant;
    final strings = AppLocalizations.of(context)!;
    if (market == null) {
      setState(() => error = strings.chooseMarket);
      return;
    }
    final address = email.text.trim();
    final problem = checkEmail(address, kr: market == 'KR');
    if (problem != null) {
      setState(() {
        error = problem;
        mismatch = false;
      });
      return;
    }
    setState(() => error = null);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SignInCodePage(
          session: widget.session,
          tenant: market,
          email: address,
          remember: remember,
        ),
      ),
    );
  }

  Future<void> google(bool ko) async {
    if (busy) return;
    final market = tenant;
    if (market == null) {
      setState(() => error = AppLocalizations.of(context)!.chooseMarket);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final failure = await continueWithGoogle(
        context,
        session: widget.session,
        tenant: market,
        remember: remember,
        ko: ko,
        reviewTerms: widget.onTerms == null
            ? null
            : () => widget.onTerms!(market),
        idToken: widget.googleIdToken,
        onPasswordUpdate: (address) =>
            openAccount('/update-required-password', email: address),
      );
      if (mounted && failure != null) setState(() => error = failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openAccount(
    String path, {
    String? email,
    Map<String, String> extra = const {},
  }) async {
    final market = tenant;
    if (market == null) {
      setState(() => error = AppLocalizations.of(context)!.chooseMarket);
      return;
    }
    final address = email ?? this.email.text.trim();
    final uri = Uri(
      path: path,
      queryParameters: {
        'market': market,
        if (address.isNotEmpty) 'email': address,
        ...extra,
      },
    );
    if (widget.onAccount != null) {
      await widget.onAccount!(market, uri);
    } else if (mounted) {
      await context.push(uri.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    locale: tenant == null
        ? Localizations.localeOf(context)
        : Locale(tenant == 'KR' ? 'ko' : 'en'),
    child: Builder(builder: buildForm),
  );

  Widget buildForm(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final b = Brand.of(context);
    final ko =
        tenant == 'KR' && Localizations.localeOf(context).languageCode == 'ko';
    String tr(String en, String kr) => ko ? kr : en;
    final market = SizedBox(
      width: 132,
      child: DropdownButtonFormField<String>(
        // The surrounding locale can change with the selection. Rebuild the
        // decorated field so its menu lays out using the new text baselines.
        key: ValueKey(tenant),
        initialValue: tenant,
        isExpanded: true,
        borderRadius: BorderRadius.circular(16),
        dropdownColor: b.panel,
        icon: Icon(Icons.expand_more, size: 18, color: b.muted),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: b.canvas.withValues(alpha: .4),
          contentPadding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: BorderSide(color: b.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(22),
            borderSide: BorderSide(color: b.line),
          ),
          errorStyle: const TextStyle(height: 0, fontSize: 0),
        ),
        hint: Text(
          strings.market,
          style: TextStyle(fontSize: 13, color: b.muted),
        ),
        selectedItemBuilder: (_) => [
          for (final code in markets.keys)
            Row(
              children: [
                Icon(Icons.public, size: 15, color: b.text),
                const SizedBox(width: 7),
                Text(
                  code,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                    color: b.text,
                  ),
                ),
              ],
            ),
        ],
        items: markets.entries
            .map(
              (m) => DropdownMenuItem(
                value: m.key,
                child: Text(m.value, style: const TextStyle(fontSize: 14)),
              ),
            )
            .toList(),
        onChanged: busy
            ? null
            : (v) => setState(() {
                tenant = v;
                error = null;
              }),
        validator: (v) {
          if (v != null) return null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => error = strings.selectMarket);
          });
          return strings.selectMarket;
        },
      ),
    );
    return PopScope(
      canPop: !busy,
      child: Form(
        key: form,
        child: AuthFrame(
          leading: Navigator.canPop(context)
              ? RoundBack(
                  onPressed: busy ? null : () => Navigator.maybePop(context),
                )
              : null,
          trailing: Semantics(label: strings.market, child: market),
          eyebrow: tr('Log in', '로그인'),
          title: tr('Welcome back', '다시 오셨군요'),
          subtitle: tr(
            'Pick up your case where you left it.',
            '로그인하고 사건을 이어서 진행하세요.',
          ),
          footer: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('New here?', '처음이신가요?'),
                style: TextStyle(fontSize: 14, color: b.muted),
              ),
              TextButton(
                onPressed: busy ? null : () => openAccount('/signup'),
                child: Text(
                  tr('Create an account', '회원가입'),
                  style: TextStyle(
                    color: b.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          children: [
            AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: email,
                    enabled: !busy,
                    autofillHints: const [
                      AutofillHints.username,
                      AutofillHints.email,
                    ],
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: tr('Email', '이메일'),
                      hintText: 'you@example.com',
                    ),
                    validator: (s) => s == null || !s.trim().contains('@')
                        ? strings.enterEmail
                        : null,
                  ),
                  const SizedBox(height: 12),
                  PasswordField(
                    controller: password,
                    label: tr('Password', '비밀번호'),
                    hint: tr('Your password', '비밀번호를 입력하세요'),
                    ko: ko,
                    enabled: !busy,
                    hasError: mismatch,
                    trailingLabel: TextButton(
                      key: const ValueKey('forgot-password'),
                      onPressed: busy
                          ? null
                          : () => openAccount('/forgot-password'),
                      style: TextButton.styleFrom(
                        foregroundColor: b.accent,
                        minimumSize: const Size(44, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: Text(
                        tr('Forgot password?', '비밀번호를 잊으셨나요?'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    onSubmitted: (_) => submit(),
                    validator: (s) =>
                        s == null || s.isEmpty ? strings.enterPassword : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: Text(
                tr('Keep me logged in on this device', '이 기기에서 로그인 상태 유지'),
                style: TextStyle(fontSize: 13.5, color: b.text),
              ),
              value: remember,
              onChanged: busy
                  ? null
                  : (v) => setState(() => remember = v ?? false),
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Container(
                  key: const ValueKey('signin-error'),
                  margin: const EdgeInsets.symmetric(vertical: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: b.dangerSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: b.dangerLine),
                  ),
                  child: mismatch
                      ? Text.rich(
                          TextSpan(
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.45,
                              color: b.danger,
                            ),
                            children: [
                              TextSpan(
                                text: tr(
                                  'That email and password don’t match. Try again or ',
                                  '이메일 또는 비밀번호가 맞지 않습니다. 다시 시도하거나 ',
                                ),
                              ),
                              WidgetSpan(
                                alignment: PlaceholderAlignment.baseline,
                                baseline: TextBaseline.alphabetic,
                                child: GestureDetector(
                                  key: const ValueKey('reset-from-error'),
                                  onTap: busy
                                      ? null
                                      : () => openAccount('/forgot-password'),
                                  child: Text(
                                    tr('reset your password', '비밀번호를 재설정'),
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: b.danger,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                        )
                      : Text(error!, style: TextStyle(color: b.danger)),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy ? null : submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
              ),
              child: Text(busy ? strings.signingIn : tr('Log in', '로그인')),
            ),
            Center(
              child: TextButton(
                key: const ValueKey('signin-email-code'),
                onPressed: busy ? null : emailCode,
                child: Text(
                  tr('Email me a sign-in code instead', '대신 로그인 코드를 이메일로 받기'),
                ),
              ),
            ),
            if (!kIsWeb)
              GoogleAuthSection(
                ko: ko,
                onPressed: busy ? null : () => google(ko),
                onTerms: busy ? null : () => openAccount('/terms'),
              ),
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                key: const ValueKey('signin-help'),
                onPressed: busy
                    ? null
                    : () => context.push(
                        Uri(
                          path: '/contact',
                          queryParameters: {'market': ?tenant},
                        ).toString(),
                      ),
                icon: const Icon(Icons.help_outline, size: 18),
                label: Text(tr('Need help?', '도움이 필요하신가요?')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
