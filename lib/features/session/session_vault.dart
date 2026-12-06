import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SavedSession {
  const SavedSession(this.tenant, this.userId, this.refreshToken);
  final String tenant, userId, refreshToken;
}

abstract interface class SessionVault {
  Future<SavedSession?> read();
  Future<void> write(SavedSession value);
  Future<void> clear();
}

class SecureSessionVault implements SessionVault {
  SecureSessionVault(String origin)
    : _key = 'ilovelawyer.session.v1.${Uri.encodeComponent(origin)}';
  final String _key;
  final _storage = const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  @override
  Future<SavedSession?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['tenant'] is! String ||
        json['userId'] is! String ||
        json['refreshToken'] is! String ||
        (json['userId'] as String).isEmpty ||
        (json['refreshToken'] as String).isEmpty ||
        !const {'KR', 'PH', 'UK'}.contains(json['tenant'])) {
      throw const FormatException('Invalid saved session.');
    }
    return SavedSession(
      json['tenant'] as String,
      json['userId'] as String,
      json['refreshToken'] as String,
    );
  }

  @override
  Future<void> write(SavedSession value) => _storage.write(
    key: _key,
    value: jsonEncode({
      'tenant': value.tenant,
      'userId': value.userId,
      'refreshToken': value.refreshToken,
    }),
  );
  @override
  Future<void> clear() => _storage.delete(key: _key);
}
