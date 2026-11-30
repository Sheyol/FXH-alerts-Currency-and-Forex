import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SecureStorageService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  static Future<void> saveAuthToken(String token) async {
    await _storage.write(key: 'auth_token', value: token);
  }

  static Future<String?> getAuthToken() async {
    return await _storage.read(key: 'auth_token');
  }

  static Future<void> saveUserId(String userId) async {
    await _storage.write(key: 'user_id', value: userId);
  }

  static Future<String?> getUserId() async {
    return await _storage.read(key: 'user_id');
  }

  static Future<void> clearAll() async {
    await _storage.deleteAll();
  }

  static FlutterSecureStorage get storage => _storage;
}

class SecureSupabaseLocalStorage extends LocalStorage {
  SecureSupabaseLocalStorage();

  static final instance = SecureSupabaseLocalStorage();
  static const _sessionKey = 'supabase_auth_token';

  bool rememberSession = true;
  bool _initialized = false;
  bool _diskStateKnown = false;
  String? _persistedSession;
  Future<void> _pendingWrite = Future.value();

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      _persistedSession = await SecureStorageService.storage.read(key: _sessionKey)
          .timeout(const Duration(seconds: 3));
      _diskStateKnown = true;
    } catch (error) {
      debugPrint('Saved sign-in unavailable (${error.runtimeType}).');
    }
    _initialized = true;
  }

  @override
  Future<bool> hasAccessToken() async => _persistedSession != null;

  @override
  Future<String?> accessToken() async => _persistedSession;

  @override
  Future<void> persistSession(String persistSessionString) {
    _writeSession(rememberSession ? persistSessionString : null);
    return _pendingWrite;
  }

  @override
  Future<void> removePersistedSession() {
    _writeSession(null);
    return _pendingWrite;
  }

  Future<void> saveSession(Session session) {
    return _writeSession(rememberSession ? jsonEncode(session.toJson()) : null);
  }

  Future<void> _writeSession(String? session) {
    final write = _pendingWrite.then((_) async {
      if (_diskStateKnown && session == _persistedSession) return;
      if (session == null) {
        await SecureStorageService.storage.delete(key: _sessionKey);
      } else {
        await SecureStorageService.storage.write(key: _sessionKey, value: session);
      }
      _persistedSession = session;
      _diskStateKnown = true;
    });
    // Supabase dispatches storage writes from its auth stream without awaiting them.
    _pendingWrite = write.then<void>((_) {}, onError: (Object error) {
      debugPrint('Could not update secure session storage (${error.runtimeType}).');
    });
    return write;
  }
}
