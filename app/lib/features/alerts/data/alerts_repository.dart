import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';

class AlertModel {
  final String id;
  final String userId;
  final String symbol;
  final double targetPrice;
  final String alertType;
  final String status;
  final String? alertNote;
  final String? soundKey;
  final DateTime createdAt;
  final DateTime? triggeredAt;

  AlertModel({
    required this.id,
    required this.userId,
    required this.symbol,
    required this.targetPrice,
    required this.alertType,
    required this.status,
    this.alertNote,
    this.soundKey,
    required this.createdAt,
    this.triggeredAt,
  });

  static DateTime _parseDateTime(dynamic value) {
    String str = value.toString();
    if (str.length > 10) {
      final rest = str.substring(10);
      final hasTimezone = rest.contains('+') || rest.contains('Z') || (rest.contains('-') && rest.indexOf('-') > rest.indexOf(':'));
      if (!hasTimezone) {
        str = str.replaceAll(' ', 'T');
        if (!str.endsWith('Z')) {
          str = '${str}Z';
        }
      }
    }
    return DateTime.parse(str);
  }

  factory AlertModel.fromJson(Map<String, dynamic> json) {
    return AlertModel(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      symbol: json['symbol']?.toString() ?? '',
      targetPrice: double.tryParse(json['target_price']?.toString() ?? '') ?? 0.0,
      alertType: json['alert_type']?.toString() ?? 'ABOVE',
      status: json['status']?.toString() ?? 'active',
      alertNote: json['alert_note']?.toString(),
      soundKey: json['sound_key']?.toString(),
      createdAt: json['created_at'] != null ? _parseDateTime(json['created_at']) : DateTime.now(),
      triggeredAt: json['triggered_at'] != null ? _parseDateTime(json['triggered_at']) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'user_id': userId,
      'symbol': symbol,
      'target_price': targetPrice,
      'alert_type': alertType,
      'status': status,
      'alert_note': alertNote,
      'sound_key': soundKey,
    };
  }
}

class AlertsRepository {
  final _supabase = Supabase.instance.client;

  /// Isolates Forex, Gold, Metals & Crypto symbols from the sister app's synthetic index symbols
  static bool isForexCryptoSymbol(String symbol) {
    final s = symbol.trim().toUpperCase();
    return s.startsWith('FRX') ||
        s.startsWith('OTC_') ||
        s.endsWith('=F') ||
        s == 'DX-Y.NYB' ||
        s.endsWith('USDT') ||
        s.endsWith('USD');
  }

  Future<List<AlertModel>> fetchAlerts() async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      return [];
    }

    final data = await _supabase
        .from('user_alerts')
        .select()
        .eq('user_id', userId)
        .order('created_at');
    return (data as List)
        .map((json) => AlertModel.fromJson(Map<String, dynamic>.from(json as Map)))
        .where((a) => isForexCryptoSymbol(a.symbol))
        .toList();
  }

  Stream<List<AlertModel>> streamAlerts() {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) {
      return Stream.value([]);
    }

    return _supabase
        .from('user_alerts')
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .order('created_at')
        .map((data) => data
            .map((json) => AlertModel.fromJson(json))
            .where((a) => isForexCryptoSymbol(a.symbol))
            .toList());
  }

  Future<void> createAlert({
    required String symbol,
    required double targetPrice,
    required String alertType,
    required String fcmToken,
    String? alertNote,
    String? soundKey,
  }) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await _supabase.from('user_alerts').insert({
      'user_id': userId,
      'symbol': symbol,
      'target_price': targetPrice,
      'alert_type': alertType,
      'status': 'active',
      'fcm_token': fcmToken,
      'alert_note': alertNote,
      'sound_key': soundKey ?? 'default',
    });
  }

  Future<void> updateAlertStatus(String id, String status) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');
    await _supabase
        .from('user_alerts')
        .update({'status': status})
        .eq('id', id)
        .eq('user_id', userId);
  }

  Future<void> updateAlertPriceAndNote(String id, double targetPrice, String? alertNote) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');
    await _supabase
        .from('user_alerts')
        .update({
          'target_price': targetPrice,
          'alert_note': alertNote,
        })
        .eq('id', id)
        .eq('user_id', userId);
  }

  Future<void> deleteAlert(String id) async {
    final userId = _supabase.auth.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    await _supabase
        .from('user_alerts')
        .delete()
        .eq('id', id)
        .eq('user_id', userId);
  }
}
