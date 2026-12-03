import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction for persisting the user's bearer access token securely.
///
/// Passwords are never persisted by this layer.
abstract interface class TokenStorage {
  Future<void> saveToken(String token);

  Future<String?> getToken();

  Future<void> clearToken();
}

/// Platform secure storage implementation backed by [FlutterSecureStorage].
class SecureTokenStorage implements TokenStorage {
  SecureTokenStorage({
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage();

  static const String tokenKey = 'sentinel_ward_auth_token';

  final FlutterSecureStorage _storage;

  @override
  Future<void> saveToken(String token) async {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return;
    await _storage.write(key: tokenKey, value: trimmed);
  }

  @override
  Future<String?> getToken() async {
    final value = await _storage.read(key: tokenKey);
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    return value.trim();
  }

  @override
  Future<void> clearToken() async {
    await _storage.delete(key: tokenKey);
  }
}

/// Lightweight in-memory implementation for unit testing.
class InMemoryTokenStorage implements TokenStorage {
  String? _token;

  @override
  Future<void> saveToken(String token) async {
    final trimmed = token.trim();
    _token = trimmed.isEmpty ? null : trimmed;
  }

  @override
  Future<String?> getToken() async => _token;

  @override
  Future<void> clearToken() async {
    _token = null;
  }
}
