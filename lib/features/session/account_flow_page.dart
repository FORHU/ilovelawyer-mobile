import '../../design_system/theme.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/code_boxes.dart';
import '../../design_system/password_field.dart';
import '../../design_system/private_pill.dart';
import 'google_auth.dart';
import 'session_controller.dart';

enum _Step { signup, verify, forgot, sent, reset, update, done }

/// The API sends a new email code only once the last has expired (3 minutes), so Resend waits too.
const resendCooldown = Duration(minutes: 3);

/// A countdown as m:ss ("2:59").
String formatCountdown(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Sign-up and the other account steps, the way the client site does them. Sign-up is the
/// new-client flow's step 1 of 2. The form asks for a name, email and password, an agreement to
/// the Terms (read to the end first) and the 18+ confirmation, on every market, with Google under
/// "or". The emailed code then verifies the address and signs in; the app goes on to step 2
/// (OnboardingPrivacyPage).
class AccountFlowPage extends StatefulWidget {
  const AccountFlowPage({
    super.key,
    required this.session,
    required this.tenant,
    required this.path,
    required this.onTerms,
    required this.onSignIn,
    this.onPrivacy,
    this.googleIdToken,
  });
  final SessionController session;
  final String tenant;
  final Uri path;

  /// Shows the Terms to be read to the end; true when the client agreed to them there.
  final Future<bool> Function(BuildContext, String) onTerms;
  final VoidCallback onSignIn;

  /// Opens the Privacy Policy (the KR sign-up's note about where case files are stored).
  final VoidCallback? onPrivacy;

  /// Where the Google ID token comes from; the native Google SDK unless a test supplies one.
  final GoogleIdTokenSource? googleIdToken;
  @override
  State<AccountFlowPage> createState() => _AccountFlowPageState();
}

class _AccountFlowPageState extends State<AccountFlowPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController(),
      current = TextEditingController(),
      code = TextEditingController(),
      resetLink = TextEditingController();
  late _Step step;
  bool busy = false, terms = false, termsRead = false, adult = false;

  /// The code step came from this sign-up ("Use a different email"), not from Sign In.
  bool fromSignup = false;
  String? error, message;

  /// Seconds before another code can be asked for.
  int wait = 0;
  Timer? ticker;
  late final privacyTap = TapGestureRecognizer()
    ..onTap = () => widget.onPrivacy?.call();
  bool get kr => widget.tenant == 'KR';
  String t(String en, String ko) => kr ? ko : en;
  String get address => email.text.trim().toLowerCase();

  /// Sign In's "Keep me signed in", carried to the code step it opened; a new account is kept.
  bool get remember => widget.path.queryParameters['remember'] != 'false';

  @override
  void initState() {
    super.initState();
    email.text = widget.path.queryParameters['email'] ?? '';
    resetLink.text = widget.path.queryParameters['token'] ?? '';
    step = switch (widget.path.path) {
      '/forgot-password' => _Step.forgot,
      '/reset-password' => _Step.reset,
      '/verify-email' => _Step.verify,
      '/update-required-password' => _Step.update,
      _ => _Step.signup,
    };
    // "Continue with Google" on the Welcome opens the account chooser at once.
    if (step == _Step.signup &&
        widget.path.queryParameters['google'] == '1' &&
        !kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) google();
      });
    }
    // Sign In found the email unverified: send a new code straight away, as the web does.
    if (step == _Step.verify && validateEmail(address) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          run(
            () => resend(
              notice: t(
                'Verify your email to finish signing in. We sent a new code to your inbox.',
                '로그인을 마치려면 이메일을 인증하세요. 받은편지함으로 새 코드를 보냈습니다.',
              ),
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    privacyTap.dispose();
    for (final c in [name, email, password, current, code, resetLink]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<dynamic> api(String method, String path, {Object? body}) => widget
      .session
      .accountRequest(widget.tenant, method, '/auth/native/$path', body: body);
  String? validateEmail(String? value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
      ? null
      : t('Enter a valid email address.', '이메일 주소를 확인해 주세요.');
  final strong = RegExp(
    r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^a-zA-Z0-9]).{10,}$',
  );
  String? validatePassword(String? value) => strong.hasMatch(value ?? '')
      ? null
      : t(
          'Use at least 10 characters including upper and lower case, a number and a symbol.',
          '영문 대소문자, 숫자, 특수문자를 포함하여 10자 이상 입력해 주세요.',
        );
  String get token {
    final v = resetLink.text.trim();
    final uri = Uri.tryParse(v);
    return uri != null && uri.hasScheme
        ? (uri.queryParameters['token'] ?? '')
        : v;
  }

  /// What to tell the client when an account call fails, as the web's authErrorMessage does.
  /// The app's ApiException carries a generic sentence per status; the API's own is in details.
  String failure(ApiException e) {
    final said = e.details?['message'];
    final api = said is String ? said : '';
    if (e.statusCode == 0) {
      return t(
        'Couldn’t reach ilovelawyer. Check your connection and try again.',
        'ilovelawyer에 연결할 수 없습니다. 인터넷 연결을 확인하고 다시 시도하세요.',
      );
    }
    if (e.statusCode >= 500) {
      return t(
        'Something went wrong on our side. Try again in a moment.',
        '일시적인 오류가 발생했습니다. 잠시 후 다시 시도하세요.',
      );
    }
    switch (e.code) {
      case 'WRONG_SITE':
        return t(
          'This account belongs to another market.',
          '다른 국가에서 가입한 계정입니다.',
        );
      case 'WRONG_APP':
        return t(
          'This is a lawyer account. Sign in from the ilovelawyer lawyer app.',
          '변호사 계정입니다. ilovelawyer 변호사 앱에서 로그인하세요.',
        );
      case 'EMAIL_REGISTERED_AS_LAWYER':
        return t(
          'This email is registered as a lawyer account. Use another email, or sign in from the lawyer app.',
          '이 이메일은 변호사 계정으로 등록되어 있습니다. 다른 이메일을 사용하거나 변호사 앱에서 로그인하세요.',
        );
      case 'AGE_CONFIRMATION_REQUIRED':
        return t(
          'Confirm that you are 18 or older to create an account.',
          '계정을 만들려면 만 18세 이상임을 확인해 주세요.',
        );
    }
    if (e.statusCode == 409 && step == _Step.signup) {
      // The username is generated, so a clash is ours to retry, not theirs to fix.
      if (RegExp('username', caseSensitive: false).hasMatch(api)) {
        return t('That didn’t go through. Try again.', '처리되지 않았습니다. 다시 시도하세요.');
      }
      return t(
        'An account with this email already exists. Sign in, or use “Forgot password?” if you forgot it.',
        '이 이메일로 된 계정이 이미 있습니다. 로그인하거나, 비밀번호를 잊었다면 계정 찾기를 이용하세요.',
      );
    }
    if (e.statusCode == 400 && step == _Step.verify) {
      if (RegExp('too many', caseSensitive: false).hasMatch(api)) {
        return t(
          'Too many incorrect attempts. Request a new code.',
          '잘못 입력한 횟수가 너무 많습니다. 새 코드를 요청하세요.',
        );
      }
      if (RegExp('already verified', caseSensitive: false).hasMatch(api)) {
        return t(
          'This email is already verified. Sign in instead.',
          '이미 인증된 이메일입니다. 로그인해 주세요.',
        );
      }
      return t(
        'That code is incorrect or has expired. Check it, or ask for a new one.',
        '코드가 올바르지 않거나 만료되었습니다. 확인하거나 새 코드를 요청하세요.',
      );
    }
    return kr ? '요청을 완료하지 못했습니다. 입력한 정보를 확인하고 다시 시도해 주세요.' : e.message;
  }

  Future<void> run(Future<void> Function() op) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      await op();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          error = failure(e);
          // The code is used up after too many wrong tries: start over with a fresh one.
          final said = e.details?['message'];
          if (step == _Step.verify &&
              said is String &&
              RegExp('too many', caseSensitive: false).hasMatch(said)) {
            code.clear();
            ticker?.cancel();
            wait = 0;
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Could not complete the request. Please try again.',
            '요청을 완료하지 못했습니다. 다시 시도해 주세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Sign-up with Google. The form's ticked Terms and 18+ boxes go with the token, so a new
  /// account needs no extra step; otherwise the API's 428s ask for them: the Terms to read and
  /// agree to, then (a new KR account) the 18+ dialog.
  Future<void> google() async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
      message = null;
    });
    try {
      final failure = await continueWithGoogle(
        context,
        session: widget.session,
        tenant: widget.tenant,
        remember: true,
        ko: kr,
        acceptedTerms: terms,
        reviewTerms: agreeToTerms,
        confirmedAdult: adult,
        idToken: widget.googleIdToken,
        onPasswordUpdate: (address) {
          email.text = address;
          advance(_Step.update);
        },
      );
      if (mounted && failure != null) setState(() => error = failure);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// The Terms, read to the end: agreeing there ticks the box, as the web's Terms dialog does.
  Future<void> reviewTerms() async {
    if (busy) return;
    await agreeToTerms();
  }

  /// Shows the Terms and returns whether the client agreed; also Google's Terms step.
  Future<bool> agreeToTerms() async {
    final agreed = await widget.onTerms(context, widget.tenant);
    if (agreed && mounted) {
      setState(() {
        termsRead = true;
        terms = true;
        if (error != null) error = null;
      });
    }
    return agreed;
  }

  void advance(_Step next, {String? notice}) {
    if (!mounted) return;
    setState(() {
      step = next;
      message = notice;
      error = null;
    });
  }

  void startCooldown() {
    ticker?.cancel();
    setState(() => wait = resendCooldown.inSeconds);
    ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => wait--);
      if (wait <= 0) timer.cancel();
    });
  }

  Future<void> resend({String? notice}) async {
    if (wait > 0) return;
    await api('POST', 'send-otp', body: {'email': address});
    if (mounted) startCooldown();
    if (mounted) {
      setState(
        () => message =
            notice ??
            t('We sent a new code to $address.', '$address(으)로 새 코드를 보냈습니다.'),
      );
    }
  }

  /// "Use a different email": frees the address the abandoned sign-up holds (fire and forget,
  /// as on the web) and goes back to the form.
  void differentEmail() {
    final abandoned = address;
    unawaited(
      api(
        'POST',
        'cancel-signup',
        body: {'email': abandoned},
      ).then<void>((_) {}, onError: (Object _) {}),
    );
    ticker?.cancel();
    code.clear();
    setState(() {
      wait = 0;
      fromSignup = false;
    });
    advance(_Step.signup);
  }

  Future<void> submit() async {
    final formOk = form.currentState?.validate() ?? false;
    // The code boxes are not a form field, so they are checked here.
    if (step == _Step.verify &&
        !RegExp(r'^\d{6}$').hasMatch(code.text.trim())) {
      setState(
        () => error = t('Enter the six-digit code.', '6자리 코드를 입력해 주세요.'),
      );
      return;
    }
    if (!formOk) return;
    if (step == _Step.signup) {
      final missing = !terms
          ? t('You must agree to the Terms of Service.', '이용약관에 동의해야 합니다.')
          : !adult
          ? t(
              'Confirm that you are 18 or older to create an account.',
              '계정을 만들려면 만 18세 이상임을 확인해 주세요.',
            )
          : null;
      if (missing != null) {
        setState(() => error = missing);
        return;
      }
    }
    await run(() async {
      switch (step) {
        case _Step.signup:
          final base = name.text
              .trim()
              .toLowerCase()
              .replaceAll(RegExp('[^a-z0-9]+'), '.')
              .replaceAll(RegExp(r'^\.+|\.+$'), '');
          await api(
            'POST',
            'signup',
            body: {
              'name': name.text.trim(),
              'username':
                  '${base.isEmpty ? 'user' : base}.${Random.secure().nextInt(0x7fffffff)}',
              'email': address,
              'password': password.text,
              // Sent only after the Terms were read and agreed and the 18+ box ticked (above).
              'acceptedTerms': true,
              'confirmedAdult': true,
            },
          );
          if (!mounted) return;
          password.clear();
          fromSignup = true;
          advance(_Step.verify);
          await resend(
            notice: t(
              'We sent a six-digit code to $address.',
              '$address(으)로 6자리 코드를 보냈습니다.',
            ),
          );
          break;
        case _Step.verify:
          // Signs in: the app then moves on to step 2 (OnboardingPrivacyPage).
          await widget.session.verifyEmail(
            tenant: widget.tenant,
            email: address,
            code: code.text.trim(),
            remember: fromSignup || remember,
          );
          break;
        case _Step.forgot:
          await api('POST', 'forgot-password', body: {'email': address});
          advance(_Step.sent);
          break;
        case _Step.sent:
          break;
        case _Step.reset:
          final value = token;
          final response = await api(
            'GET',
            Uri(
              path: 'reset-password/validate',
              queryParameters: {'token': value},
            ).toString(),
          );
          if (response is! Map || response['valid'] != true) {
            if (mounted) {
              setState(
                () => error = t(
                  'This reset link has expired or is invalid. Request a new email.',
                  '링크가 만료되었거나 유효하지 않습니다. 새 메일을 요청해 주세요.',
                ),
              );
            }
            return;
          }
          await api(
            'POST',
            'reset-password',
            body: {'token': value, 'password': password.text},
          );
          if (!mounted) return;
          password.clear();
          resetLink.clear();
          advance(
            _Step.done,
            notice: t(
              'Your password has been changed. Sign in with your new password.',
              '비밀번호가 변경되었습니다. 새 비밀번호로 로그인해 주세요.',
            ),
          );
          break;
        case _Step.update:
          await api(
            'POST',
            'update-required-password',
            body: {
              'email': address,
              'currentPassword': current.text,
              'newPassword': password.text,
              'remember': false,
            },
          );
          if (!mounted) return;
          current.clear();
          password.clear();
          advance(
            _Step.done,
            notice: t(
              'Your password has been changed. Sign in with your new password.',
              '비밀번호가 변경되었습니다. 새 비밀번호로 로그인해 주세요.',
            ),
          );
          break;
        case _Step.done:
          break;
      }
    });
  }

  String get title => switch (step) {
    _Step.signup => t('Create your account', '회원가입'),
    _Step.verify => t('Check your email', '이메일을 확인하세요'),
    _Step.forgot => t('Forgot your password?', '비밀번호를 잊으셨나요?'),
    _Step.sent => t('Check your email', '이메일을 확인하세요'),
    _Step.reset => t('Reset your password', '비밀번호 재설정'),
    _Step.update => t('Update your password', '비밀번호 변경'),
    _Step.done => t('Sign in', '로그인'),
  };

  String? get eyebrow => switch (step) {
    _Step.signup => t('Free to start', '무료로 시작하기'),
    _Step.verify => t('Almost done', '거의 다 됐어요'),
    _Step.forgot ||
    _Step.sent ||
    _Step.reset => t('Reset password', '비밀번호 재설정'),
    _Step.update => t('Security', '보안'),
    _Step.done => null,
  };
  String? get subtitle => switch (step) {
    _Step.signup => t(
      'Keep your story, dates and documents in one private case folder.',
      '사건 이야기, 날짜, 서류를 비공개 사건 폴더에 모아 두세요.',
    ),
    _Step.verify when validateEmail(address) == null => t(
      'Enter the six-digit code sent to $address.',
      '$address(으)로 보낸 6자리 코드를 입력해 주세요.',
    ),
    _Step.verify => t(
      'Enter the six-digit code we sent to your email.',
      '이메일로 보낸 6자리 코드를 입력해 주세요.',
    ),
    _Step.forgot => t(
      'Enter the email you signed up with. We’ll send a link to set a new one.',
      '가입한 이메일을 입력하세요. 새 비밀번호를 설정할 수 있는 링크를 보내드립니다.',
    ),
    _ => null,
  };
  String get passwordRule => t(
    'At least 10 characters, with upper and lower case letters, a number and a symbol.',
    '영문 대소문자, 숫자, 특수문자를 포함하여 10자 이상',
  );
  Widget field(
    TextEditingController c,
    String label, {
    bool secret = false,
    String? Function(String?)? validate,
    TextInputType? keyboard,
    int? limit,
    String? hint,
    Iterable<String>? autofill,
    bool strength = false,
    bool live = false,
  }) => Padding(
    padding: EdgeInsets.only(bottom: strength ? 10 : 14),
    child: TextFormField(
      key: ValueKey(c),
      controller: c,
      enabled: !busy,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: !secret,
      keyboardType: keyboard,
      maxLength: limit,
      autofillHints: autofill,
      onChanged: strength || live ? (_) => setState(() {}) : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
      validator: validate,
    ),
  );
  Widget check(
    bool value,
    ValueChanged<bool> onChanged,
    String text, {
    String? hint,
    Key? key,
  }) => CheckboxListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: busy ? null : (v) => onChanged(v ?? false),
    title: Text(text, style: const TextStyle(fontSize: 14.5)),
    subtitle: hint == null
        ? null
        : Text(hint, style: const TextStyle(fontSize: 12.5)),
  );

  /// "Check your email": the reset link is on its way. The link itself is still pasted in the
  /// next step until the app opens reset links directly.
  Widget sentView(Brand b) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: b.success.withValues(alpha: .14),
          ),
          child: Icon(Icons.check, color: b.success),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        t(
          'If $address has an account, a reset link is on its way. It works for 1 hour.',
          '$address 계정이 있다면 재설정 링크를 보냈습니다. 링크는 1시간 동안 유효합니다.',
        ),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, height: 1.5, color: b.muted),
      ),
      const SizedBox(height: 20),
      FilledButton(
        key: const ValueKey('paste-reset-link'),
        onPressed: busy ? null : () => advance(_Step.reset),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        child: Text(t('I have the link', '링크를 받았어요')),
      ),
      TextButton(
        key: const ValueKey('send-reset-again'),
        onPressed: busy
            ? null
            : () => run(() async {
                await api('POST', 'forgot-password', body: {'email': address});
                if (mounted) {
                  setState(
                    () => message = t(
                      'We sent it again to $address.',
                      '$address(으)로 다시 보냈습니다.',
                    ),
                  );
                }
              }),
        child: Text(t('Didn’t get it? Send again', '못 받으셨나요? 다시 보내기')),
      ),
    ],
  );

  Widget errorText(Brand b) => error == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(error!, style: TextStyle(color: b.danger)),
          ),
        );

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final newPassword = [
      _Step.signup,
      _Step.update,
      _Step.reset,
    ].contains(step);
    return Form(
      key: form,
      child: AuthFrame(
        leading: Navigator.canPop(context)
            ? RoundBack(
                onPressed: busy ? null : () => Navigator.maybePop(context),
              )
            : null,
        trailing: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: b.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.public, size: 15, color: b.text),
              const SizedBox(width: 7),
              Text(
                widget.tenant,
                semanticsLabel: 'ilovelawyer ${widget.tenant}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1,
                  color: b.text,
                ),
              ),
            ],
          ),
        ),
        // Step 2 of 2 is the privacy step after sign-in (OnboardingPrivacyPage).
        progress: switch (step) {
          _Step.signup || _Step.verify => (1, 2),
          _ => null,
        },
        eyebrow: eyebrow,
        title: title,
        subtitle: subtitle,
        footer: (step == _Step.forgot || step == _Step.sent)
            ? Center(
                child: TextButton(
                  key: const ValueKey('back-to-login'),
                  onPressed: busy ? null : widget.onSignIn,
                  child: Text(t('Back to log in', '로그인으로 돌아가기')),
                ),
              )
            : step == _Step.signup
            ? Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    t('Already have an account?', '이미 계정이 있나요?'),
                    style: TextStyle(fontSize: 14, color: b.muted),
                  ),
                  TextButton(
                    onPressed: busy ? null : widget.onSignIn,
                    child: Text(
                      t('Sign in', '로그인'),
                      style: TextStyle(
                        color: b.text,
                        decoration: TextDecoration.underline,
                        decorationColor: b.accent,
                      ),
                    ),
                  ),
                ],
              )
            : null,
        children: [
          if (message != null)
            Semantics(
              liveRegion: true,
              child: Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: b.accent.withValues(alpha: .45)),
                  color: b.accent.withValues(alpha: .06),
                ),
                child: Text(
                  message!,
                  semanticsLabel: message,
                  style: TextStyle(fontSize: 14, height: 1.45, color: b.text),
                ),
              ),
            ),
          ...[
            if (step == _Step.signup)
              field(
                name,
                t('Full name', '이름'),
                limit: 120,
                hint: t('Your full name', '이름'),
                autofill: const [AutofillHints.name],
                validate: (v) => (v ?? '').trim().isEmpty
                    ? t('Enter your name.', '이름을 입력해 주세요.')
                    : null,
              ),
            if (step == _Step.signup ||
                step == _Step.forgot ||
                step == _Step.update ||
                (step == _Step.verify && validateEmail(address) != null))
              field(
                email,
                t('Email address', '이메일 주소'),
                hint: 'you@example.com',
                autofill: const [AutofillHints.email],
                validate: validateEmail,
                keyboard: TextInputType.emailAddress,
              ),
            if (step == _Step.verify)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: CodeBoxes(
                  controller: code,
                  enabled: !busy,
                  hasError: error != null,
                  autofocus: true,
                  onChanged: (_) => setState(() => error = null),
                ),
              ),
            if (step == _Step.reset)
              field(
                resetLink,
                t('Reset link from your email', '이메일의 재설정 링크'),
                validate: (_) => token.isEmpty
                    ? t('Paste the reset link.', '재설정 링크를 붙여넣어 주세요.')
                    : null,
              ),
            if (step == _Step.update)
              PasswordField(
                controller: current,
                label: t('Current password', '현재 비밀번호'),
                ko: kr,
                enabled: !busy,
                validator: (v) => (v ?? '').isEmpty
                    ? t('Enter your current password.', '현재 비밀번호를 입력해 주세요.')
                    : null,
              ),
            const SizedBox(height: 14),
            if (newPassword)
              PasswordField(
                controller: password,
                label: step == _Step.signup
                    ? t('Create a password', '비밀번호 만들기')
                    : t('New password', '새 비밀번호'),
                hint: t('At least 10 characters', '10자 이상'),
                ko: kr,
                enabled: !busy,
                rules: PasswordRule.standard(ko: kr),
                autofillHints: const [AutofillHints.newPassword],
                validator: validatePassword,
              ),
            if (newPassword) const SizedBox(height: 14),
            if (step == _Step.signup) ...[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: busy ? null : reviewTerms,
                  icon: const Icon(Icons.north_east, size: 16),
                  iconAlignment: IconAlignment.end,
                  label: Text(t('Read the Terms of Service', '이용약관 보기')),
                ),
              ),
              // Ticked by agreeing at the end of the Terms; until they're read, it opens them.
              check(
                terms,
                (v) => termsRead ? setState(() => terms = v) : reviewTerms(),
                t('I agree to the Terms of Service.', '이용약관에 동의합니다.'),
                hint: termsRead
                    ? null
                    : t(
                        'Please read the Terms of Service before agreeing.',
                        '동의하기 전에 이용약관을 읽어 주세요.',
                      ),
                key: const ValueKey('terms-check'),
              ),
              // Asked on every market, never ticked for the client.
              check(
                adult,
                (v) => setState(() => adult = v),
                t(
                  'I confirm that I am 18 years of age or older.',
                  '본인은 만 18세 이상임을 확인합니다.',
                ),
                key: const ValueKey('adult-check'),
              ),
              if (kr)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: b.muted,
                      ),
                      children: [
                        const TextSpan(text: '사건 자료는 해외에서 저장될 수 있습니다. '),
                        TextSpan(
                          text: '개인정보처리방침',
                          style: TextStyle(
                            color: b.text,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: widget.onPrivacy == null
                              ? null
                              : privacyTap,
                        ),
                        const TextSpan(text: '에서 저장 및 이전 정보를 확인하세요.'),
                      ],
                    ),
                  ),
                ),
            ],
            if (step == _Step.sent) sentView(b),
            errorText(b),
            const SizedBox(height: 14),
            if (step != _Step.sent)
              FilledButton(
                onPressed: busy
                    ? null
                    : step == _Step.done
                    ? widget.onSignIn
                    : submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                ),
                child: Text(
                  busy
                      ? t('Please wait…', '처리 중…')
                      : switch (step) {
                          _Step.verify => t('Verify', '인증하기'),
                          _Step.forgot => t('Send reset link', '재설정 링크 보내기'),
                          _Step.signup => t('Create account', '회원가입'),
                          _ => title,
                        },
                ),
              ),
            if (step == _Step.verify) ...[
              TextButton(
                key: const ValueKey('resend-code'),
                onPressed: busy || wait > 0
                    ? null
                    : () {
                        if (validateEmail(address) != null) {
                          setState(
                            () => error = t(
                              'Enter a valid email address.',
                              '이메일 주소를 확인해 주세요.',
                            ),
                          );
                          return;
                        }
                        run(resend);
                      },
                child: Text(
                  wait > 0
                      ? t(
                          'Send a new code in ${formatCountdown(wait)}',
                          '${formatCountdown(wait)} 후 새 코드 보내기',
                        )
                      : t('Send a new code', '새 코드 보내기'),
                ),
              ),
              TextButton(
                key: const ValueKey('leave-verify'),
                onPressed: busy
                    ? null
                    : fromSignup
                    ? differentEmail
                    : widget.onSignIn,
                child: Text(
                  fromSignup
                      ? t('Use a different email', '다른 이메일 사용')
                      : t('Back to sign in', '로그인으로 돌아가기'),
                ),
              ),
            ],
            if (step == _Step.signup && !kIsWeb)
              GoogleAuthSection(
                ko: kr,
                onPressed: busy ? null : google,
                onTerms: busy ? null : reviewTerms,
              ),
            if (step == _Step.signup) ...[
              const SizedBox(height: 8),
              PrivatePill(ko: kr, onLearnMore: widget.onPrivacy),
            ],
            if (step == _Step.signup)
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        fromSignup = false;
                        advance(_Step.verify);
                      },
                child: Text(
                  t(
                    'Already registered? Verify your email',
                    '이미 가입하셨나요? 이메일 인증하기',
                  ),
                ),
              ),
            if (step == _Step.reset)
              TextButton(
                onPressed: busy ? null : () => advance(_Step.forgot),
                child: Text(t('Request another reset email', '재설정 메일 다시 요청하기')),
              ),
          ],
        ],
      ),
    );
  }
}
