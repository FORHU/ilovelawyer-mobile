import '../../design_system/theme.dart';
import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import 'google_auth.dart';
import 'session_controller.dart';

enum _Step { signup, verify, forgot, reset, update, done }

/// The API sends a new email code only once the last has expired (3 minutes), so Resend waits too.
const resendCooldown = Duration(minutes: 3);

/// A countdown as m:ss ("2:59").
String formatCountdown(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

class AccountFlowPage extends StatefulWidget {
  const AccountFlowPage({
    super.key,
    required this.session,
    required this.tenant,
    required this.path,
    required this.onTerms,
    required this.onSignIn,
    this.googleIdToken,
  });
  final SessionController session;
  final String tenant;
  final Uri path;
  final Future<void> Function(BuildContext, String) onTerms;
  final VoidCallback onSignIn;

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
  bool busy = false, terms = false, adult = false;
  String? error, message;

  /// Seconds before another code can be asked for.
  int wait = 0;
  Timer? ticker;
  bool get kr => widget.tenant == 'KR';
  String t(String en, String ko) => kr ? ko : en;
  String get address => email.text.trim().toLowerCase();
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
  }

  @override
  void dispose() {
    ticker?.cancel();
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
        setState(
          () => error = switch (e.code) {
            'EMAIL_ALREADY_EXISTS' || 'EMAIL_IN_USE' => t(
              'This email is already registered. Sign in, or verify your email.',
              '이미 가입된 이메일입니다. 로그인하거나 이메일을 인증해 주세요.',
            ),
            'WRONG_SITE' => t(
              'This account belongs to another market.',
              '다른 국가에서 가입한 계정입니다.',
            ),
            _ =>
              kr
                  ? t(
                      'Request failed.',
                      '요청을 완료하지 못했습니다. 입력한 정보를 확인하고 다시 시도해 주세요.',
                    )
                  : e.message,
          },
        );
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

  /// Sign-up with Google. A ticked 18+ box goes with the token, so a new KR account needs no
  /// extra step; otherwise the API's 428 asks for it in a dialog.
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
        confirmedAdult: kr && adult,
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

  Future<void> resend() async {
    if (wait > 0) return;
    await api('POST', 'send-otp', body: {'email': address});
    if (mounted) startCooldown();
    if (mounted) {
      setState(
        () => message = t(
          'Check your email for the six-digit code.',
          '이메일로 전송한 6자리 코드를 확인해 주세요.',
        ),
      );
    }
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false)) return;
    if (step == _Step.signup && (!terms || (kr && !adult))) {
      setState(
        () => error = t(
          'Review and confirm the required choices.',
          '필수 항목을 확인해 주세요.',
        ),
      );
      return;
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
              'acceptedTerms': true,
              if (kr) 'confirmedAdult': true,
            },
          );
          if (!mounted) return;
          password.clear();
          advance(_Step.verify);
          await resend();
          break;
        case _Step.verify:
          await api(
            'POST',
            'verify-otp',
            body: {'email': address, 'code': code.text.trim()},
          );
          advance(
            _Step.done,
            notice: t(
              'Your email is verified. You can now sign in.',
              '이메일이 인증되었습니다. 이제 로그인할 수 있습니다.',
            ),
          );
          break;
        case _Step.forgot:
          await api('POST', 'forgot-password', body: {'email': address});
          advance(
            _Step.reset,
            notice: t(
              'If the account exists, a reset email is on its way. Paste the one-time code from that email below.',
              '가입한 이메일이라면 비밀번호 재설정 메일을 보내드립니다. 메일의 일회용 코드를 아래에 붙여넣어 주세요.',
            ),
          );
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
    _Step.signup => t('Create an account', '회원가입'),
    _Step.verify => t('Verify your email', '이메일 인증'),
    _Step.forgot => t('Recover your account', '계정 찾기'),
    _Step.reset => t('Reset your password', '비밀번호 재설정'),
    _Step.update => t('Update your password', '비밀번호 변경'),
    _Step.done => t('Sign in', '로그인'),
  };

  String? get eyebrow => switch (step) {
    _Step.signup => t('Free to start', '무료로 시작하기'),
    _Step.verify => t('Almost done', '거의 다 됐어요'),
    _Step.forgot || _Step.reset => t('Account recovery', '계정 찾기'),
    _Step.update => t('Security', '보안'),
    _Step.done => null,
  };
  String? get subtitle => switch (step) {
    _Step.signup => t(
      'Keep your story, dates and documents in one private case folder.',
      '사건 이야기, 날짜, 서류를 비공개 사건 폴더에 모아 두세요.',
    ),
    _Step.verify => t(
      'Enter the six-digit code we sent to your email.',
      '이메일로 보낸 6자리 코드를 입력해 주세요.',
    ),
    _Step.forgot => t(
      'We’ll email you a code to reset your password.',
      '비밀번호를 재설정할 수 있는 코드를 이메일로 보내드립니다.',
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
      onChanged: strength ? (_) => setState(() {}) : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
      validator: validate,
    ),
  );
  Widget check(bool value, ValueChanged<bool> onChanged, String text) =>
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: busy ? null : (v) => onChanged(v ?? false),
        title: Text(text, style: const TextStyle(fontSize: 14.5)),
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
        progress: switch (step) {
          _Step.signup => (1, 2),
          _Step.verify => (2, 2),
          _ => null,
        },
        eyebrow: eyebrow,
        title: title,
        subtitle: subtitle,
        footer: step == _Step.signup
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
          if ([
            _Step.signup,
            _Step.verify,
            _Step.forgot,
            _Step.update,
          ].contains(step))
            field(
              email,
              t('Email address', '이메일 주소'),
              hint: 'you@example.com',
              autofill: const [AutofillHints.email],
              validate: validateEmail,
              keyboard: TextInputType.emailAddress,
            ),
          if (step == _Step.verify)
            field(
              code,
              t('Six-digit code', '6자리 인증 코드'),
              keyboard: TextInputType.number,
              autofill: const [AutofillHints.oneTimeCode],
              validate: (v) => RegExp(r'^\d{6}$').hasMatch(v?.trim() ?? '')
                  ? null
                  : t('Enter the six-digit code.', '6자리 코드를 입력해 주세요.'),
            ),
          if (step == _Step.reset)
            field(
              resetLink,
              t('Reset code or link from your email', '이메일의 재설정 코드 또는 링크'),
              validate: (_) => token.isEmpty
                  ? t('Paste the reset link.', '재설정 링크를 붙여넣어 주세요.')
                  : null,
            ),
          if (step == _Step.update)
            field(
              current,
              t('Current password', '현재 비밀번호'),
              secret: true,
              validate: (v) => (v ?? '').isEmpty
                  ? t('Enter your current password.', '현재 비밀번호를 입력해 주세요.')
                  : null,
            ),
          if (newPassword) ...[
            field(
              password,
              step == _Step.signup
                  ? t('Password', '비밀번호')
                  : t('New password', '새 비밀번호'),
              secret: true,
              hint: t('Create a password', '비밀번호 만들기'),
              autofill: const [AutofillHints.newPassword],
              validate: validatePassword,
              strength: true,
            ),
            PasswordStrength(value: password.text, rule: passwordRule),
          ],
          if (step == _Step.signup) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: busy
                    ? null
                    : () => widget.onTerms(context, widget.tenant),
                icon: const Icon(Icons.north_east, size: 16),
                iconAlignment: IconAlignment.end,
                label: Text(t('Read the Terms of Service', '이용약관 보기')),
              ),
            ),
            check(
              terms,
              (v) => setState(() => terms = v),
              t('I agree to the Terms of Service.', '이용약관에 동의합니다.'),
            ),
            if (kr)
              check(adult, (v) => setState(() => adult = v), '만 18세 이상입니다.'),
          ],
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(error!, style: TextStyle(color: b.danger)),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy
                ? null
                : step == _Step.done
                ? widget.onSignIn
                : submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: step == _Step.signup ? b.inverse : null,
              foregroundColor: step == _Step.signup ? b.onInverse : null,
            ),
            child: Text(
              busy
                  ? t('Please wait…', '처리 중…')
                  : switch (step) {
                      _Step.verify => t('Verify email', '인증하기'),
                      _Step.forgot => t('Send reset email', '재설정 메일 보내기'),
                      _Step.signup => t('Create account', '회원가입'),
                      _ => title,
                    },
            ),
          ),
          if (step == _Step.verify)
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
                        'Resend in ${formatCountdown(wait)}',
                        '${formatCountdown(wait)} 후 다시 보내기',
                      )
                    : t('Resend code', '인증 코드 다시 보내기'),
              ),
            ),
          if (step == _Step.signup && !kIsWeb)
            GoogleAuthSection(
              ko: kr,
              onPressed: busy ? null : google,
              onTerms: busy
                  ? null
                  : () => widget.onTerms(context, widget.tenant),
            ),
          if (step == _Step.signup)
            TextButton(
              onPressed: busy ? null : () => advance(_Step.verify),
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
      ),
    );
  }
}
