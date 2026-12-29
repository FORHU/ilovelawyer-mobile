import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../design_system/auth_frame.dart';
import '../../design_system/code_boxes.dart';
import '../../design_system/theme.dart';
import 'session_controller.dart';
import 'signup_controller.dart' show openEmailApp;

// "Email me a sign-in code instead" (B3): the API emails a six-digit code to an account that can
// sign in here, and the code signs in as a password does. POST /auth/native/sign-in-code always
// answers the same way, so the page never says whether the email has an account.

/// The API sends at most one code a minute to an address.
const signInCodeResend = Duration(seconds: 60);

class SignInCodePage extends StatefulWidget {
  const SignInCodePage({
    super.key,
    required this.session,
    required this.tenant,
    required this.email,
    required this.remember,
  });
  final SessionController session;
  final String tenant, email;

  /// "Keep me logged in" from the log-in page.
  final bool remember;

  @override
  State<SignInCodePage> createState() => _SignInCodePageState();
}

class _SignInCodePageState extends State<SignInCodePage> {
  final code = TextEditingController();
  bool busy = false, sending = false;
  String? error, notice;
  int wait = 0;
  Timer? ticker;

  bool get ko => widget.tenant == 'KR';
  String t(String en, String kr) => ko ? kr : en;
  String get address => widget.email.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    unawaited(send(first: true));
  }

  @override
  void dispose() {
    ticker?.cancel();
    code.dispose();
    super.dispose();
  }

  void startCooldown() {
    ticker?.cancel();
    setState(() => wait = signInCodeResend.inSeconds);
    ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => wait--);
      if (wait <= 0) timer.cancel();
    });
  }

  /// Asks for a code. The answer is the same whether or not the email has an account.
  Future<void> send({bool first = false}) async {
    if (sending || wait > 0) return;
    setState(() {
      sending = true;
      error = null;
    });
    try {
      await widget.session.accountRequest(
        widget.tenant,
        'POST',
        '/auth/native/sign-in-code',
        body: {'email': address},
      );
      if (!mounted) return;
      startCooldown();
      if (!first) {
        setState(
          () => notice = t(
            'If $address can sign in here, a new code is on its way.',
            '$address(으)로 로그인할 수 있다면 새 코드를 보냈습니다.',
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Couldn’t send a code. Check your connection and try again.',
            '코드를 보내지 못했습니다. 연결을 확인하고 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  /// Checks the six digits; signing in moves the app on by itself.
  Future<void> submit() async {
    final digits = code.text.trim();
    if (busy || digits.length != 6) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      await widget.session.signInWithCode(
        tenant: widget.tenant,
        email: address,
        code: digits,
        remember: widget.remember,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      code.clear();
      setState(
        () => error = switch (e.code) {
          'SIGN_IN_CODE_INVALID' => t(
            'That code didn’t work. Check it, or send a new one.',
            '코드가 맞지 않습니다. 확인하거나 새 코드를 받으세요.',
          ),
          'SIGN_IN_CODE_LOCKED' => t(
            'Too many wrong tries. Send a new code.',
            '잘못 입력한 횟수가 너무 많습니다. 새 코드를 받으세요.',
          ),
          _ => e.message,
        },
      );
    } catch (_) {
      if (mounted) {
        code.clear();
        setState(
          () => error = t(
            'Couldn’t sign in. Check your connection and try again.',
            '로그인하지 못했습니다. 연결을 확인하고 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return PopScope(
      canPop: !busy,
      child: AuthFrame(
        leading: RoundBack(
          onPressed: busy ? null : () => Navigator.maybePop(context),
        ),
        eyebrow: t('Log in', '로그인'),
        title: t('Check your email', '이메일을 확인하세요'),
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: b.accentSoft,
              ),
              child: Icon(Icons.mark_email_unread_outlined, color: b.accent),
            ),
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 15, height: 1.5, color: b.muted),
              children: ko
                  ? [
                      TextSpan(
                        text: address,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: b.text,
                        ),
                      ),
                      const TextSpan(
                        text:
                            '(으)로 로그인할 수 있다면 6자리 코드를 보냈습니다. 코드는 10분 동안 유효합니다.',
                      ),
                    ]
                  : [
                      const TextSpan(text: 'If '),
                      TextSpan(
                        text: address,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: b.text,
                        ),
                      ),
                      const TextSpan(
                        text:
                            ' can sign in here, we sent it a six-digit code. It works for 10 minutes.',
                      ),
                    ],
            ),
            textAlign: TextAlign.center,
          ),
          if (!kIsWeb)
            Center(
              child: TextButton.icon(
                key: const ValueKey('code-open-email-app'),
                onPressed: openEmailApp,
                style: TextButton.styleFrom(foregroundColor: b.accent),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(t('Open email app', '메일 앱 열기')),
              ),
            ),
          const SizedBox(height: 14),
          CodeBoxes(
            key: const ValueKey('sign-in-code-boxes'),
            controller: code,
            enabled: !busy,
            hasError: error != null,
            autofocus: true,
            onChanged: (_) {
              if (error != null) setState(() => error = null);
            },
            // Six digits in: it checks by itself.
            onCompleted: (_) => submit(),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                key: const ValueKey('sign-in-code-error'),
                textAlign: TextAlign.center,
                style: TextStyle(color: b.danger),
              ),
            ),
          if (notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                notice!,
                textAlign: TextAlign.center,
                style: TextStyle(color: b.text),
              ),
            ),
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('sign-in-code-submit'),
            onPressed: busy ? null : submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            child: Text(busy ? t('Signing in…', '로그인 중…') : t('Log in', '로그인')),
          ),
          const SizedBox(height: 6),
          Center(
            child: TextButton(
              key: const ValueKey('sign-in-code-resend'),
              onPressed: busy || sending || wait > 0 ? null : () => send(),
              child: Text(
                wait > 0
                    ? t('Send again in ${wait}s', '$wait초 후 다시 보내기')
                    : t('Didn’t get it? Send again', '못 받으셨나요? 다시 보내기'),
              ),
            ),
          ),
          Center(
            child: TextButton(
              key: const ValueKey('sign-in-code-password'),
              onPressed: busy ? null : () => Navigator.maybePop(context),
              child: Text(t('Use my password instead', '비밀번호로 로그인')),
            ),
          ),
        ],
      ),
    );
  }
}
