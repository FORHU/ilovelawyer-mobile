import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../design_system/theme.dart';
import 'session_controller.dart';

/// The native Google SDK, shared by Google sign-in and the Gmail connection: it may be
/// initialized only once per app run.
class NativeGoogle {
  static const serverClientId = String.fromEnvironment(
    'MOBILE_GOOGLE_SERVER_CLIENT_ID',
  );
  static const iosClientId = String.fromEnvironment(
    'MOBILE_GOOGLE_IOS_CLIENT_ID',
  );
  static Future<void>? _ready;

  /// Whether this build carries the OAuth clients the SDK needs on this platform.
  static bool get configured =>
      !kIsWeb &&
      serverClientId.isNotEmpty &&
      (defaultTargetPlatform != TargetPlatform.iOS || iosClientId.isNotEmpty);

  static Future<GoogleSignIn> ready() async {
    final google = GoogleSignIn.instance;
    try {
      await (_ready ??= google.initialize(
        serverClientId: serverClientId,
        clientId: iosClientId.isEmpty ? null : iosClientId,
      ));
    } catch (_) {
      _ready = null;
      rethrow;
    }
    return google;
  }

  /// An ID token for the API's native Google routes (its audience is [serverClientId]), or
  /// null when the client closed Google's account chooser.
  static Future<String?> idToken() async {
    if (!configured) throw const GoogleUnavailable();
    final google = await ready();
    if (!google.supportsAuthenticate()) throw const GoogleUnavailable();
    try {
      final account = await google.authenticate();
      final token = account.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw StateError('No Google ID token');
      }
      return token;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
  }
}

/// This build or platform can't use native Google sign-in.
class GoogleUnavailable implements Exception {
  const GoogleUnavailable();
}

typedef GoogleIdTokenSource = Future<String?> Function();

/// Google sign-in and sign-up on one market, with the API's extra steps: an existing password
/// account is connected after the client enters its password (GOOGLE_LINK_REQUIRED), a new
/// account agrees to the Terms through [reviewTerms] unless [acceptedTerms] says it already did
/// (TERMS_ACCEPTANCE_REQUIRED), and a new KR account confirms 18+ (AGE_CONFIRMATION_REQUIRED),
/// each retried with the same token.
///
/// Returns the text to show the client, or null when they are signed in or stopped.
Future<String?> continueWithGoogle(
  BuildContext context, {
  required SessionController session,
  required String tenant,
  required bool remember,
  required bool ko,
  bool acceptedTerms = false,
  Future<bool> Function()? reviewTerms,
  bool confirmedAdult = false,
  GoogleIdTokenSource? idToken,
  void Function(String email)? onPasswordUpdate,
}) async {
  String tr(String en, String kr) => ko ? kr : en;
  final String? token;
  try {
    token = await (idToken ?? NativeGoogle.idToken)();
  } on GoogleUnavailable {
    return tr(
      'Google sign-in isn’t available in this version of the app.',
      '이 버전의 앱에서는 Google 로그인을 사용할 수 없습니다.',
    );
  } catch (e) {
    // The SDK's reason (for example a missing Android OAuth client) for whoever runs the build.
    debugPrint('Google sign-in failed: $e');
    return tr(
      'Couldn’t connect to Google. Try again.',
      'Google에 연결하지 못했습니다. 다시 시도하세요.',
    );
  }
  if (token == null) return null;
  var adult = confirmedAdult, terms = acceptedTerms;
  while (true) {
    try {
      await session.signInWithGoogle(
        tenant: tenant,
        idToken: token,
        remember: remember,
        acceptedTerms: terms,
        confirmedAdult: adult,
      );
      return null;
    } on ApiException catch (e) {
      if (!context.mounted) return null;
      if (e.statusCode == 428 &&
          e.code == 'TERMS_ACCEPTANCE_REQUIRED' &&
          !terms) {
        if (reviewTerms == null) {
          return tr(
            'Agree to the Terms of Service to create an account.',
            '계정을 만들려면 이용약관에 동의해 주세요.',
          );
        }
        // Closing the Terms without agreeing stops here, with nothing created.
        if (await reviewTerms() != true || !context.mounted) return null;
        terms = true;
        continue;
      }
      if (e.statusCode == 428 &&
          e.code == 'AGE_CONFIRMATION_REQUIRED' &&
          !adult) {
        if (await confirmGoogleAge(context, ko: ko) != true) return null;
        adult = true;
        continue;
      }
      final email = e.details?['email'];
      if (e.code == 'GOOGLE_LINK_REQUIRED' && email is String) {
        final linked = await showDialog<_LinkOutcome>(
          context: context,
          barrierDismissible: false,
          builder: (_) => GoogleLinkDialog(
            email: email,
            ko: ko,
            link: (password) => session.linkGoogle(
              tenant: tenant,
              idToken: token!,
              password: password,
              remember: remember,
            ),
          ),
        );
        if (linked == _LinkOutcome.updatePassword) {
          onPasswordUpdate?.call(email);
        }
        return null;
      }
      return googleFailure(e, ko: ko);
    } catch (_) {
      return tr(
        'Could not complete the request. Please try again.',
        '요청을 완료하지 못했습니다. 다시 시도해 주세요.',
      );
    }
  }
}

/// The client-facing text for a refused Google sign-in or link.
String googleFailure(ApiException e, {required bool ko}) {
  String tr(String en, String kr) => ko ? kr : en;
  return switch ((e.statusCode, e.code)) {
    (_, 'GOOGLE_ACCOUNT_MISMATCH') => tr(
      'This email is already connected to a different Google account.',
      '이 이메일은 이미 다른 Google 계정에 연결되어 있습니다.',
    ),
    (_, 'WRONG_SITE') => tr(
      'This account belongs to another market.',
      '다른 국가에서 가입한 계정입니다.',
    ),
    (_, 'WRONG_APP') => tr(
      'This account can’t sign in to the client app.',
      '이 계정은 의뢰인 앱에서 로그인할 수 없습니다.',
    ),
    (409, _) => tr(
      'This email is already registered with a different sign-in method.',
      '이미 다른 방법으로 가입된 이메일입니다.',
    ),
    (401, _) => tr(
      'Google sign-in could not be verified. Try again.',
      'Google 로그인을 확인하지 못했습니다. 다시 시도해 주세요.',
    ),
    (403, _) => tr('Verify your email to sign in.', '로그인하려면 이메일을 인증해 주세요.'),
    (429, _) => tr(
      'Too many attempts. Try again later.',
      '시도 횟수가 너무 많습니다. 잠시 후 다시 시도해 주세요.',
    ),
    _ => ko ? '요청을 완료하지 못했습니다. 다시 시도해 주세요.' : e.message,
  };
}

/// Google's AGE_CONFIRMATION_REQUIRED step: a new KR account that came from a Google button
/// with no 18+ box beside it. Continue stays off until the box is ticked.
Future<bool?> confirmGoogleAge(BuildContext context, {required bool ko}) {
  String tr(String en, String kr) => ko ? kr : en;
  var checked = false;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(tr('One more step', '한 단계만 더 남았습니다')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Confirm your age to finish creating your account.',
                '계정 만들기를 마치려면 나이를 확인해 주세요.',
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: checked,
              onChanged: (v) => setState(() => checked = v ?? false),
              title: Text(
                tr(
                  'I confirm that I am 18 years of age or older.',
                  '본인은 만 18세 이상임을 확인합니다.',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: checked ? () => Navigator.pop(context, true) : null,
            child: Text(tr('Continue', '계속')),
          ),
        ],
      ),
    ),
  );
}

enum _LinkOutcome { linked, updatePassword }

/// The GOOGLE_LINK_REQUIRED step: the existing password account's password connects Google
/// to it and signs in. A wrong password keeps the dialog open.
class GoogleLinkDialog extends StatefulWidget {
  const GoogleLinkDialog({
    super.key,
    required this.email,
    required this.ko,
    required this.link,
  });
  final String email;
  final bool ko;
  final Future<void> Function(String password) link;
  @override
  State<GoogleLinkDialog> createState() => _GoogleLinkDialogState();
}

class _GoogleLinkDialogState extends State<GoogleLinkDialog> {
  final password = TextEditingController();
  bool busy = false, visible = false;
  String? error;
  String tr(String en, String kr) => widget.ko ? kr : en;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    if (password.text.isEmpty) {
      setState(() => error = tr('Enter your password.', '비밀번호를 입력해 주세요.'));
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.link(password.text);
      if (mounted) Navigator.pop(context, _LinkOutcome.linked);
    } on ApiException catch (e) {
      if (!mounted) return;
      // A bare 428 is the forced password update login() also sends.
      if (e.statusCode == 428 && e.code == null) {
        Navigator.pop(context, _LinkOutcome.updatePassword);
        return;
      }
      setState(
        () => error = e.statusCode == 401
            ? tr('Incorrect password.', '비밀번호가 올바르지 않습니다.')
            : googleFailure(e, ko: widget.ko),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = tr(
            'Could not complete the request. Please try again.',
            '요청을 완료하지 못했습니다. 다시 시도해 주세요.',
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
    final parts = tr(
      'An account already exists for {email}. Enter its password to connect Google.',
      '{email} 계정이 이미 있습니다. Google을 연결하려면 그 계정의 비밀번호를 입력하세요.',
    ).split('{email}');
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(tr('Connect Google', 'Google 연결')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: parts.first),
                    TextSpan(
                      text: widget.email,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: parts.last),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: password,
                enabled: !busy,
                autofocus: true,
                obscureText: !visible,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  labelText: tr('Password', '비밀번호'),
                  hintText: tr(
                    'Enter the account’s password',
                    '계정 비밀번호를 입력하세요',
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      visible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 19,
                    ),
                    onPressed: busy
                        ? null
                        : () => setState(() => visible = !visible),
                  ),
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error!, style: TextStyle(color: b.danger)),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(tr('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: busy ? null : submit,
            child: Text(
              busy
                  ? tr('Connecting…', '연결 중…')
                  : tr('Connect Google', 'Google 연결'),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Or", the Continue with Google button and the Terms note under it.
class GoogleAuthSection extends StatelessWidget {
  const GoogleAuthSection({
    super.key,
    required this.ko,
    required this.onPressed,
    required this.onTerms,
    this.divider = true,
  });
  final bool ko;
  final VoidCallback? onPressed;
  final VoidCallback? onTerms;

  /// The "Or" line above the button: off where Google is the first choice.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String tr(String en, String kr) => ko ? kr : en;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (divider) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: Divider(color: b.line)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  tr('Or', '또는'),
                  style: TextStyle(fontSize: 13, color: b.muted),
                ),
              ),
              Expanded(child: Divider(color: b.line)),
            ],
          ),
          const SizedBox(height: 18),
        ],
        OutlinedButton(
          key: const ValueKey('google-sign-in'),
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            foregroundColor: b.text,
            side: BorderSide(color: b.line),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: Text(
                  'G',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: b.text,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(tr('Continue with Google', 'Google로 계속하기')),
            ],
          ),
        ),
        TextButton(
          onPressed: onTerms,
          child: Text(
            tr(
              'A new account asks you to agree to the Terms of Service first.',
              '새 계정은 먼저 이용약관에 동의해야 만들어집니다.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: b.muted),
          ),
        ),
      ],
    );
  }
}
