import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fxh_forex_crypto_alerts/services/secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final session = Session(
    accessToken: 'access-token',
    refreshToken: 'refresh-token',
    tokenType: 'bearer',
    user: const User(
      id: 'user-id',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );
  final sessionJson = jsonEncode(session.toJson());

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('a remembered session and subsequent refresh survive a restart', () async {
    final storage = SecureSupabaseLocalStorage();
    await storage.initialize();
    await storage.saveSession(session);

    final reopenedStorage = SecureSupabaseLocalStorage();
    await reopenedStorage.initialize();
    expect(await reopenedStorage.accessToken(), sessionJson);

    final refreshedSession = jsonEncode({
      ...session.toJson(),
      'refresh_token': 'rotated-token',
    });
    await reopenedStorage.persistSession(refreshedSession);

    final restartedStorage = SecureSupabaseLocalStorage();
    await restartedStorage.initialize();
    expect(await restartedStorage.accessToken(), refreshedSession);
  });

  test('an unchecked login clears an existing session and skips refresh writes', () async {
    FlutterSecureStorage.setMockInitialValues({'supabase_auth_token': sessionJson});
    final storage = SecureSupabaseLocalStorage();
    await storage.initialize();
    expect(await storage.accessToken(), sessionJson);

    storage.rememberSession = false;
    await storage.saveSession(session);
    await storage.persistSession(sessionJson);

    final reopenedStorage = SecureSupabaseLocalStorage();
    await reopenedStorage.initialize();
    expect(await reopenedStorage.hasAccessToken(), isFalse);
  });

  test('sign-out clears storage even when a write is still pending', () async {
    final storage = SecureSupabaseLocalStorage();
    await storage.initialize();
    await Future.wait([
      storage.persistSession(sessionJson),
      storage.removePersistedSession(),
    ]);

    final reopenedStorage = SecureSupabaseLocalStorage();
    await reopenedStorage.initialize();
    expect(await reopenedStorage.hasAccessToken(), isFalse);
  });
}
