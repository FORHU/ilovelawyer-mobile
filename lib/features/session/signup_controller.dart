import 'dart:math';

import 'package:flutter/services.dart';

import 'session_controller.dart';

/// Which account step a refusal came from: some codes read differently on each.
enum AccountStage { signup, verify, other }

/// What to tell the client when an account call fails, as the web's authErrorMessage does.
/// The app's ApiException carries a generic sentence per status; the API's own is in details.
/// Shared by the sign-up page and the sign-up in the welcome's sheet.
String accountFailure(
  ApiException e, {
  required bool kr,
  AccountStage stage = AccountStage.other,
}) {
  String t(String en, String ko) => kr ? ko : en;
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
      return t('This account belongs to another market.', '다른 국가에서 가입한 계정입니다.');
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
  if (e.statusCode == 409 && stage == AccountStage.signup) {
    // The username is generated, so a clash is ours to retry, not theirs to fix.
    if (RegExp('username', caseSensitive: false).hasMatch(api)) {
      return t('That didn’t go through. Try again.', '처리되지 않았습니다. 다시 시도하세요.');
    }
    return t(
      'An account with this email already exists. Sign in, or use “Forgot password?” if you forgot it.',
      '이 이메일로 된 계정이 이미 있습니다. 로그인하거나, 비밀번호를 잊었다면 계정 찾기를 이용하세요.',
    );
  }
  if (e.statusCode == 400 && stage == AccountStage.verify) {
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

/// Null for an address that looks like one, else what to fix.
String? checkEmail(String? value, {required bool kr}) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
    ? null
    : (kr ? '이메일 주소를 확인해 주세요.' : 'Enter a valid email address.');

/// The rule the API enforces on a new password.
final strongPassword = RegExp(
  r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^a-zA-Z0-9]).{10,}$',
);

/// Null for a password the API takes, else the rule.
String? checkNewPassword(String? value, {required bool kr}) =>
    strongPassword.hasMatch(value ?? '')
    ? null
    : (kr
          ? '영문 대소문자, 숫자, 특수문자를 포함하여 10자 이상 입력해 주세요.'
          : 'Use at least 10 characters including upper and lower case, a number and a symbol.');

/// Creates the account. Send only after the Terms were agreed and the 18+ box ticked; the API
/// then waits for the emailed code (`send-otp`, then `verify-email`).
Future<void> createAccount(
  SessionController session,
  String tenant, {
  required String name,
  required String email,
  required String password,
}) async {
  final base = name
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '.')
      .replaceAll(RegExp(r'^\.+|\.+$'), '');
  await session.accountRequest(
    tenant,
    'POST',
    '/auth/native/signup',
    body: {
      'name': name.trim(),
      'username':
          '${base.isEmpty ? 'user' : base}.${Random.secure().nextInt(0x7fffffff)}',
      'email': email.trim().toLowerCase(),
      'password': password,
      'acceptedTerms': true,
      'confirmedAdult': true,
    },
  );
}

const _mail = MethodChannel('ilovelawyer/mail');

/// Opens the phone's email app on its inbox; false where it can't (no app, a test, iOS).
Future<bool> openEmailApp() async {
  try {
    return await _mail.invokeMethod<bool>('inbox') ?? false;
  } catch (_) {
    return false;
  }
}
