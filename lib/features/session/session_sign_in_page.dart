import '../../design_system/theme.dart';
import '../../l10n/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import 'package:go_router/go_router.dart';
import 'google_auth.dart';
import 'session_controller.dart';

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
  bool remember = false, busy = false, visible = false;
  String? error;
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
        setState(() => error = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = AppLocalizations.of(context)!.signInFailure);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
          eyebrow: tr('Your case folder', '내 사건 폴더'),
          title: tr('Sign in', '로그인'),
          subtitle: tr(
            'Pick up where you left your case.',
            '로그인하고 사건을 이어서 진행하세요.',
          ),
          footer: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('New to ilovelawyer?', 'ilovelawyer가 처음이신가요?'),
                style: TextStyle(fontSize: 14, color: b.muted),
              ),
              TextButton(
                onPressed: busy ? null : () => openAccount('/signup'),
                child: Text(
                  tr('Create an account', '회원가입'),
                  style: TextStyle(
                    color: b.text,
                    decoration: TextDecoration.underline,
                    decorationColor: b.accent,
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
                      labelText: tr('Email address', '이메일 주소'),
                      hintText: 'you@example.com',
                    ),
                    validator: (s) => s == null || !s.trim().contains('@')
                        ? strings.enterEmail
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: password,
                    enabled: !busy,
                    autofillHints: const [AutofillHints.password],
                    obscureText: !visible,
                    autocorrect: false,
                    enableSuggestions: false,
                    onFieldSubmitted: (_) => submit(),
                    decoration: InputDecoration(
                      labelText: tr('Password', '비밀번호'),
                      hintText: tr('Your password', '비밀번호를 입력하세요'),
                      suffixIcon: IconButton(
                        icon: Icon(
                          visible
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 19,
                        ),
                        tooltip: visible
                            ? strings.hidePassword
                            : strings.showPassword,
                        onPressed: busy
                            ? null
                            : () => setState(() => visible = !visible),
                      ),
                    ),
                    validator: (s) =>
                        s == null || s.isEmpty ? strings.enterPassword : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(
                      tr('Keep me signed in', '로그인 상태 유지'),
                      style: TextStyle(fontSize: 13.5, color: b.text),
                    ),
                    value: remember,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => remember = v ?? false),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => openAccount('/forgot-password'),
                  child: Text(
                    tr('Forgot password?', '비밀번호를 잊으셨나요?'),
                    style: const TextStyle(fontSize: 13.5),
                  ),
                ),
              ],
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(error!, style: TextStyle(color: b.danger)),
                ),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: busy ? null : submit,
              style: FilledButton.styleFrom(
                backgroundColor: b.inverse,
                foregroundColor: b.onInverse,
                minimumSize: const Size.fromHeight(56),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(busy ? strings.signingIn : strings.signIn),
                  const SizedBox(width: 10),
                  const Icon(Icons.arrow_forward, size: 18),
                ],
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
