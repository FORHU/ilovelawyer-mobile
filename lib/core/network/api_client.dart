import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.code, this.details});
  final int statusCode;
  final String message;
  final String? code;

  /// The service's error body, for the steps that need more than the code, such as the
  /// account email a GOOGLE_LINK_REQUIRED 409 names.
  final Map<String, dynamic>? details;
  @override
  String toString() => message;
}

/// Replayable audio bytes allow the existing session refresh to retry a pre-handler 401.
class DictationUpload {
  const DictationUpload(this.wav);
  final Uint8List wav;
}

/// A file the service answered with (a data export's ZIP), and the name it suggests.
class BinaryDownload {
  const BinaryDownload(this.bytes, this.filename);
  final Uint8List bytes;
  final String? filename;
}

/// The name in a Content-Disposition header, without any folder.
String? dispositionFilename(String? header) {
  if (header == null) return null;
  final star = RegExp(
    r"filename\*=(?:UTF-8'')?([^;]+)",
    caseSensitive: false,
  ).firstMatch(header);
  final plain = RegExp(
    r'filename="?([^";]+)"?',
    caseSensitive: false,
  ).firstMatch(header);
  var name = star != null
      ? Uri.decodeComponent(star.group(1)!.trim().replaceAll('"', ''))
      : plain?.group(1)?.trim();
  name = name?.split(RegExp(r'[/\\]')).last;
  return name == null || name.isEmpty ? null : name;
}

class ApiClient {
  ApiClient({required this.origin, required http.Client transport})
    : _transport = transport;
  factory ApiClient.production() => ApiClient(
    origin: const String.fromEnvironment('MOBILE_API_ORIGIN'),
    transport: http.Client(),
  );
  final String origin;
  final http.Client _transport;
  static const tenants = {'KR', 'UK', 'PH'};

  /// The language the client has chosen in the app, sent on every call as X-App-Language, as the
  /// web client does (lib/api/fetch.ts). The API writes what the AI produces for a case (title,
  /// Overview, timeline) in it, not in whatever language the documents are in. KR offers Korean
  /// and English; the other sites are in English. The app sets this to follow its language switch.
  static String Function(String tenant) appLanguage = (tenant) =>
      tenant == 'KR' ? 'ko' : 'en';

  Uri _uri(String path, String tenant) {
    if (!tenants.contains(tenant)) {
      throw const ApiException(400, 'Choose a supported market.');
    }
    final base = Uri.tryParse(origin);
    if (base == null ||
        !base.hasAuthority ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/') ||
        (base.scheme != 'https' &&
            !(kDebugMode &&
                base.scheme == 'http' &&
                const {
                  'localhost',
                  '127.0.0.1',
                  '10.0.2.2',
                  '::1',
                }.contains(base.host)))) {
      throw const ApiException(
        0,
        'The mobile API address is not configured for this build.',
      );
    }
    final relative = Uri.tryParse(path);
    if (relative == null ||
        !path.startsWith('/') ||
        path.startsWith('//') ||
        relative.hasAuthority ||
        relative.hasScheme ||
        relative.hasFragment ||
        path.contains('\\') ||
        relative.pathSegments.any(
          (s) => s == '..' || s == '.' || s.contains('/') || s.contains('\\'),
        )) {
      throw const ApiException(400, 'Invalid API path.');
    }
    return base.resolve('/api$path');
  }

  Map<String, String> _headers(String tenant, String? token) => {
    'X-Client-App': 'user',
    'X-Client-Tenant': tenant,
    'X-App-Language': appLanguage(tenant),
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<http.StreamedResponse> sendStream(
    String path, {
    required String tenant,
    required String accessToken,
    required Future<void> abort,
  }) async {
    final request =
        http.AbortableRequest('GET', _uri(path, tenant), abortTrigger: abort)
          ..followRedirects = false
          ..headers.addAll(_headers(tenant, accessToken));
    final response = await _transport
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      String? code;
      if (response.statusCode == 409) {
        final bytes = <int>[];
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          if (bytes.length + chunk.length > 8192) break;
          bytes.addAll(chunk);
        }
        try {
          final body = jsonDecode(utf8.decode(bytes));
          if (body is Map && body['code'] is String) {
            code = body['code'] as String;
          }
        } on FormatException {
          // A non-JSON response still reports the HTTP conflict below.
        }
      } else {
        await response.stream.listen(null).cancel();
      }
      throw ApiException(response.statusCode, switch (response.statusCode) {
        403 || 404 => 'This file is unavailable.',
        416 => 'The file could not be read. Refresh and try again.',
        503 => 'File storage is temporarily unavailable. Try again.',
        _ => 'Could not open this file. Try again.',
      }, code: code);
    }
    return response;
  }

  Future<dynamic> send(
    String method,
    String path, {
    required String tenant,
    String? accessToken,
    Object? body,
    String? idempotencyKey,
    bool binary = false,
  }) async {
    final uri = _uri(path, tenant);
    final http.BaseRequest request;
    if (body is DictationUpload) {
      request = http.MultipartRequest(method, uri)
        ..files.add(
          http.MultipartFile.fromBytes(
            'audio',
            body.wav,
            filename: 'dictation.wav',
            contentType: http.MediaType('audio', 'wav'),
          ),
        );
    } else {
      final jsonRequest = http.Request(method, uri);
      if (body != null) {
        jsonRequest.headers['Content-Type'] = 'application/json; charset=utf-8';
        jsonRequest.body = jsonEncode(body);
      }
      request = jsonRequest;
    }
    request.followRedirects = false;
    request.headers.addAll({
      'Accept': binary ? '*/*' : 'application/json',
      ..._headers(tenant, accessToken),
      'Idempotency-Key': ?idempotencyKey,
    });
    late http.Response response;
    try {
      response = await _transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
    } on Exception {
      throw const ApiException(
        0,
        'The service could not be reached. Check your connection and try again.',
      );
    }
    if (binary && response.statusCode >= 200 && response.statusCode < 300) {
      return BinaryDownload(
        response.bodyBytes,
        dispositionFilename(response.headers['content-disposition']),
      );
    }
    dynamic data;
    if (response.bodyBytes.isNotEmpty) {
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        if (response.statusCode >= 200 && response.statusCode < 300) {
          throw const ApiException(
            502,
            'The service sent an unreadable response.',
          );
        }
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final code = data is Map && data['code'] is String
          ? data['code'] as String
          : null;
      final message = switch (response.statusCode) {
        400 || 422 => 'Check the information and try again.',
        401 => 'Sign-in details are incorrect or the session has expired.',
        403 =>
          code == 'EMAIL_NOT_VERIFIED'
              ? 'Verify your email to sign in.'
              : 'This account does not have access to this action.',
        428 => 'Update your password to sign in.',
        404 => 'The requested item or service is unavailable.',
        409 =>
          code == 'WRONG_SITE'
              ? 'This account belongs to a different market.'
              : 'This action conflicts with the current state.',
        413 => 'This file exceeds the allowed size.',
        429 => 'Too many attempts. Try again later.',
        _ => 'The service could not complete the request. Please try again.',
      };
      throw ApiException(
        response.statusCode,
        message,
        code: code,
        details: data is Map ? Map<String, dynamic>.from(data) : null,
      );
    }
    return data;
  }

  void close() => _transport.close();
}
