import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/api_client.dart';
import 'session_vault.dart';

export '../../core/network/api_client.dart' show ApiException, BinaryDownload;

class _Tokens {
  const _Tokens(
    this.tenant,
    this.userId,
    this.access,
    this.refresh,
    this.remember,
  );
  final String tenant, userId, access, refresh;
  final bool remember;
  factory _Tokens.fromJson(
    dynamic data,
    String market, {
    String? expectedUser,
  }) {
    final user = data is Map ? data['user'] : null;
    if (data is! Map ||
        data['tenantCode'] != market ||
        user is! Map ||
        user['role'] != 'USER' ||
        user['id'] is! String ||
        (user['id'] as String).isEmpty ||
        (expectedUser != null && user['id'] != expectedUser) ||
        data['remember'] is! bool ||
        data['accessToken'] is! String ||
        (data['accessToken'] as String).isEmpty ||
        data['refreshToken'] is! String ||
        (data['refreshToken'] as String).isEmpty) {
      throw const ApiException(
        401,
        'The service could not verify this client session.',
      );
    }
    return _Tokens(
      market,
      user['id'] as String,
      data['accessToken'] as String,
      data['refreshToken'] as String,
      data['remember'] as bool,
    );
  }
}

class SessionController extends ChangeNotifier {
  SessionController({
    required ApiClient api,
    required SessionVault vault,
    this.supportsNativeAuth = true,
  }) : _api = api,
       _vault = vault;
  factory SessionController.production() {
    final api = ApiClient.production();
    return SessionController(
      api: api,
      vault: SecureSessionVault(api.origin),
      supportsNativeAuth: !kIsWeb,
    );
  }
  final ApiClient _api;
  final SessionVault _vault;
  final bool supportsNativeAuth;
  _Tokens? _current;
  int _generation = 0;
  bool _disposed = false;
  Future<void>? _refreshing;
  Future<void> _vaultQueue = Future.value();
  bool restoring = false;
  String? restoreError;
  Uri get apiOrigin => Uri.parse(_api.origin);
  bool get signedIn => _current != null;
  String? get tenantCode => _current?.tenant;
  String? get userId => _current?.userId;

  /// The short-lived access token, for the API's socket (live dictation): it signs in the same way.
  String? get socketToken => _current?.access;

  Future<T> _store<T>(Future<T> Function() operation) {
    final run = _vaultQueue.then((_) => operation());
    _vaultQueue = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _check(int generation) {
    if (_generation != generation || _disposed) {
      throw const ApiException(401, 'This session has changed.');
    }
  }

  Future<void> _accept(_Tokens tokens, int generation) async {
    _check(generation);
    try {
      await _store(() async {
        _check(generation);
        if (tokens.remember) {
          await _vault.write(
            SavedSession(tokens.tenant, tokens.userId, tokens.refresh),
          );
        } else {
          await _vault.clear();
        }
      });
    } on ApiException {
      rethrow;
    } catch (_) {
      _check(generation);
      _current = null;
      _notify();
      throw const ApiException(0, 'Secure session storage is unavailable.');
    }
    _check(generation);
    _current = tokens;
    restoreError = null;
    _notify();
  }

  Future<void> restore() async {
    if (!supportsNativeAuth || restoring || signedIn) return;
    final generation = ++_generation;
    restoring = true;
    restoreError = null;
    _notify();
    try {
      final saved = await _store(_vault.read);
      _check(generation);
      if (saved == null) return;
      final result = await _api.send(
        'POST',
        '/auth/native/refresh',
        tenant: saved.tenant,
        body: {'refreshToken': saved.refreshToken},
      );
      await _accept(
        _Tokens.fromJson(result, saved.tenant, expectedUser: saved.userId),
        generation,
      );
    } on ApiException catch (e) {
      if (_generation == generation) {
        if (e.statusCode == 401 ||
            e.statusCode == 403 ||
            e.code == 'WRONG_SITE') {
          await _erase(generation);
        } else {
          restoreError = e.message;
        }
      }
    } on FormatException {
      await _erase(generation);
    } catch (_) {
      if (_generation == generation) {
        restoreError = 'Your secure session could not be restored.';
      }
    } finally {
      if (_generation == generation) {
        restoring = false;
        _notify();
      }
    }
  }

  Future<dynamic> accountRequest(
    String tenant,
    String method,
    String path, {
    Object? body,
  }) => _api.send(method, path, tenant: tenant, body: body);

  Future<void> signIn({
    required String tenant,
    required String email,
    required String password,
    required bool remember,
  }) async {
    await _begin(tenant, '/auth/native/login', {
      'email': email.trim(),
      'password': password,
      'remember': remember,
    }, remember);
  }

  /// The six-digit code from the sign-up email: verifies the address and signs in, as on the
  /// web. Used after sign-up, and when Sign In finds the email unverified.
  Future<void> verifyEmail({
    required String tenant,
    required String email,
    required String code,
    bool remember = true,
  }) async {
    await _begin(tenant, '/auth/native/verify-otp', {
      'email': email.trim().toLowerCase(),
      'code': code,
      'remember': remember,
    }, remember);
  }

  /// The six-digit code from "Email me a sign-in code instead" (B3): signs in as [signIn] does.
  /// 400 SIGN_IN_CODE_INVALID for a wrong, spent or expired code; SIGN_IN_CODE_LOCKED after five
  /// wrong tries, when a new code is needed.
  Future<void> signInWithCode({
    required String tenant,
    required String email,
    required String code,
    required bool remember,
  }) async {
    await _begin(tenant, '/auth/native/sign-in-code/verify', {
      'email': email.trim().toLowerCase(),
      'code': code,
      'remember': remember,
    }, remember);
  }

  /// Google sign-in or sign-up from the native Google SDK's ID token. Returns whether this
  /// call created the account. A 409 GOOGLE_LINK_REQUIRED (an existing password account owns
  /// the email, named in [ApiException.details]) is finished with [linkGoogle]; a 428
  /// AGE_CONFIRMATION_REQUIRED (a new KR account) is retried with [confirmedAdult] and the
  /// same token. [acceptedTerms] is sent only once the client agreed to the Terms: without it,
  /// a new account gets 428 TERMS_ACCEPTANCE_REQUIRED and nothing is created (a returning
  /// account is never asked).
  Future<bool> signInWithGoogle({
    required String tenant,
    required String idToken,
    required bool remember,
    bool acceptedTerms = false,
    bool confirmedAdult = false,
  }) async {
    final data = await _begin(tenant, '/auth/native/google', {
      'idToken': idToken,
      'remember': remember,
      if (acceptedTerms) 'acceptedTerms': true,
      if (confirmedAdult) 'confirmedAdult': true,
    }, remember);
    return data is Map && data['isNewAccount'] == true;
  }

  /// Connects Google to the existing password account after a GOOGLE_LINK_REQUIRED 409,
  /// once the client proves the account is theirs with its password.
  Future<void> linkGoogle({
    required String tenant,
    required String idToken,
    required String password,
    required bool remember,
  }) async {
    await _begin(tenant, '/auth/native/google/link', {
      'idToken': idToken,
      'password': password,
      'remember': remember,
    }, remember);
  }

  Future<dynamic> _begin(
    String tenant,
    String path,
    Map<String, Object?> body,
    bool remember,
  ) async {
    if (!supportsNativeAuth) {
      throw const ApiException(
        0,
        'Native sign-in is available on the Android and iOS apps.',
      );
    }
    if (signedIn) {
      throw const ApiException(409, 'Sign out before changing accounts.');
    }
    final generation = ++_generation;
    restoring = false;
    restoreError = null;
    final data = await _api.send('POST', path, tenant: tenant, body: body);
    final tokens = _Tokens.fromJson(data, tenant);
    if (tokens.remember != remember) {
      throw const ApiException(401, 'Unexpected session persistence setting.');
    }
    await _accept(tokens, generation);
    return data;
  }

  Future<void> _erase(int generation) async {
    if (_generation != generation) return;
    // Results from previously authorized requests cannot enter a revoked session.
    final eraseGeneration = _current == null ? generation : ++_generation;
    _current = null;
    try {
      await _store(
        () => _generation == eraseGeneration
            ? _vault.clear()
            : Future<void>.value(),
      );
    } catch (_) {
      if (_generation == eraseGeneration) {
        restoreError =
            'Secure session storage could not be cleared. Please retry sign out.';
      }
    }
    _notify();
  }

  Future<void> _rotate(_Tokens previous, int generation) async {
    try {
      final result = await _api.send(
        'POST',
        '/auth/native/refresh',
        tenant: previous.tenant,
        body: {'refreshToken': previous.refresh},
      );
      final next = _Tokens.fromJson(
        result,
        previous.tenant,
        expectedUser: previous.userId,
      );
      if (next.remember != previous.remember) {
        throw const ApiException(
          401,
          'Unexpected session persistence setting.',
        );
      }
      await _accept(next, generation);
    } on ApiException catch (e) {
      if (e.statusCode == 401 ||
          e.statusCode == 403 ||
          e.code == 'WRONG_SITE') {
        await _erase(generation);
      }
      rethrow;
    }
  }

  Future<void> _refresh(_Tokens previous, int generation) {
    final pending = _refreshing;
    if (pending != null) return pending;
    late final Future<void> run;
    run = _rotate(previous, generation).whenComplete(() {
      if (identical(run, _refreshing)) _refreshing = null;
    });
    return _refreshing = run;
  }

  int get generation => _generation;

  Future<dynamic> request(String method, String path, {Object? body}) =>
      requestWithKey(method, path, body: body);

  Future<dynamic> requestWithKey(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) => _authorized(
    (tokens) => _api.send(
      method,
      path,
      tenant: tokens.tenant,
      accessToken: tokens.access,
      body: body,
      idempotencyKey: idempotencyKey,
    ),
  );

  /// A file the service sends back, such as the account's data export.
  Future<BinaryDownload> download(String method, String path, {Object? body}) =>
      _authorized(
        (tokens) async =>
            await _api.send(
                  method,
                  path,
                  tenant: tokens.tenant,
                  accessToken: tokens.access,
                  body: body,
                  binary: true,
                )
                as BinaryDownload,
      );

  Future<void> readFile(
    String path, {
    required Future<void> abort,
    required int expectedSize,
    required Future<void> Function(List<int>) write,
  }) => _readFile(path, abort: abort, expectedSize: expectedSize, write: write);

  Future<void> readCaseSummary(
    String id,
    String language, {
    required Future<void> abort,
    required Future<void> Function(List<int>) write,
  }) => _readFile(
    '/client/cases/${Uri.encodeComponent(id)}/export?lang=${Uri.encodeQueryComponent(language)}',
    abort: abort,
    write: write,
  );

  /// Streams the case's files as one zip: the summary PDF plus every upload ("Download case
  /// files" on the web). The API streams it without a length, so it has no size cap here; a
  /// connection that breaks partway fails the read rather than leaving a short file.
  Future<void> readCaseFiles(
    String id,
    String language, {
    required Future<void> abort,
    required Future<void> Function(List<int>) write,
    void Function(int received)? progress,
  }) => _readFile(
    '/client/cases/${Uri.encodeComponent(id)}/export?format=zip&lang=${Uri.encodeQueryComponent(language)}',
    abort: abort,
    write: write,
    zip: true,
    progress: progress,
  );

  Future<void> _readFile(
    String path, {
    required Future<void> abort,
    int? expectedSize,
    required Future<void> Function(List<int>) write,
    bool zip = false,
    void Function(int received)? progress,
  }) async {
    const limit = 100 * 1024 * 1024;
    if (expectedSize != null && (expectedSize < 0 || expectedSize > limit)) {
      throw const ApiException(413, 'File exceeds the mobile size limit.');
    }
    final generation = _generation;
    final stop = Completer<void>();
    void cancel() {
      if (!stop.isCompleted) stop.complete();
    }

    void changed() {
      if (_generation != generation || !signedIn) cancel();
    }

    void check() {
      _check(generation);
      if (stop.isCompleted) throw const ApiException(0, 'Canceled.');
    }

    abort.then((_) => cancel());
    addListener(changed);
    try {
      final response = await _authorized((tokens) async {
        check();
        return _api.sendStream(
          path,
          tenant: tokens.tenant,
          accessToken: tokens.access,
          abort: stop.future,
        );
      });
      var total = 0;
      final chunks = StreamIterator(
        // The zip is built as it streams, so a gap between parts can be longer.
        response.stream.timeout(Duration(seconds: zip ? 120 : 30)),
      );
      final canceled = stop.future.then((_) => chunks.cancel());
      try {
        check();
        if (zip) {
          if (response.headers['content-type']?.split(';').first.trim() !=
              'application/zip') {
            throw const ApiException(502, 'Invalid case files download.');
          }
          while (await chunks.moveNext()) {
            check();
            total += chunks.current.length;
            await write(chunks.current);
            progress?.call(total);
          }
          check();
          if (total == 0) {
            throw const ApiException(502, 'Incomplete file. Try again.');
          }
          return;
        }
        final size = expectedSize ?? response.contentLength;
        if (size == null ||
            size < 0 ||
            size > limit ||
            (expectedSize == null &&
                response.headers['content-type']?.split(';').first.trim() !=
                    'application/pdf')) {
          throw const ApiException(502, 'Invalid case summary download.');
        }
        if (response.contentLength != null && response.contentLength != size) {
          throw const ApiException(502, 'File size mismatch. Try again.');
        }
        while (await chunks.moveNext()) {
          check();
          total += chunks.current.length;
          if (total > size) {
            throw const ApiException(502, 'File size mismatch.');
          }
          await write(chunks.current);
        }
        check();
        if (total != size) {
          throw const ApiException(502, 'Incomplete file. Try again.');
        }
      } finally {
        cancel();
        await canceled;
      }
    } finally {
      cancel();
      removeListener(changed);
    }
  }

  Future<T> _authorized<T>(Future<T> Function(_Tokens) operation) async {
    final current = _current;
    if (current == null) throw const ApiException(401, 'Sign in to continue.');
    final generation = _generation;
    Future<T> send(_Tokens tokens) async {
      _check(generation);
      final value = await operation(tokens);
      _check(generation);
      return value;
    }

    try {
      return await send(current);
    } on ApiException catch (e) {
      _check(generation);
      if (e.statusCode != 401) rethrow;
      if (identical(_current, current)) await _refresh(current, generation);
      _check(generation);
      final next = _current;
      if (next == null) rethrow;
      // A definitive pre-handler 401 may be retried once. Never replay network failures.
      try {
        return await send(next);
      } on ApiException catch (second) {
        if (second.statusCode == 401) await _erase(generation);
        rethrow;
      }
    }
  }

  Future<void> signOut() async {
    final before = _current;
    final generation = ++_generation;
    _refreshing = null;
    _current = null;
    restoring = false;
    restoreError = null;
    _notify();
    await _erase(generation);
    if (before != null) {
      try {
        await _api.send(
          'POST',
          '/auth/native/logout',
          tenant: before.tenant,
          body: {'refreshToken': before.refresh},
        );
      } on ApiException {
        /* The device has already discarded this session. */
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _api.close();
    super.dispose();
  }
}
