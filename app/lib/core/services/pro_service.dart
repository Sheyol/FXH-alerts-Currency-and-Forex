import 'package:supabase_flutter/supabase_flutter.dart';

class ProService {
  final SupabaseClient _supabase = Supabase.instance.client;

  static const bool _devForceProOverride = false;

  bool? _cachedIsPro;
  String? _cachedUserId;
  DateTime? _lastCacheFetch;

  Future<bool> isUserPro({bool forceRefresh = false}) async {
    if (_devForceProOverride) return true;

    try {
      final user = _supabase.auth.currentUser;
      if (user == null) {
        _cachedIsPro = null;
        _cachedUserId = null;
        _lastCacheFetch = null;
        return false;
      }

      final now = DateTime.now();
      if (!forceRefresh &&
          _cachedIsPro != null &&
          _cachedUserId == user.id &&
          _lastCacheFetch != null &&
          now.difference(_lastCacheFetch!).inSeconds < 30) {
        return _cachedIsPro!;
      }

      final response = await _supabase
          .from('profiles')
          .select('*')
          .eq('id', user.id)
          .maybeSingle();

      if (response != null) {
        bool isPro = false;

        // Checks strictly global_expires_at (Global Forex/Crypto plan or All-Access Bundle)
        final String? expiryStr = response['global_expires_at']?.toString();
        if (expiryStr != null) {
          final expiry = DateTime.tryParse(expiryStr);
          if (expiry != null && expiry.isAfter(DateTime.now())) isPro = true;
        }

        _cachedIsPro = isPro;
        _cachedUserId = user.id;
        _lastCacheFetch = now;
        return isPro;
      }
    } catch (_) {
      if (_cachedUserId == _supabase.auth.currentUser?.id && _cachedIsPro != null) {
        return _cachedIsPro!;
      }
    }
    return false;
  }

  Future<int> getAlertLimit() async {
    final isPro = await isUserPro();
    return isPro ? 999999 : 5;
  }

  Future<bool> checkHistoryAllowed(DateTime date) async {
    final isPro = await isUserPro();
    if (isPro) return true;
    final limitDate = DateTime.now().subtract(const Duration(days: 7));
    return date.isAfter(limitDate);
  }
}
