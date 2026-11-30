import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../../main.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../../live_feed/presentation/live_feed_screen.dart';
import '../../../core/services/market_stream_service.dart';
import '../data/alerts_repository.dart';
import 'chart_screen.dart';
import 'help_support_screen.dart';
import 'troubleshooting_screen.dart';
import '../../../core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../splash/presentation/onboarding_screen.dart';
import '../../auth/presentation/auth_screen.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import '../../../core/services/pro_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import '../../../core/services/localization_service.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:home_widget/home_widget.dart';

// ─── Brand Tokens ────────────────────────────────────────────────────────────
const Color kBgBase = Color(0xFF121212);
const Color kBgSurface = Color(0xFF1A1A1A);
const Color kBrandYellow = Color(0xFFF9C436);
const Color kRedAccent = Color(0xFFFF4C29);
const Color kTextPrimary = Color(0xFFF5F5F5);
const Color kTextSecondary = Color(0xFFC4C4C4);
const Color kTextMuted = Color(0xFF9CA3AF);
const Color kBorderMuted = Color(0xFF2A2A2A);
const Color kSuccess = Color(0xFF2ECC71);

// ─── Category Colors (Section 3.3 of Blueprint) ─────────────────────────────
const Map<String, Color> kCategoryColor = {
  'Forex Majors':  Color(0xFF7B61FF),
  'Forex Crosses': Color(0xFF00BCD4),
  'Gold & Metals': Color(0xFFF9C436),
  'Indices':       Color(0xFFE91E63),
  'Futures':       Color(0xFF3B82F6),
  'Crypto Majors': Color(0xFFFF4C29),
  'Altcoins':      Color(0xFF2ECC71),
  'Indices & Oil': Color(0xFFE91E63),
};

class AlertsDashboardScreen extends StatefulWidget {
  const AlertsDashboardScreen({super.key});

  @override
  State<AlertsDashboardScreen> createState() => _AlertsDashboardScreenState();
}

class _AlertsDashboardScreenState extends State<AlertsDashboardScreen> with WidgetsBindingObserver {
  bool _notificationPermissionGranted = true;
  bool _batteryOptimizationIgnored = true;

  bool _pushNotificationsEnabled = true;
  bool _vibrationEnabled = true;
  bool _soundEffectsEnabled = true;
  Color get kBgBase => Theme.of(context).scaffoldBackgroundColor;
  Color get kBgSurface => Theme.of(context).colorScheme.surface;
  Color get kBrandYellow => Theme.of(context).colorScheme.primary;
  Color get kTextPrimary => Theme.of(context).colorScheme.onSurface;
  Color get kTextSecondary => Theme.of(context).brightness == Brightness.dark ? const Color(0xFFC4C4C4) : const Color(0xFF536471);
  Color get kTextMuted => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9CA3AF) : const Color(0xFF8899A6);
  Color get kBorderMuted => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A2A2A) : const Color(0xFFE1E8ED);

  int _selectedIndex = 0;
  User? _user = Supabase.instance.client.auth.currentUser;

  List<Map<String, dynamic>> _pairs = [];
  final AlertsRepository _alertsRepo = AlertsRepository();
  final Map<String, double> _lastPrices = {};
  StreamSubscription<Map<String, double>>? _priceSubscription;
  StreamSubscription<bool>? _connectivitySubscription;
  StreamSubscription<List<AlertModel>>? _alertsSubscription;
  StreamSubscription<String>? _notificationTapSubscription;
  List<String> _activeAlertSymbols = [];
  String? _userReferralCode;
  int _userPoints = 0;
  DateTime? _proExpiresAt;
  String? _referredBy;
  bool _isOffline = false;

  List<Map<String, dynamic>> _allSymbols = [];
  Map<String, dynamic>? _selectedAssetForAlert;
  double? _selectedPriceForAlert;
  String? _selectedNoteForAlert;
  String? _selectedDirectionForAlert;
  String _alertsFilter = 'ACTIVE';
  String _alertsSearchQuery = '';
  final TextEditingController _alertsSearchController = TextEditingController();
  List<AlertModel> _allAlerts = [];
  final Set<String> _dismissedAlertIds = {};
  final Set<String> _processingAlertIds = {};

  String? _editingAlertId;
  TextEditingController? _editPriceController;
  TextEditingController? _editNoteController;
  final Map<String, String> _editedTimestamps = {};

  final Set<String> _firedProximityWarnings = {};

  final ProService _proService = ProService();
  final ScreenshotController _screenshotController = ScreenshotController();

  bool _isPro = false;

  bool _quietHoursEnabled = false;
  TimeOfDay _quietHoursStart = const TimeOfDay(hour: 22, minute: 0);
  TimeOfDay _quietHoursEnd = const TimeOfDay(hour: 6, minute: 0);

  bool _dndOverrideEnabled = false;
  bool _deviceInDnd = false;

  bool get _hasAlertsAtRisk => _allAlerts.any(
        (a) => a.status == 'active' || a.status == 'nearing' || a.status == 'triggered',
      );

  List<TargetFocus> targets = [];
  final GlobalKey _feedKey = GlobalKey();
  final GlobalKey _createKey = GlobalKey();
  final GlobalKey _alertsKey = GlobalKey();
  final GlobalKey _languageKey = GlobalKey();
  final GlobalKey _settingsKey = GlobalKey();

  final String _selectedTagFilter = 'ALL';
  String _selectedDateFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissionsStatus();
    _checkProStatus();
    _loadSettingsToggles();

    try {
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        try {
          final userId = Supabase.instance.client.auth.currentUser?.id;
          if (userId != null) {
            final activeRows = await Supabase.instance.client
                .from('user_alerts')
                .select('id, symbol')
                .eq('user_id', userId)
                .eq('status', 'active');
            for (final row in (activeRows as List)) {
              final sym = (row['symbol'] ?? '').toString();
              if (AlertsRepository.isForexCryptoSymbol(sym)) {
                await Supabase.instance.client
                    .from('user_alerts')
                    .update({'fcm_token': newToken})
                    .eq('id', row['id']);
              }
            }
          }
        } catch (e) {
          debugPrint('Error updating refreshed FCM token: $e');
        }
      });
    } catch (e) {
      debugPrint('FCM onTokenRefresh skipped: $e');
    }

    _pairs = List<Map<String, dynamic>>.from(_initialPairs.map((p) => Map<String, dynamic>.from(p)));
    _allSymbols = MarketStreamService.defaultSymbols.map((p) => {
      'symbol': p['symbol'],
      'name': p['display_name'],
      'short': p['short'],
      'cat': p['category'],
      'decimals': p['decimals'],
    }).toList();

    _loadDismissedAlerts();
    _loadEditedTimestamps();

    MarketStreamService.instance.initialize();

    _alertsSubscription = _alertsRepo.streamAlerts().listen(
      (alerts) {
        _handleAlertsUpdated(alerts);
      },
      onError: (e) {
        debugPrint('Alerts stream error (falling back to polling): $e');
      },
    );
    _refreshAlerts();
    _alertsPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _refreshAlerts();
    });

    _updatePersistentSubscriptions();

    _priceSubscription = MarketStreamService.instance.priceStream.sampleTime(const Duration(milliseconds: 500)).listen((prices) {
      if (!mounted) return;

      for (int i = 0; i < _pairs.length; i++) {
        final symbol = _pairs[i]['symbol'] as String;
        if (prices.containsKey(symbol)) {
          final double newPrice = prices[symbol]!;
          final double? oldPrice = _lastPrices[symbol];

          bool isUp = _pairs[i]['up'] as bool? ?? true;
          if (oldPrice != null && newPrice != oldPrice) {
            isUp = newPrice > oldPrice;
          }

          _lastPrices[symbol] = newPrice;
          _pairs[i]['price'] = MarketStreamService.formatPrice(symbol, newPrice);
          _pairs[i]['up'] = isUp;
          final pctChange = MarketStreamService.instance.percentChanges24h[symbol];
          if (pctChange != null) {
            _pairs[i]['change'] = '${pctChange >= 0 ? '+' : ''}${pctChange.toStringAsFixed(2)}%';
          } else {
            _pairs[i]['change'] = isUp ? 'Tick Up' : 'Tick Down';
          }
        }
      }
      _lastPrices.addAll(prices);

      _checkLocalProximityWarnings(prices);
      _checkLocalPriceTriggers(prices);

      setState(() {});
    });

    _isOffline = !MarketStreamService.instance.isOnline;
    _connectivitySubscription = MarketStreamService.instance.connectivityStream.listen((isOnline) {
      if (!mounted) return;
      setState(() => _isOffline = !isOnline);
    });

    _fetchSymbolsForCreatePage();
    _updateFCMTokenForActiveAlerts();

    _notificationTapSubscription = NotificationService.onNotificationTap.listen((symbol) {
      _handleTappedSymbol(symbol);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final prefs = await SharedPreferences.getInstance();
      final userId = _user?.id;
      final key = userId != null ? 'has_seen_dashboard_tutorial_$userId' : 'has_seen_dashboard_tutorial';
      final seen = prefs.getBool(key) ?? false;
      if (!seen) {
        _showOnboardingTutorial();
      }

      final pendingSymbol = NotificationService.pendingNotificationSymbol;
      if (pendingSymbol != null) {
        _handleTappedSymbol(pendingSymbol);
        NotificationService.clearPendingNotificationSymbol();
      }
    });
  }

  Future<void> _updateFCMTokenForActiveAlerts() async {
    try {
      String? fcmToken;
      if (kIsWeb) {
        if (!await NotificationService.isWebPushAuthorized()) return;
        fcmToken = await NotificationService.requestWebPushToken();
      } else {
        fcmToken = await FirebaseMessaging.instance.getToken();
      }
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (fcmToken != null && userId != null) {
        final activeRows = await Supabase.instance.client
            .from('user_alerts')
            .select('id, symbol')
            .eq('user_id', userId)
            .eq('status', 'active');
        for (final row in (activeRows as List)) {
          final sym = (row['symbol'] ?? '').toString();
          if (AlertsRepository.isForexCryptoSymbol(sym)) {
            await Supabase.instance.client
                .from('user_alerts')
                .update({'fcm_token': fcmToken})
                .eq('id', row['id']);
          }
        }
      }
    } catch (e) {
      debugPrint('Error updating FCM token on startup: $e');
    }
  }

  Future<void> _fetchSymbolsForCreatePage() async {
    final rawSymbols = await MarketStreamService.fetchActiveSymbols();
    final List<Map<String, dynamic>> mapped = [];
    for (final s in rawSymbols) {
      final rawSym = (s['symbol'] as String?) ?? '';
      if (rawSym.isEmpty) continue;
      mapped.add({
        'symbol': rawSym,
        'name': (s['display_name'] as String?) ?? rawSym,
        'short': (s['short'] as String?) ?? rawSym,
        'cat': (s['cat'] as String?) ?? (s['category'] as String?) ?? MarketStreamService.categorizeSymbol(rawSym),
        'decimals': s['decimals'] ?? 4,
      });
    }
    if (mounted && mapped.isNotEmpty) {
      setState(() {
        _allSymbols = mapped;
      });
    }
  }

  void _handleTappedSymbol(String symbol) {
    if (!mounted) return;
    setState(() {
      _selectedIndex = 3;
      _alertsFilter = 'TRIGGERED';
      _alertsSearchController.text = symbol;
      _alertsSearchQuery = symbol;
    });
  }

  void _updatePersistentSubscriptions() {
    final List<String> featured = _pairs.map((p) => (p['symbol'] as String?) ?? '').where((s) => s.isNotEmpty).toList();
    final List<String> alertSymbols = _activeAlertSymbols;

    final List<String> extra = [];
    if (_selectedAssetForAlert != null) {
      extra.add(_selectedAssetForAlert!['symbol'] as String);
    }

    final allPersistent = {...featured, ...alertSymbols, ...extra}.toList();
    MarketStreamService.instance.setPersistentSubscriptions(allPersistent);
    if (mounted) setState(() {});
  }

  Timer? _alertsPollTimer;
  bool _isFetchingAlerts = false;
  bool _hasInitialAlertsLoaded = false;
  final Set<String> _triggeredSoundedAlertIds = {};

  Future<void> _refreshAlerts() async {
    if (_isFetchingAlerts || !mounted) return;
    _isFetchingAlerts = true;
    try {
      final alerts = await _alertsRepo.fetchAlerts();
      if (mounted) {
        _handleAlertsUpdated(alerts);
      }
    } catch (e) {
      debugPrint('Error refreshing alerts: $e');
    } finally {
      _isFetchingAlerts = false;
    }
  }

  void _handleAlertsUpdated(List<AlertModel> alerts) {
    if (!mounted) return;
    final previousAlertsById = {for (final a in _allAlerts) a.id: a};
    final bool isFirstLoad = !_hasInitialAlertsLoaded;
    if (isFirstLoad) {
      _hasInitialAlertsLoaded = true;
      for (final a in alerts) {
        if (a.status == 'triggered' || a.status == 'dismissed') {
          _triggeredSoundedAlertIds.add(a.id);
        }
      }
    }

    _activeAlertSymbols = alerts
        .where((a) => a.status == 'active' || a.status == 'nearing')
        .map((a) => a.symbol)
        .toList();

    setState(() {
      _allAlerts = alerts;
    });

    if (!isFirstLoad) {
      for (final a in alerts) {
        if (a.status == 'triggered' && !_triggeredSoundedAlertIds.contains(a.id)) {
          final prev = previousAlertsById[a.id];
          final bool transitionedFromActive =
              prev != null && (prev.status == 'active' || prev.status == 'nearing');
          final bool newlyTriggeredRecent = prev == null &&
              a.triggeredAt != null &&
              DateTime.now().difference(a.triggeredAt!).inSeconds.abs() < 60;

          if (transitionedFromActive || newlyTriggeredRecent) {
            _triggeredSoundedAlertIds.add(a.id);
            _fireForegroundTriggerAlarm(a, a.targetPrice);
          }
        }
      }
    }

    _updatePersistentSubscriptions();

    final activeAlerts = alerts.where((a) => a.status == 'active' || a.status == 'nearing').toList();
    final List<String> activeSymbols = [];
    for (final a in activeAlerts) {
      final symbolInfo = _allSymbols.firstWhere(
        (s) => s['symbol'] == a.symbol,
        orElse: () => _initialPairs.firstWhere(
          (s) => s['symbol'] == a.symbol,
          orElse: () => <String, dynamic>{},
        ),
      );
      final String shortCode = (symbolInfo['short'] as String?) ?? a.symbol;
      if (shortCode.isNotEmpty && !activeSymbols.contains(shortCode)) {
        activeSymbols.add(shortCode);
      }
    }
    NotificationService.showPersistentNotification(
      activeCount: activeAlerts.length,
      activeSymbols: activeSymbols,
    );
    _scheduleHomeWidgetUpdate();
  }

  void _fireForegroundTriggerAlarm(AlertModel a, double currentPrice) {
    final symbolInfo = _allSymbols.firstWhere(
      (s) => s['symbol'] == a.symbol,
      orElse: () => <String, dynamic>{'name': a.symbol},
    );
    final displayName = (symbolInfo['name'] as String?) ?? a.symbol;
    final formattedTarget = MarketStreamService.formatPrice(a.symbol, a.targetPrice);
    final title = '🚨 $displayName Target Hit!';
    final body = '$displayName crossed ${a.alertType} $formattedTarget (Live: ${MarketStreamService.formatPrice(a.symbol, currentPrice)})${a.alertNote != null && a.alertNote!.isNotEmpty ? ' — ${a.alertNote}' : ''}';
    NotificationService.handleInternalMessage(
      RemoteMessage(
        data: {
          'title': title,
          'body': body,
          'symbol': a.symbol,
          'price': currentPrice.toString(),
          'target': a.targetPrice.toString(),
          'condition': a.alertType,
          'sound_key': a.soundKey ?? 'major_fx',
        },
      ),
      isForeground: true,
    );
  }

  void _checkLocalPriceTriggers(Map<String, double> prices) {
    for (int i = 0; i < _allAlerts.length; i++) {
      final a = _allAlerts[i];
      if (a.status != 'active' && a.status != 'nearing') continue;
      if (_triggeredSoundedAlertIds.contains(a.id)) continue;
      if (a.alertType != 'ABOVE' && a.alertType != 'BELOW') continue;

      final double? livePrice = prices[a.symbol];
      if (livePrice == null || livePrice <= 0) continue;

      final bool hit = (a.alertType == 'ABOVE' && livePrice >= a.targetPrice) ||
          (a.alertType == 'BELOW' && livePrice <= a.targetPrice);

      if (hit) {
        _triggeredSoundedAlertIds.add(a.id);
        final now = DateTime.now();
        _allAlerts[i] = AlertModel(
          id: a.id,
          userId: a.userId,
          symbol: a.symbol,
          targetPrice: a.targetPrice,
          alertType: a.alertType,
          status: 'triggered',
          alertNote: a.alertNote,
          soundKey: a.soundKey,
          createdAt: a.createdAt,
          triggeredAt: now,
        );
        _fireForegroundTriggerAlarm(a, livePrice);
        Supabase.instance.client
            .from('user_alerts')
            .update({
              'status': 'triggered',
              'triggered_at': now.toUtc().toIso8601String(),
            })
            .eq('id', a.id)
            .then((_) => _refreshAlerts())
            .catchError((e) => debugPrint('Error marking local trigger in DB: $e'));
      }
    }
  }

  @override
  void dispose() {
    _homeWidgetDebounceTimer?.cancel();
    _alertsPollTimer?.cancel();

    WidgetsBinding.instance.removeObserver(this);
    _alertsSearchController.dispose();
    _priceSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _alertsSubscription?.cancel();
    _notificationTapSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionsStatus();
      _checkProStatus();
      _refreshAlerts();
    } else if (state == AppLifecycleState.paused) {
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString('last_active_time', DateTime.now().toUtc().toIso8601String());
      });
    }
  }

  Future<void> _checkProStatus() async {
    final pro = await _proService.isUserPro();
    if (mounted) {
      setState(() {
        _isPro = pro;
      });
    }

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId != null) {
      try {
        final profile = await Supabase.instance.client
            .from('profiles')
            .select('referral_code, referral_count, points, global_expires_at, username, referred_by')
            .eq('id', userId)
            .maybeSingle();

        if (profile != null && mounted) {
          String? referralCode = profile['referral_code'];
          if (referralCode == null || referralCode.isEmpty) {
            final username = profile['username'] ?? _user?.userMetadata?['username'] ?? 'FXH';
            referralCode = _generateReferralCode(username);
            try {
              await Supabase.instance.client
                  .from('profiles')
                  .update({'referral_code': referralCode})
                  .eq('id', userId);
            } catch (saveErr) {
              debugPrint('Error auto-generating referral code: $saveErr');
            }
          }

          setState(() {
            _userReferralCode = referralCode;
            _userPoints = profile['points'] ?? 0;
            _proExpiresAt = profile['global_expires_at'] != null ? DateTime.parse(profile['global_expires_at']) : null;
            _referredBy = profile['referred_by'];
          });
        } else if (profile == null && mounted) {
          final user = Supabase.instance.client.auth.currentUser;
          final metadata = user?.userMetadata;
          final username = metadata?['username'] as String? ?? 'FXH Trader';
          final avatarIndex = metadata?['avatar_index'] as int? ?? 0;
          final traderType = metadata?['trader_type'] as String? ?? 'retail';
          final referralCode = _generateReferralCode(username);

          try {
            await Supabase.instance.client.from('profiles').insert({
              'id': userId,
              'username': username,
              'avatar_index': avatarIndex,
              'referral_code': referralCode,
              'trader_type': traderType,
              'alert_mode': traderType == 'smc' ? 'advanced' : 'simple',
              'points': 0,
            });
            _checkProStatus();
          } catch (dbErr) {
            debugPrint('Error self-healing missing user profile: $dbErr');
          }
        }
      } catch (e) {
        debugPrint('Error querying user referral info: $e');
      }
    }
  }

  String _generateReferralCode(String username) {
    final clean = username.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final prefix = clean.length >= 3 ? clean.substring(0, 3) : '${clean}FXH'.substring(0, 3);
    final randomSuffix = (DateTime.now().microsecondsSinceEpoch % 1000).toString().padLeft(3, '7');
    return '$prefix$randomSuffix';
  }

  Future<void> _checkPermissionsStatus() async {
    if (kIsWeb) {
      final authorized = await NotificationService.isWebPushAuthorized();
      if (mounted) {
        setState(() {
          _notificationPermissionGranted = authorized;
          _batteryOptimizationIgnored = true;
        });
      }
      return;
    }
    final notificationStatus = await Permission.notification.status;
    final batteryStatus = await Permission.ignoreBatteryOptimizations.status;
    final inDnd = await NotificationService.isDeviceInDnd();
    if (mounted) {
      setState(() {
        _notificationPermissionGranted = notificationStatus.isGranted;
        _batteryOptimizationIgnored = batteryStatus.isGranted;
        _deviceInDnd = inDnd;
      });
    }
  }

  Future<void> _loadSettingsToggles() async {
    final prefs = await SharedPreferences.getInstance();
    final dndActive = await NotificationService.isDndOverrideActive();
    if (mounted) {
      setState(() {
        _dndOverrideEnabled = dndActive;
        _pushNotificationsEnabled = prefs.getBool('push_notifications_enabled') ?? true;
        _vibrationEnabled = prefs.getBool('vibration_enabled') ?? true;
        _soundEffectsEnabled = prefs.getBool('sound_effects_enabled') ?? true;

        _quietHoursEnabled = prefs.getBool('quiet_hours_enabled') ?? false;
        final startHour = prefs.getInt('quiet_hours_start_hour') ?? 22;
        final startMin = prefs.getInt('quiet_hours_start_min') ?? 0;
        final endHour = prefs.getInt('quiet_hours_end_hour') ?? 6;
        final endMin = prefs.getInt('quiet_hours_end_min') ?? 0;
        _quietHoursStart = TimeOfDay(hour: startHour, minute: startMin);
        _quietHoursEnd = TimeOfDay(hour: endHour, minute: endMin);
      });
    }
  }

  Future<void> _shareAlertSetup(AlertModel alert) async {
    final isPro = await _proService.isUserPro();
    final String watermark = isPro ? '' : 'Set on FXH Forex & Crypto Alerts';

    final String symbolCode = alert.symbol;
    final symbolInfo = _allSymbols.firstWhere(
      (s) => s['symbol'] == symbolCode,
      orElse: () => _initialPairs.firstWhere(
        (s) => s['symbol'] == symbolCode,
        orElse: () => <String, dynamic>{
          'name': symbolCode,
          'short': symbolCode,
          'cat': 'Forex Majors',
        },
      ),
    );
    final String displayName = (symbolInfo['name'] as String?) ?? symbolCode;
    final String shortCode = (symbolInfo['short'] as String?) ?? symbolCode;
    final String category = (symbolInfo['cat'] as String?) ?? 'Forex Majors';
    final Color catColor = kCategoryColor[category] ?? kBrandYellow;

    final card = Container(
      width: 380,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF161616), Color(0xFF242424)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: catColor, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                displayName,
                style: const TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
                ),
                child: Text(
                  shortCode,
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: catColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(color: Color(0xFF333333), height: 1),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'DIRECTION',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.grey,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: (alert.alertType == 'ABOVE' ? kSuccess : kRedAccent).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      alert.alertType == 'ABOVE' ? 'ABOVE ▲' : 'BELOW ▼',
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: alert.alertType == 'ABOVE' ? kSuccess : kRedAccent,
                      ),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'TARGET LEVEL',
                    style: TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.grey,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    MarketStreamService.formatPrice(alert.symbol, alert.targetPrice),
                    style: const TextStyle(
                      fontFamily: 'sans-serif',
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (alert.alertNote != null && alert.alertNote!.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(color: Color(0xFF333333), height: 1),
            const SizedBox(height: 16),
            const Text(
              'SMC STRUCTURE & BIAS',
              style: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: Colors.grey,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              alert.alertNote!,
              style: const TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 13,
                color: Colors.white70,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 24),
          const Divider(color: Color(0xFF333333), height: 1),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'FXH FOREX & CRYPTO ALERTS',
                style: TextStyle(
                  fontFamily: 'sans-serif',
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey,
                  letterSpacing: 1.0,
                ),
              ),
              if (watermark.isNotEmpty)
                Text(
                  'FREE TIER',
                  style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade600,
                    letterSpacing: 1.0,
                  ),
                )
              else
                Row(
                  children: [
                    Icon(Icons.stars_rounded, color: kBrandYellow, size: 12),
                    const SizedBox(width: 4),
                    Text(
                      'PRO MEMBER',
                      style: TextStyle(
                        fontFamily: 'sans-serif',
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: kBrandYellow,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );

    try {
      final bytes = await _screenshotController.captureFromWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(380, 420), devicePixelRatio: 3.0),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Material(
              color: Colors.transparent,
              child: Center(child: card),
            ),
          ),
        ),
        delay: const Duration(milliseconds: 200),
      );

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'fxh_alert_${alert.symbol}.png',
            ),
          ],
          text: 'My alert setup on FXH Forex & Crypto Alerts!',
        ),
      );
    } catch (e) {
      debugPrint('Error sharing alert card: $e');
    }
  }

  Future<void> _exportHistoryCSV(List<AlertModel> alerts) async {
    final isPro = await _proService.isUserPro();
    if (!isPro) {
      if (mounted) {
        _showProUpsellSheet(context);
      }
      return;
    }

    final StringBuffer csv = StringBuffer();
    csv.writeln('ID,Symbol,Target Price,Type,Status,Note,Triggered At,Created At');
    for (final a in alerts) {
      csv.writeln(
        '${a.id},${a.symbol},${a.targetPrice},${a.alertType},${a.status},"${a.alertNote ?? ''}",${a.triggeredAt ?? ''},${a.createdAt}',
      );
    }

    try {
      final csvBytes = Uint8List.fromList(utf8.encode(csv.toString()));
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              csvBytes,
              mimeType: 'text/csv',
              name: 'fxh_alerts_history.csv',
            ),
          ],
          text: 'FXH Forex & Crypto Alerts History Logs Export',
        ),
      );
    } catch (e) {
      debugPrint('Error exporting CSV: $e');
    }
  }

  void _duplicateAlert(AlertModel alert) {
    final asset = _allSymbols.firstWhere(
      (s) => s['symbol'] == alert.symbol,
      orElse: () => {
        'symbol': alert.symbol,
        'name': alert.symbol,
        'short': alert.symbol,
        'cat': 'Forex Majors',
      },
    );
    setState(() {
      _selectedAssetForAlert = asset;
      _selectedPriceForAlert = alert.targetPrice;
      _selectedNoteForAlert = alert.alertNote;
      _selectedDirectionForAlert = alert.alertType;
      _selectedIndex = 2;
    });
    _updatePersistentSubscriptions();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Alert details pre-filled. Customize price and save!')),
    );
  }

  void _showOnboardingTutorial() {
    setState(() {
      _selectedIndex = 0;
    });

    Future.delayed(const Duration(milliseconds: 400), () {
      if (!mounted) return;

      targets.clear();
      targets.add(
        TargetFocus(
          identify: "Target Feed",
          keyTarget: _feedKey,
          alignSkip: Alignment.topRight,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "feed_title".tr(),
                      style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "feed_desc".tr(),
                      style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => controller.next(),
                        style: TextButton.styleFrom(
                          backgroundColor: kBrandYellow,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          "next_step".tr(),
                          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                      ),
                    ),
                  ],
                );
              },
            )
          ],
        ),
      );
      targets.add(
        TargetFocus(
          identify: "Target Create",
          keyTarget: _createKey,
          alignSkip: Alignment.topRight,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "create_title".tr(),
                      style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "create_desc".tr(),
                      style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => controller.next(),
                        style: TextButton.styleFrom(
                          backgroundColor: kBrandYellow,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          "next_step".tr(),
                          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                      ),
                    ),
                  ],
                );
              },
            )
          ],
        ),
      );
      targets.add(
        TargetFocus(
          identify: "Target Alerts",
          keyTarget: _alertsKey,
          alignSkip: Alignment.topRight,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "history_title".tr(),
                      style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "history_desc".tr(),
                      style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => controller.next(),
                        style: TextButton.styleFrom(
                          backgroundColor: kBrandYellow,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          "next_step".tr(),
                          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                      ),
                    ),
                  ],
                );
              },
            )
          ],
        ),
      );
      targets.add(
        TargetFocus(
          identify: "Target Settings",
          keyTarget: _settingsKey,
          alignSkip: Alignment.topRight,
          contents: [
            TargetContent(
              align: ContentAlign.top,
              builder: (context, controller) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "tutorial_title".tr(),
                      style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 20),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "tutorial_desc".tr(),
                      style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => controller.next(),
                        style: TextButton.styleFrom(
                          backgroundColor: kBrandYellow,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(
                          "get_started".tr(),
                          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                      ),
                    ),
                  ],
                );
              },
            )
          ],
        ),
      );

      late final TutorialCoachMark tutorial;
      tutorial = TutorialCoachMark(
        targets: targets,
        colorShadow: Colors.black.withValues(alpha: 0.85),
        hideSkip: false,
        textSkip: "SKIP TUTORIAL",
        textStyleSkip: GoogleFonts.poppins(
          color: kBrandYellow,
          fontWeight: FontWeight.w800,
          fontSize: 13,
          letterSpacing: 0.5,
        ),
        onClickOverlay: (target) => tutorial.next(),
        beforeFocus: (target) async {
          if (target.identify == "Target Feed") {
            setState(() => _selectedIndex = 1);
            await Future.delayed(const Duration(milliseconds: 150));
          } else if (target.identify == "Target Create") {
            setState(() => _selectedIndex = 2);
            await Future.delayed(const Duration(milliseconds: 150));
          } else if (target.identify == "Target Alerts") {
            setState(() => _selectedIndex = 3);
            await Future.delayed(const Duration(milliseconds: 150));
          } else if (target.identify == "Target Settings") {
            setState(() => _selectedIndex = 4);
            await Future.delayed(const Duration(milliseconds: 150));
          }
        },
        onFinish: () async {
          final prefs = await SharedPreferences.getInstance();
          final userId = _user?.id;
          final key = userId != null ? 'has_seen_dashboard_tutorial_$userId' : 'has_seen_dashboard_tutorial';
          await prefs.setBool(key, true);
          if (mounted) {
            setState(() => _selectedIndex = 0);
          }
        },
        onSkip: () {
          SharedPreferences.getInstance().then((prefs) {
            final userId = _user?.id;
            final key = userId != null ? 'has_seen_dashboard_tutorial_$userId' : 'has_seen_dashboard_tutorial';
            prefs.setBool(key, true);
          });
          if (mounted) {
            setState(() => _selectedIndex = 0);
          }
          return true;
        },
      );

      tutorial.show(context: context);
    });
  }

  Future<void> _updateSettingToggle(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    setState(() {
      if (key == 'push_notifications_enabled') {
        _pushNotificationsEnabled = value;
      } else if (key == 'vibration_enabled') {
        _vibrationEnabled = value;
      } else if (key == 'sound_effects_enabled') {
        _soundEffectsEnabled = value;
      }
    });
  }

  String _timeGreeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good Morning,';
    if (h < 17) return 'Good Afternoon,';
    return 'Good Evening,';
  }

  String _formattedWeekday() {
    const days = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    return days[DateTime.now().weekday % 7];
  }

  String _formattedDay() => DateTime.now().day.toString();

  String _formattedMonth() {
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    final now = DateTime.now();
    return '${months[now.month - 1]} ${now.year}';
  }

  String _displayName() {
    try {
      if (_user?.email == 'jasielabah@gmail.com') {
        return 'Fxhitman';
      }
      final metaUsername = _user?.userMetadata?['username'];
      if (metaUsername != null && metaUsername.toString().isNotEmpty) {
        return metaUsername.toString();
      }
      return _user?.userMetadata?['full_name'] ?? 'Fxhitman';
    } catch (_) {
      return 'Fxhitman';
    }
  }

  int _avatarIndex() {
    try {
      final index = _user?.userMetadata?['avatar_index'];
      if (index is int) return index.clamp(0, kPresetAvatars.length - 1);
      if (index is String) return (int.tryParse(index) ?? 0).clamp(0, kPresetAvatars.length - 1);
      return 0;
    } catch (_) {
      return 0;
    }
  }

  String _userEmail() {
    return _user?.email ?? 'premium_user@fxh.ai';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LocalizationService.languageNotifier,
      builder: (context, lang, _) {
        return Stack(
          children: [
            Scaffold(
              backgroundColor: kBgBase,
              body: SafeArea(
                child: IndexedStack(
                  index: _selectedIndex,
                  children: [
                    // 0: Home
                    _buildDashboardContent(),
                    // 1: Live Feed
                    LiveFeedScreen(
                      onAssetSelectedForAlert: (pair) {
                        if (pair['_action'] == 'open_chart') {
                          final String symbol = pair['symbol'] as String? ?? '';
                          final String displayName = (pair['name'] as String?) ?? (pair['display_name'] as String?) ?? symbol;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChartScreen(
                                symbol: symbol,
                                displayName: displayName,
                                isPro: _isPro,
                                onShowProUpsell: () => _showProUpsellSheet(context),
                              ),
                            ),
                          );
                          return;
                        }
                        setState(() {
                          _selectedAssetForAlert = pair;
                          _selectedIndex = 2;
                        });
                        _updatePersistentSubscriptions();
                      },
                      onShowProUpsell: () => _showProUpsellSheet(context),
                    ),
                    // 2: Create Alert
                    CreateAlertPage(
                      isActiveTab: _selectedIndex == 2,
                      initialAsset: _selectedAssetForAlert,
                      initialPrice: _selectedPriceForAlert,
                      initialNote: _selectedNoteForAlert,
                      initialDirection: _selectedDirectionForAlert,
                      allSymbols: _allSymbols,
                      initialPairs: _initialPairs,
                      allAlerts: _allAlerts,
                      isPro: _isPro,
                      alertsRepo: _alertsRepo,
                      proService: _proService,
                      onShowProUpsell: () => _showProUpsellSheet(context),
                      onAlertCreated: () {
                        _alertsSearchController.clear();
                        setState(() {
                          _selectedAssetForAlert = null;
                          _selectedPriceForAlert = null;
                          _selectedNoteForAlert = null;
                          _selectedDirectionForAlert = null;
                          _alertsFilter = 'ACTIVE';
                          _alertsSearchQuery = '';
                          _selectedIndex = 3;
                        });
                        _refreshAlerts();
                      },
                      onAssetChanged: (asset) {
                        setState(() {
                          _selectedAssetForAlert = asset;
                        });
                        _updatePersistentSubscriptions();
                      },
                    ),
                    // 3: Alerts & History
                    _buildAlertsPage(),
                    // 4: Settings
                    _buildSettingsPage(),
                  ],
                ),
              ),
              bottomNavigationBar: _buildBottomNav(),
            ),
            if (_isOffline) _buildOfflineOverlay(),
          ],
        );
      },
    );
  }

  Widget _buildDashboardContent() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildHeader(),
          ),
          const SizedBox(height: 36),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildGreeting(),
          ),
          const SizedBox(height: 32),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildSetupCheckBanner(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildDndUpsellBanner(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildStatCards(),
          ),
          const SizedBox(height: 36),
          _buildMarketDataSection(),
          const SizedBox(height: 36),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: _buildActiveAlertsSection(),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  Widget _buildDndUpsellBanner() {
    if (_isPro || !_deviceInDnd || !_hasAlertsAtRisk) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: kBgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kBrandYellow.withValues(alpha: 0.5), width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: kBrandYellow.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.do_not_disturb_on_total_silence_rounded,
                    color: kBrandYellow,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Do Not Disturb is silencing your alerts',
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: kTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Your phone is in Do Not Disturb, so alerts will not make a sound — '
              'even when your price target is hit.\n\n'
              'Pro traders can override Do Not Disturb and still get woken.',
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: kTextSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => _showProUpsellSheet(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kBrandYellow,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  'UPGRADE TO OVERRIDE DND',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSetupCheckBanner() {
    if (kIsWeb) {
      if (_notificationPermissionGranted) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: kBgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: kBrandYellow.withValues(alpha: 0.5),
              width: 1.5,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: kBrandYellow.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.notifications_active_rounded,
                      color: kBrandYellow,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'iPhone & Web Push Setup',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: kTextPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '1. On iPhone Safari, tap Share → "Add to Home Screen" and open FXH from your Home Screen.\n'
                '2. Tap the button below to enable lock-screen push alerts.',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: kTextSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  onPressed: () async {
                    final token = await NotificationService.requestWebPushToken();
                    if (!mounted) return;
                    if (token != null) {
                      setState(() {
                        _notificationPermissionGranted = true;
                      });
                      await _updateFCMTokenForActiveAlerts();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Lock-screen push enabled! Tap "Test 4s Lock-Screen Alert" in Settings to test.'),
                          backgroundColor: kSuccess,
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('On iPhone, open FXH from your Home Screen icon (Share → Add to Home Screen) then allow Notifications.'),
                          backgroundColor: kRedAccent,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kBrandYellow,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    'ENABLE LOCK-SCREEN PUSH ALERTS',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_notificationPermissionGranted && _batteryOptimizationIgnored) {
      return const SizedBox.shrink();
    }

    final hasNoNotification = !_notificationPermissionGranted;
    final hasNoBattery = !_batteryOptimizationIgnored;

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: kBgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: kRedAccent.withValues(alpha: 0.5),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: kRedAccent.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    color: kRedAccent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Critical Alerts Setup Required',
                    style: GoogleFonts.poppins(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: kTextPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Your device settings are preventing real-time background alerts:',
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: kTextSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            if (hasNoNotification)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.circle, size: 6, color: kRedAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Push notification permission is disabled.',
                        style: GoogleFonts.poppins(fontSize: 12, color: kTextSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            if (hasNoBattery)
              Row(
                children: [
                  const Icon(Icons.circle, size: 6, color: kRedAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Battery optimization is killing background tasks.',
                      style: GoogleFonts.poppins(fontSize: 12, color: kTextSecondary),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => TroubleshootingScreen(
                        onReplayTutorial: _showOnboardingTutorial,
                      ),
                    ),
                  ).then((_) => _checkPermissionsStatus());
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kRedAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                child: Text(
                  'FIX SETTINGS NOW',
                  style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineOverlay() {
    return Material(
      color: Colors.transparent,
      child: Container(
        color: Colors.black.withValues(alpha: 0.95),
        width: double.infinity,
        height: double.infinity,
        child: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 40),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: kRedAccent.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.cloud_off_rounded, color: kRedAccent, size: 64),
                      ),
                      const SizedBox(height: 32),
                      Text(
                        'Connection Lost',
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: kTextPrimary,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Your connection to FXH Forex & Crypto Alerts was interrupted. Check your internet settings.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          color: kTextMuted,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 48),
                      SizedBox(
                        width: 200,
                        child: ElevatedButton(
                          onPressed: () {
                            MarketStreamService.instance.initialize();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kTextPrimary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            elevation: 0,
                          ),
                          child: Text(
                            'RECONNECT',
                            style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Center(
                  child: TextButton(
                    onPressed: () => SystemNavigator.pop(),
                    child: Text(
                      'EXIT APPLICATION',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: kTextMuted,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              transitionBuilder: (child, animation) => _verticalCubeTransition(child, animation),
              child: Text(
                '${_formattedWeekday()} ${_formattedDay()}',
                key: ValueKey<String>('${_formattedWeekday()} ${_formattedDay()}'),
                style: GoogleFonts.montserrat(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              transitionBuilder: (child, animation) => _verticalCubeTransition(child, animation),
              child: Text(
                _formattedMonth(),
                key: ValueKey<String>(_formattedMonth()),
                style: GoogleFonts.montserrat(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: kTextMuted,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ],
        ),
        GestureDetector(
          onTap: () {
            setState(() => _selectedIndex = 4);
          },
          child: Stack(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: kPresetAvatars[_avatarIndex()].color,
                ),
                child: Icon(
                  kPresetAvatars[_avatarIndex()].icon,
                  size: 28,
                  color: Colors.white,
                ),
              ),
              Positioned(
                bottom: 2,
                right: 2,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: kSuccess,
                    shape: BoxShape.circle,
                    border: Border.all(color: kBgBase, width: 2.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGreeting() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          transitionBuilder: (child, animation) => _verticalCubeTransition(child, animation),
          child: Text(
            _timeGreeting(),
            key: ValueKey<String>(_timeGreeting()),
            style: GoogleFonts.montserrat(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: kTextPrimary,
              letterSpacing: -1.0,
              height: 1.05,
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '${_displayName()}!',
              style: GoogleFonts.montserrat(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                color: kBrandYellow,
                letterSpacing: -1.0,
                height: 1.05,
              ),
            ),
            if (_isPro) ...[
              const SizedBox(width: 8),
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kBrandYellow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'PRO',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Colors.black,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildStatCards() {
    final alerts = _allAlerts;
    final activeCount = alerts.where((a) => a.status == 'active' || a.status == 'nearing').length.toString();
    final triggeredCount = alerts.where((a) => a.status == 'triggered' || a.status == 'dismissed').length.toString();
    final connectedCount = MarketStreamService.instance.totalConnectedCount.toString();

    return Row(
      children: [
        Expanded(
          child: _buildStatCard(
            label: 'Active',
            value: activeCount,
            icon: Icons.radio_button_on_rounded,
            iconColor: kSuccess,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            label: 'Triggered',
            value: triggeredCount,
            icon: Icons.bolt_rounded,
            iconColor: kBrandYellow,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            label: 'Connected',
            value: connectedCount,
            icon: Icons.cable_rounded,
            iconColor: kRedAccent,
          ),
        ),
      ],
    );
  }

  Widget _buildStatCard({
    required String label,
    required String value,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: kBorderMuted, width: 1),
      ),
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: GoogleFonts.montserrat(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: kTextPrimary,
              height: 1.0,
              letterSpacing: -1.0,
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: kTextMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Featured Forex, Gold, Indices, Futures & Crypto Market Data Carousel ──
  static const List<Map<String, dynamic>> _initialPairs = [
    {'symbol': 'frxXAUUSD', 'name': 'Gold / US Dollar',      'short': 'XAU/USD', 'price': '', 'change': '', 'up': true},
    {'symbol': 'DX-Y.NYB',  'name': 'US Dollar Index',       'short': 'DXY',     'price': '', 'change': '', 'up': true},
    {'symbol': 'OTC_NDX',   'name': 'US Tech 100',           'short': 'NAS100',  'price': '', 'change': '', 'up': true},
    {'symbol': 'OTC_DJI',   'name': 'Wall Street 30',        'short': 'US30',    'price': '', 'change': '', 'up': true},
    {'symbol': 'NQ=F',      'name': 'E-Mini Nasdaq Futures', 'short': 'NQ1!',    'price': '', 'change': '', 'up': true},
    {'symbol': 'ES=F',      'name': 'E-Mini S&P 500 Futures','short': 'ES1!',    'price': '', 'change': '', 'up': true},
    {'symbol': 'CL=F',      'name': 'WTI Crude Oil Futures', 'short': 'WTI',     'price': '', 'change': '', 'up': true},
    {'symbol': 'frxEURUSD', 'name': 'EUR / USD',             'short': 'EUR/USD', 'price': '', 'change': '', 'up': true},
    {'symbol': 'frxGBPUSD', 'name': 'GBP / USD',             'short': 'GBP/USD', 'price': '', 'change': '', 'up': false},
    {'symbol': 'frxUSDJPY', 'name': 'USD / JPY',             'short': 'USD/JPY', 'price': '', 'change': '', 'up': true},
    {'symbol': 'frxGBPJPY', 'name': 'GBP / JPY',             'short': 'GBP/JPY', 'price': '', 'change': '', 'up': true},
    {'symbol': 'BTCUSDT',   'name': 'Bitcoin / USDT',        'short': 'BTC/USD', 'price': '', 'change': '', 'up': true},
    {'symbol': 'ETHUSDT',   'name': 'Ethereum / USDT',       'short': 'ETH/USD', 'price': '', 'change': '', 'up': true},
    {'symbol': 'SOLUSDT',   'name': 'Solana / USDT',         'short': 'SOL/USD', 'price': '', 'change': '', 'up': true},
  ];

  Widget _buildMarketDataSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                'Market Data',
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: kTextPrimary,
                  letterSpacing: -0.4,
                ),
              ),
              GestureDetector(
                onTap: () => setState(() => _selectedIndex = 1),
                child: Text(
                  'View All',
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kRedAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 160,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            children: [
              ..._pairs.map((p) => _buildPairCard(p)),
              _buildViewAllCard(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPairCard(Map<String, dynamic> pair) {
    final bool isUp = pair['up'] as bool? ?? true;
    final Color changeColor = isUp ? kSuccess : kRedAccent;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedAssetForAlert = pair;
          _selectedIndex = 2;
        });
        _updatePersistentSubscriptions();
      },
      child: Container(
        width: 138,
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: kBgSurface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: kBorderMuted, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              (pair['short'] as String?) ?? (pair['symbol'] as String?) ?? '',
              style: GoogleFonts.montserrat(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: kTextPrimary,
                letterSpacing: -0.5,
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (pair['name'] as String?) ?? (pair['display_name'] as String?) ?? 'Unknown',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 10,
                    color: kTextMuted,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ((pair['price']?.toString() ?? '').isNotEmpty)
                      ? pair['price'].toString()
                      : '---',
                  style: GoogleFonts.montserrat(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: kTextPrimary,
                    letterSpacing: -0.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      isUp ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                      size: 12,
                      color: changeColor,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      ((pair['change'] as String?) ?? '').isNotEmpty ? (pair['change'] as String) : '---',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: changeColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewAllCard() {
    return GestureDetector(
      onTap: () => setState(() => _selectedIndex = 1),
      child: Container(
        width: 100,
        margin: const EdgeInsets.only(right: 4),
        decoration: BoxDecoration(
          color: kBgSurface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: kBorderMuted, width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kRedAccent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.arrow_forward_rounded,
                color: kRedAccent,
                size: 22,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'View All',
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: kRedAccent,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Active Alerts Section ────────────────────────────────────────────────
  Widget _buildActiveAlertsSection() {
    final alerts = _allAlerts;
    final activeAlerts = alerts.where((a) => a.status != 'triggered' && a.status != 'dismissed').toList();
    final List<AlertModel> sortedAlerts = List<AlertModel>.from(activeAlerts);
    sortedAlerts.sort((a, b) {
      int getPriority(String status) {
        switch (status) {
          case 'nearing': return 0;
          case 'active': return 1;
          case 'paused': return 2;
          default: return 3;
        }
      }
      final pA = getPriority(a.status);
      final pB = getPriority(b.status);
      if (pA != pB) return pA.compareTo(pB);
      return b.createdAt.compareTo(a.createdAt);
    });
    final visibleAlerts = sortedAlerts.take(2).toList();
    final int overflow = activeAlerts.length - visibleAlerts.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Active Alerts',
              style: GoogleFonts.poppins(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: kSuccess,
                letterSpacing: -0.4,
              ),
            ),
            if (activeAlerts.length > 1)
              GestureDetector(
                onTap: () => setState(() => _selectedIndex = 3),
                child: Text(
                  'Show All',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        if (activeAlerts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
            decoration: BoxDecoration(
              color: kBgSurface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: kBorderMuted, width: 1),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.radar_rounded,
                  size: 44,
                  color: kTextMuted.withValues(alpha: 0.35),
                ),
                const SizedBox(height: 12),
                Text(
                  'No active alerts',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kTextMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Active Forex, Gold & Crypto price triggers will appear here',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: kTextMuted.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),

        ...visibleAlerts.map((alert) => _buildTriggeredAlertCard(alert)),

        if (overflow > 0) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => setState(() => _selectedIndex = 3),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: kSuccess.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: kSuccess.withValues(alpha: 0.2),
                  width: 1,
                ),
              ),
              child: Center(
                child: Text(
                  'Show All ($overflow more) →',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: kSuccess,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTriggeredAlertCard(AlertModel alert) {
    final String condition = alert.alertType;
    String status = alert.status;
    final double livePrice = _lastPrices[alert.symbol] ?? 0;

    if (status == 'active' && livePrice > 0 && alert.targetPrice > 0) {
      final double diff = (alert.targetPrice - livePrice).abs();
      if ((diff / alert.targetPrice) < 0.01) status = 'nearing';
    }

    final bool isPaused = status == 'paused';
    final bool isTriggered = status == 'triggered' || status == 'dismissed';
    final bool isDismissed = status == 'dismissed' || (isTriggered && _dismissedAlertIds.contains(alert.id));
    final bool isEditing = _editingAlertId == alert.id;

    // Direction Badge Color (Section 3.4 of Blueprint)
    final Color accentColor = condition == 'ABOVE'
        ? const Color(0xFF2ECC71)
        : condition == 'BELOW'
            ? const Color(0xFFFF4C29)
            : kBrandYellow;

    final String badgeLabel = isTriggered
        ? isDismissed ? 'DISMISSED' : 'TRIGGERED'
        : status == 'nearing'
            ? 'NEARING'
            : isPaused
                ? 'PAUSED'
                : 'ACTIVE';

    final Color badgeColor = isTriggered
        ? (isDismissed ? kTextMuted : kBrandYellow)
        : status == 'nearing'
            ? kBrandYellow
            : isPaused
                ? kTextMuted
                : kSuccess;

    final String symbolCode = alert.symbol;
    final symbolInfo = _allSymbols.firstWhere(
      (s) => s['symbol'] == symbolCode,
      orElse: () => _initialPairs.firstWhere(
        (s) => s['symbol'] == symbolCode,
        orElse: () => <String, dynamic>{
          'name': symbolCode,
          'short': symbolCode,
          'cat': 'Forex Majors',
        },
      ),
    );
    final String displayName = (symbolInfo['name'] as String?) ?? symbolCode;
    final String shortCode = (symbolInfo['short'] as String?) ?? symbolCode;
    final String category = (symbolInfo['cat'] as String?) ?? 'Forex Majors';
    final Color catColor = kCategoryColor[category] ?? kBrandYellow;

    if (isEditing) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: kBgSurface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: Colors.blueAccent.withValues(alpha: 0.5),
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Edit Alert',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: kTextPrimary,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: catColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
                  ),
                  child: Text(
                    shortCode,
                    style: GoogleFonts.montserrat(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: catColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'TARGET TRIGGER PRICE',
              style: GoogleFonts.poppins(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: kTextMuted,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _editPriceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: GoogleFonts.montserrat(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: kTextPrimary,
                letterSpacing: -0.3,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: kBorderMuted, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.blueAccent, width: 1.5),
                ),
                fillColor: kBgBase,
                filled: true,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'ALERT / SMC NOTES',
              style: GoogleFonts.poppins(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: kTextMuted,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _editNoteController,
              maxLines: null,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: kTextPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: kBorderMuted, width: 1),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Colors.blueAccent, width: 1.5),
                ),
                fillColor: kBgBase,
                filled: true,
                hintText: 'Add notes...',
                hintStyle: GoogleFonts.poppins(fontSize: 12, color: kTextMuted),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() => _editingAlertId = null);
                    },
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: const BorderSide(color: kRedAccent, width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      minimumSize: const Size(0, 48),
                    ),
                    child: Text(
                      'CANCEL',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        color: kRedAccent,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      final scaffoldMessenger = ScaffoldMessenger.of(context);
                      final double? parsedPrice = double.tryParse(_editPriceController!.text.trim());
                      if (parsedPrice == null) {
                        scaffoldMessenger.showSnackBar(
                          const SnackBar(content: Text('Please enter a valid price'), backgroundColor: kRedAccent),
                        );
                        return;
                      }
                      final String? noteText = _editNoteController!.text.trim().isNotEmpty
                          ? _editNoteController!.text.trim()
                          : null;

                      try {
                        await _alertsRepo.updateAlertPriceAndNote(alert.id, parsedPrice, noteText);
                        await _refreshAlerts();

                        final now = DateTime.now();
                        final timestampStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                        await _saveEditedTimestamp(alert.id, timestampStr);

                        setState(() => _editingAlertId = null);

                        scaffoldMessenger.showSnackBar(
                          const SnackBar(content: Text('Alert updated successfully!'), backgroundColor: kSuccess),
                        );
                      } catch (e) {
                        scaffoldMessenger.showSnackBar(
                          SnackBar(content: Text('Error updating alert: $e'), backgroundColor: kRedAccent),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: kSuccess,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      minimumSize: const Size(0, 48),
                    ),
                    child: Text(
                      'SAVE',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    // Triggered Alert Card Highlight: Section 3.4 specifies:
    // When status == 'triggered' (and not yet dismissed), highlight card border with Color(0xFFF9C436) (1.5px)
    final bool isRingingTriggered = isTriggered && !isDismissed;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isRingingTriggered
              ? const Color(0xFFF9C436)
              : status == 'nearing'
                  ? kBrandYellow.withValues(alpha: 0.5)
                  : kBorderMuted,
          width: isRingingTriggered ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDismissed ? kTextMuted : kTextPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: catColor.withValues(alpha: 0.3), width: 1),
                ),
                child: Text(
                  shortCode,
                  style: GoogleFonts.montserrat(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: catColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Direction Badge + Target Price + Status Badge Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (isDismissed ? kTextMuted : accentColor).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      condition == 'ABOVE'
                          ? Icons.trending_up_rounded
                          : Icons.trending_down_rounded,
                      size: 13,
                      color: isDismissed ? kTextMuted : accentColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      condition == 'ABOVE' ? 'ABOVE' : 'BELOW',
                      style: GoogleFonts.montserrat(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: isDismissed ? kTextMuted : accentColor,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                MarketStreamService.formatPrice(alert.symbol, alert.targetPrice),
                style: GoogleFonts.montserrat(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: isDismissed ? kTextMuted : kTextPrimary,
                  letterSpacing: -0.3,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (_editedTimestamps.containsKey(alert.id)) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: kTextMuted.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.edit_rounded, size: 8, color: kTextMuted),
                      const SizedBox(width: 4),
                      Text(
                        'Edited ${_editedTimestamps[alert.id]}',
                        style: GoogleFonts.poppins(
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                          color: kTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badgeLabel,
                  style: GoogleFonts.poppins(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (livePrice > 0 && !isTriggered)
            Row(
              children: [
                Icon(Icons.analytics_outlined, size: 12, color: kTextMuted),
                const SizedBox(width: 4),
                Text(
                  'CMP: ${MarketStreamService.formatPrice(alert.symbol, livePrice)}',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: kTextMuted,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.trending_flat_rounded,
                  size: 12,
                  color: status == 'nearing' ? kBrandYellow : kTextMuted,
                ),
                const SizedBox(width: 4),
                Text(
                  '${MarketStreamService.formatPrice(alert.symbol, (alert.targetPrice - livePrice).abs())} away',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: status == 'nearing' ? kBrandYellow : kTextMuted,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            )
          else if (isTriggered)
            Row(
              children: [
                Icon(Icons.alarm_on_rounded, size: 12, color: isRingingTriggered ? kBrandYellow : kTextMuted),
                const SizedBox(width: 4),
                Text(
                  'Triggered At: ${alert.triggeredAt != null ? "${alert.triggeredAt!.toLocal().hour.toString().padLeft(2, '0')}:${alert.triggeredAt!.toLocal().minute.toString().padLeft(2, '0')}" : "Matched"}',
                  style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted, fontWeight: FontWeight.w500),
                ),
              ],
            )
          else
            Row(
              children: [
                Icon(Icons.sync_disabled_rounded, size: 12, color: kTextMuted),
                const SizedBox(width: 4),
                Text(
                  isPaused ? 'Monitoring Paused' : 'Syncing Live Price...',
                  style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted, fontWeight: FontWeight.w500),
                ),
              ],
            ),

          if (alert.alertNote != null && alert.alertNote!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: kBgBase.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NOTES',
                    style: GoogleFonts.poppins(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: isDismissed ? kTextMuted : kBrandYellow,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    alert.alertNote!,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: isDismissed ? kTextMuted.withValues(alpha: 0.6) : kTextPrimary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),
          Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!isTriggered)
                    GestureDetector(
                      onTap: () async {
                        await _alertsRepo.updateAlertStatus(alert.id, isPaused ? 'active' : 'paused');
                        await _refreshAlerts();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: (isPaused ? kTextMuted : kSuccess).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: (isPaused ? kTextMuted : kSuccess).withValues(alpha: 0.2),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                              size: 16,
                              color: isPaused ? kTextMuted : kSuccess,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isPaused ? 'PAUSED' : 'ACTIVE',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: isPaused ? kTextMuted : kSuccess,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (isDismissed)
                    GestureDetector(
                      onTap: () {
                        final asset = _allSymbols.firstWhere(
                          (s) => s['symbol'] == alert.symbol,
                          orElse: () => {
                            'symbol': alert.symbol,
                            'name': alert.symbol,
                            'short': alert.symbol,
                            'cat': 'Forex Majors',
                          },
                        );
                        setState(() {
                          _dismissedAlertIds.remove(alert.id);
                          _selectedAssetForAlert = asset;
                          _selectedPriceForAlert = alert.targetPrice;
                          _selectedNoteForAlert = alert.alertNote;
                          _selectedDirectionForAlert = alert.alertType;
                          _selectedIndex = 2;
                        });
                        SharedPreferences.getInstance().then((prefs) {
                          prefs.setStringList('dismissed_alert_ids', _dismissedAlertIds.toList());
                        });
                        _updatePersistentSubscriptions();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: kSuccess.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: kSuccess.withValues(alpha: 0.2),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.refresh_rounded, color: kSuccess, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              'RESET',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: kSuccess,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    const SizedBox(),

                  if (!isDismissed)
                    GestureDetector(
                      onTap: _processingAlertIds.contains(alert.id)
                          ? null
                          : () async {
                              if (isTriggered) {
                                await _dismissAlert(alert);
                              } else {
                                await _deleteAlert(alert);
                              }
                            },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isTriggered
                              ? const Color(0xFFFF4C29)
                              : kRedAccent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isTriggered
                                ? const Color(0xFFFF4C29)
                                : kRedAccent.withValues(alpha: 0.2),
                            width: 1,
                          ),
                        ),
                        child: _processingAlertIds.contains(alert.id)
                            ? const SizedBox(
                                height: 11,
                                width: 11,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : Text(
                                isTriggered ? 'STOP ALARM' : 'REMOVE',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isTriggered ? Colors.white : kRedAccent,
                                  letterSpacing: 0.5,
                                ),
                              ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Divider(color: kBorderMuted, height: 1),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (!isTriggered)
                    Expanded(
                      child: TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _editingAlertId = alert.id;
                            _editPriceController = TextEditingController(text: alert.targetPrice.toString());
                            _editNoteController = TextEditingController(text: alert.alertNote ?? '');
                          });
                        },
                        icon: const Icon(Icons.edit_rounded, size: 16, color: Colors.blueAccent),
                        label: Text(
                          'EDIT',
                          style: GoogleFonts.poppins(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.blueAccent,
                            letterSpacing: 0.5,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _shareAlertSetup(alert),
                      icon: Icon(Icons.share_rounded, size: 16, color: kBrandYellow),
                      label: Text(
                        'SHARE',
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: kBrandYellow,
                          letterSpacing: 0.5,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _duplicateAlert(alert),
                      icon: const Icon(Icons.copy_all_rounded, size: 16, color: kSuccess),
                      label: Text(
                        'COPY',
                        style: GoogleFonts.poppins(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: kSuccess,
                          letterSpacing: 0.5,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                final symbolInfo = _allSymbols.firstWhere(
                  (s) => s['symbol'] == alert.symbol,
                  orElse: () => <String, dynamic>{'name': alert.symbol},
                );
                final String displayName = (symbolInfo['name'] as String?) ?? alert.symbol;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ChartScreen(
                      symbol: alert.symbol,
                      displayName: displayName,
                      targetPrice: alert.targetPrice,
                      alertType: alert.alertType,
                      isPro: _isPro,
                      onShowProUpsell: () => _showProUpsellSheet(context),
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.show_chart_rounded, size: 16, color: Colors.blueAccent),
              label: Text(
                'VIEW TECHNICAL CHART',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.blueAccent,
                  letterSpacing: 0.5,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blueAccent.withValues(alpha: 0.08),
                foregroundColor: Colors.blueAccent,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: Colors.blueAccent.withValues(alpha: 0.2),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Disclaimer: Educational tool only. Trading carries risk.',
            style: GoogleFonts.poppins(
              fontSize: 9,
              fontStyle: FontStyle.italic,
              color: kTextMuted.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Bottom Navigation ────────────────────────────────────────────────────
  Widget _buildBottomNav() {
    return Container(
      color: kBgBase,
      padding: const EdgeInsets.only(bottom: 12, top: 8),
      child: SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: kBgSurface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: kBorderMuted, width: 1),
          ),
          child: Row(
            children: [
              _buildNavItem(0, Icons.dashboard_rounded, 'Home'),
              _buildNavItem(1, Icons.analytics_rounded, 'Feed', key: _feedKey),
              _buildNavItem(2, Icons.add_circle_rounded, 'Create', key: _createKey),
              _buildNavItem(3, Icons.notifications_active_rounded, 'Alerts', key: _alertsKey),
              _buildNavItem(4, Icons.settings_rounded, 'Settings', key: _settingsKey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label, {Key? key}) {
    final bool isActive = _selectedIndex == index;
    final bool isCreate = index == 2;

    return Expanded(
      child: GestureDetector(
        key: key,
        onTap: () {
          setState(() {
            _selectedIndex = index;
            if (_selectedIndex != 1) {
              MarketStreamService.instance.setTransientSubscriptions([]);
            }
          });
        },
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: isCreate ? 32 : 24,
              color: isActive ? kBrandYellow : kTextMuted,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 10,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? kBrandYellow : kTextMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Alerts & History Page ──────────────────────────────────────────────────
  Widget _buildAlertsPage() {
    final alerts = _allAlerts;
    List<AlertModel> filtered;
    if (_alertsFilter == 'ACTIVE') {
      filtered = alerts.where((a) => a.status == 'active' || a.status == 'nearing' || a.status == 'paused').toList();
    } else if (_alertsFilter == 'TRIGGERED') {
      filtered = alerts.where((a) => a.status == 'triggered' || a.status == 'dismissed').toList();
    } else {
      filtered = List<AlertModel>.from(alerts);
    }

    if (_alertsFilter == 'TRIGGERED') {
      final isPro = _isPro;
      final limitDays = isPro ? 90 : 7;
      final cutoff = DateTime.now().subtract(Duration(days: limitDays));
      filtered = filtered.where((a) {
        final time = a.triggeredAt ?? a.createdAt;
        return time.isAfter(cutoff);
      }).toList();

      if (_selectedDateFilter != 'ALL') {
        final now = DateTime.now();
        filtered = filtered.where((a) {
          final time = a.triggeredAt ?? a.createdAt;
          if (_selectedDateFilter == 'TODAY') {
            return time.year == now.year && time.month == now.month && time.day == now.day;
          } else if (_selectedDateFilter == 'WEEK') {
            return now.difference(time).inDays <= 7;
          }
          return true;
        }).toList();
      }

      if (_selectedTagFilter != 'ALL') {
        filtered = filtered.where((a) {
          return a.alertNote != null && a.alertNote!.contains(_selectedTagFilter);
        }).toList();
      }
    }

    if (_alertsSearchQuery.isNotEmpty) {
      final q = _alertsSearchQuery.toLowerCase();
      filtered = filtered.where((a) {
        final sym = a.symbol.toLowerCase();
        final info = _allSymbols.firstWhere(
          (s) => s['symbol'] == a.symbol,
          orElse: () => _initialPairs.firstWhere(
            (s) => s['symbol'] == a.symbol,
            orElse: () => <String, dynamic>{},
          ),
        );
        final name = ((info['name'] ?? info['display_name'] ?? '') as String).toLowerCase();
        final short = ((info['short'] ?? '') as String).toLowerCase();
        return sym.contains(q) || name.contains(q) || short.contains(q);
      }).toList();
    }

    filtered.sort((a, b) {
      if (_alertsFilter == 'TRIGGERED') {
        final timeA = a.triggeredAt ?? a.createdAt;
        final timeB = b.triggeredAt ?? b.createdAt;
        return timeB.compareTo(timeA);
      }
      int getPriority(String status) {
        switch (status) {
          case 'triggered': return 0;
          case 'nearing': return 1;
          case 'active': return 2;
          case 'paused': return 3;
          default: return 4;
        }
      }
      final pA = getPriority(a.status);
      final pB = getPriority(b.status);
      if (pA != pB) return pA.compareTo(pB);
      return b.createdAt.compareTo(a.createdAt);
    });

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'My Alerts',
                style: GoogleFonts.montserrat(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                  letterSpacing: -1.0,
                ),
              ),
              if (_alertsFilter == 'TRIGGERED')
                IconButton(
                  icon: const Icon(Icons.download_rounded, color: kSuccess),
                  tooltip: 'Export CSV',
                  onPressed: () => _exportHistoryCSV(filtered),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _buildAlertFilters(),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: kBgSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kBorderMuted, width: 1),
            ),
            child: TextField(
              controller: _alertsSearchController,
              onChanged: (val) => setState(() => _alertsSearchQuery = val.trim()),
              style: GoogleFonts.poppins(fontSize: 14, color: kTextPrimary),
              decoration: InputDecoration(
                hintText: 'Search by asset name or symbol…',
                hintStyle: GoogleFonts.poppins(fontSize: 13, color: kTextMuted),
                prefixIcon: Icon(Icons.search_rounded, color: kTextMuted, size: 20),
                suffixIcon: _alertsSearchQuery.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear_rounded, color: kTextMuted, size: 18),
                        onPressed: () {
                          _alertsSearchController.clear();
                          setState(() => _alertsSearchQuery = '');
                        },
                      )
                    : null,
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (_alertsFilter == 'TRIGGERED') ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Date Range:', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.bold, color: kTextSecondary)),
                if (_selectedDateFilter != 'ALL')
                  GestureDetector(
                    onTap: () => setState(() => _selectedDateFilter = 'ALL'),
                    child: Text('Reset Filters', style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: kRedAccent)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                children: [
                  _dateFilterChip('ALL', 'All Time'),
                  const SizedBox(width: 8),
                  _dateFilterChip('TODAY', 'Today'),
                  const SizedBox(width: 8),
                  _dateFilterChip('WEEK', 'Last 7 Days'),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? _buildEmptyAlertsState()
                : ListView.builder(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 120),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) => _buildTriggeredAlertCard(filtered[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertFilters() {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          _filterChip('ACTIVE'),
          const SizedBox(width: 8),
          _filterChip('TRIGGERED'),
          const SizedBox(width: 8),
          _filterChip('ALL'),
        ],
      ),
    );
  }

  Widget _filterChip(String label) {
    final bool isActive = _alertsFilter == label;
    return GestureDetector(
      onTap: () => setState(() => _alertsFilter = label),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? kBrandYellow : kBgSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive ? kBrandYellow : kBorderMuted,
            width: 1.2,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
            color: isActive ? Colors.black : kTextMuted,
            letterSpacing: 0.2,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyAlertsState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.notifications_off_rounded, size: 64, color: kTextMuted.withValues(alpha: 0.2)),
          const SizedBox(height: 16),
          Text(
            'No ${_alertsFilter.toLowerCase()} alerts',
            style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600, color: kTextMuted),
          ),
        ],
      ),
    );
  }

  // ─── Settings Page ──────────────────────────────────────────────────────────
  Widget _buildSettingsPage() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'settings'.tr(),
                style: GoogleFonts.montserrat(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: kTextPrimary,
                  letterSpacing: -1.0,
                ),
              ),
              IconButton(
                icon: Icon(Icons.help_outline_rounded, color: kBrandYellow, size: 28),
                tooltip: 'Help & Support',
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => HelpSupportScreen(
                        isPro: _isPro,
                        onReplayTutorial: _showOnboardingTutorial,
                      ),
                    ),
                  ).then((_) => _checkPermissionsStatus());
                },
              ),
            ],
          ),
          const SizedBox(height: 32),

          GestureDetector(
            onTap: () => _showEditProfileSheet(context),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Row(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: kPresetAvatars[_avatarIndex()].color,
                    ),
                    child: Icon(
                      kPresetAvatars[_avatarIndex()].icon,
                      size: 28,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              _displayName(),
                              style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w700, color: kTextPrimary),
                            ),
                            if (_isPro) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: kBrandYellow,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'PRO',
                                  style: GoogleFonts.poppins(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          _userEmail(),
                          style: GoogleFonts.poppins(fontSize: 13, color: kTextMuted),
                        ),
                        if (_referredBy != null && _referredBy!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.link_rounded, size: 12, color: kSuccess),
                              const SizedBox(width: 4),
                              Text(
                                'Referred by: $_referredBy',
                                style: GoogleFonts.poppins(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: kSuccess,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: kBorderMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.edit_rounded, color: kBrandYellow, size: 16),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 32),
          _settingsSection('preferences'.tr(), [
            _buildThemeSelectionTile(),
            _settingsTile(
              Icons.notifications_rounded,
              'push_notifications'.tr(),
              'push_subtitle'.tr(),
              _pushNotificationsEnabled,
              onChanged: (v) => _updateSettingToggle('push_notifications_enabled', v),
            ),
            _settingsTile(
              Icons.vibration_rounded,
              'vibration'.tr(),
              'vibration_subtitle'.tr(),
              _vibrationEnabled,
              onChanged: (v) => _updateSettingToggle('vibration_enabled', v),
            ),
            _settingsTile(
              Icons.volume_up_rounded,
              'sound_effects'.tr(),
              'sound_subtitle'.tr(),
              _soundEffectsEnabled,
              onChanged: (v) => _updateSettingToggle('sound_effects_enabled', v),
            ),
            if (kIsWeb)
              _settingsActionTile(
                icon: Icons.phonelink_ring_rounded,
                title: 'Test 4s Lock-Screen Alert',
                subtitle: 'Tap, lock your iPhone immediately, and wait 4 seconds',
                color: kBrandYellow,
                onTap: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final token = await NotificationService.requestWebPushToken();
                  if (!mounted) return;
                  if (token == null) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Enable Notifications first (on iPhone, open FXH from Home Screen via Share → Add to Home Screen).'),
                        backgroundColor: kRedAccent,
                      ),
                    );
                    return;
                  }
                  setState(() => _notificationPermissionGranted = true);
                  await _updateFCMTokenForActiveAlerts();
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Lock your screen now! Sending test alert in 4 seconds...'),
                      backgroundColor: kSuccess,
                    ),
                  );
                  final ok = await MarketStreamService.triggerDelayedTestPush(token);
                  if (!mounted || ok) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Test push failed to queue. Check internet connection.'),
                      backgroundColor: kRedAccent,
                    ),
                  );
                },
              ),
            _settingsTile(
              Icons.bedtime_rounded,
              'quiet_hours'.tr(),
              'quiet_subtitle'.tr(),
              _quietHoursEnabled,
              onChanged: (v) async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('quiet_hours_enabled', v);
                setState(() {
                  _quietHoursEnabled = v;
                });
              },
            ),
            _settingsTile(
              Icons.do_not_disturb_on_total_silence_rounded,
              'Override Do Not Disturb',
              _isPro
                  ? 'Ring alerts even while DND is on. Quiet Hours still apply.'
                  : 'PRO — ring alerts even while DND is on',
              _dndOverrideEnabled,
              onChanged: (v) async {
                if (!_isPro) {
                  _showProUpsellSheet(context);
                  return;
                }
                final result = await NotificationService.setDndOverride(v);
                if (!mounted) return;
                setState(() {
                  _dndOverrideEnabled = result;
                });
                if (v && !result) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Do Not Disturb access was not granted, so alerts will still be silenced by DND.',
                      ),
                      backgroundColor: kRedAccent,
                    ),
                  );
                }
              },
            ),
            if (_quietHoursEnabled)
              Container(
                margin: const EdgeInsets.only(bottom: 12, left: 16, right: 16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: kBgSurface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kBorderMuted, width: 1),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Start Time',
                          style: GoogleFonts.poppins(fontSize: 13, color: kTextPrimary, fontWeight: FontWeight.w600),
                        ),
                        TextButton(
                          onPressed: () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: _quietHoursStart,
                            );
                            if (time != null) {
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setInt('quiet_hours_start_hour', time.hour);
                              await prefs.setInt('quiet_hours_start_min', time.minute);
                              setState(() {
                                _quietHoursStart = time;
                              });
                            }
                          },
                          child: Text(
                            _quietHoursStart.format(context),
                            style: GoogleFonts.montserrat(fontSize: 14, fontWeight: FontWeight.bold, color: kBrandYellow),
                          ),
                        ),
                      ],
                    ),
                    Divider(color: kBorderMuted, height: 1),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'End Time',
                          style: GoogleFonts.poppins(fontSize: 13, color: kTextPrimary, fontWeight: FontWeight.w600),
                        ),
                        TextButton(
                          onPressed: () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: _quietHoursEnd,
                            );
                            if (time != null) {
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setInt('quiet_hours_end_hour', time.hour);
                              await prefs.setInt('quiet_hours_end_min', time.minute);
                              setState(() {
                                _quietHoursEnd = time;
                              });
                            }
                          },
                          child: Text(
                            _quietHoursEnd.format(context),
                            style: GoogleFonts.montserrat(fontSize: 14, fontWeight: FontWeight.bold, color: kBrandYellow),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            _settingsActionTile(
              key: _languageKey,
              icon: Icons.language_rounded,
              title: 'language'.tr(),
              subtitle: LocalizationService.languages[LocalizationService.currentLanguage] ?? 'English',
              color: kBrandYellow,
              onTap: () => _showLanguageSelectionSheet(),
            ),
            _settingsActionTile(
              icon: Icons.replay_rounded,
              title: 'Replay Tutorial',
              subtitle: 'Walk through the app again',
              color: kBrandYellow,
              onTap: () {
                setState(() => _selectedIndex = 0);
                _showOnboardingTutorial();
              },
            ),
            _settingsActionTile(
              icon: Icons.people_rounded,
              title: 'referrals_rewards'.tr(),
              subtitle: '🪙 $_userPoints Points • Invite friends',
              color: kBrandYellow,
              onTap: () => _showReferralsSheet(context),
            ),
          ]),

          const SizedBox(height: 24),
          _settingsSection('backup_restore'.tr(), [
            _settingsActionTile(
              icon: Icons.backup_rounded,
              title: 'export_alerts'.tr(),
              subtitle: 'Share / Save JSON backup file',
              color: kBrandYellow,
              onTap: _exportBackup,
            ),
            _settingsActionTile(
              icon: Icons.restore_rounded,
              title: 'import_alerts'.tr(),
              subtitle: 'Restore from JSON backup file • Pro',
              color: _isPro ? kSuccess : kTextMuted,
              onTap: _importBackup,
            ),
          ]),

          const SizedBox(height: 24),
          _settingsSection('help_support'.tr(), [
            _settingsActionTile(
              icon: Icons.help_outline_rounded,
              title: 'help_support_center'.tr(),
              subtitle: 'Replay app guides, chat with support, or consult Support AI',
              color: kBrandYellow,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => HelpSupportScreen(
                      isPro: _isPro,
                      onReplayTutorial: _showOnboardingTutorial,
                    ),
                  ),
                ).then((_) => _checkPermissionsStatus());
              },
            ),
            _settingsActionTile(
              icon: Icons.build_circle_outlined,
              title: 'notification_troubleshooting'.tr(),
              subtitle: 'Fix background alert issues, battery optimization, custom sounds, & diagnostics',
              color: kRedAccent,
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => TroubleshootingScreen(
                      onReplayTutorial: _showOnboardingTutorial,
                    ),
                  ),
                ).then((_) => _checkPermissionsStatus());
              },
            ),
          ]),

          const SizedBox(height: 24),
          _settingsSection('Subscriptions', [
            _settingsActionTile(
              icon: Icons.card_membership_rounded,
              title: 'Manage Subscriptions',
              subtitle: 'View, cancel, or switch plans on Google Play',
              color: kBrandYellow,
              onTap: () async {
                final uri = Uri.parse('https://play.google.com/store/account/subscriptions');
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
          ]),

          const SizedBox(height: 24),
          _settingsSection('system'.tr(), [
            _settingsTile(Icons.bolt_rounded, 'connection_status'.tr(), 'Deriv & Binance Streams: Connected', null),
            _settingsTile(Icons.info_outline_rounded, 'app_version'.tr(), 'v1.0.5 (Build 6)', null),
          ]),

          const SizedBox(height: 24),
          _settingsSection('legal_regulatory'.tr(), [
            _settingsActionTile(
              icon: Icons.gavel_rounded,
              title: 'terms_service'.tr(),
              subtitle: 'Read our Terms and Conditions',
              color: kTextSecondary,
              onTap: () async {
                final uri = Uri.parse('https://fxhalerts.com/terms');
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
            _settingsActionTile(
              icon: Icons.privacy_tip_rounded,
              title: 'privacy_policy'.tr(),
              subtitle: 'Learn how we protect your data',
              color: kTextSecondary,
              onTap: () async {
                final uri = Uri.parse('https://fxhalerts.com/privacy');
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
          ]),

          const SizedBox(height: 24),
          _settingsSection('danger_zone'.tr(), [
            _settingsActionTile(
              icon: Icons.logout_rounded,
              title: 'logout_session'.tr(),
              subtitle: 'Sign out of your active session safely',
              color: kRedAccent,
              onTap: () => _showLogoutConfirmationDialog(context),
            ),
            _settingsActionTile(
              icon: Icons.delete_forever_rounded,
              title: 'delete_account'.tr(),
              subtitle: 'Permanently wipe your profile and settings',
              color: Colors.redAccent,
              onTap: () => _showDeleteAccountDialog(context),
            ),
          ]),
          const SizedBox(height: 120),
        ],
      ),
    );
  }

  void _showReferralsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kBgSurface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final referralCode = _userReferralCode ?? '------';
            final int points = _userPoints;
            final expiry = _proExpiresAt;
            final String? referredBy = _referredBy;
            final bool hasActivePass = expiry != null && expiry.isAfter(DateTime.now());
            bool isRedeeming = false;

            Future<void> redeemPass(int days, int cost) async {
              if (points < cost) return;
              setModalState(() => isRedeeming = true);

              final userId = Supabase.instance.client.auth.currentUser?.id;
              if (userId != null) {
                try {
                  await Supabase.instance.client.rpc(
                    'redeem_global_pro_pass',
                    params: {
                      'p_days': days,
                    },
                  );

                  await _proService.isUserPro(forceRefresh: true);
                  await _checkProStatus();

                  if (context.mounted) {
                    setModalState(() => isRedeeming = false);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('🎉 Redeemed $days-Day Pro Pass successfully!'),
                        backgroundColor: kSuccess,
                      ),
                    );
                  }
                } catch (e) {
                  debugPrint('Error redeeming points: $e');
                  if (context.mounted) {
                    setModalState(() => isRedeeming = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Failed to redeem points. Please try again.'),
                        backgroundColor: kRedAccent,
                      ),
                    );
                  }
                }
              }
            }

            Future<void> confirmAndRedeem(int days, int cost) async {
              if (points < cost) return;
              final bool? confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: kBgSurface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  title: Text(
                    'Confirm Pass Redemption',
                    style: GoogleFonts.poppins(
                      color: kTextPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  content: Text(
                    'Are you sure you want to spend $cost points to redeem a $days-Day Pro Pass?',
                    style: GoogleFonts.nunito(
                      color: kTextSecondary,
                      fontSize: 14,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(
                        'CANCEL',
                        style: GoogleFonts.poppins(
                          color: kTextMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kBrandYellow,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        'REDEEM',
                        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              );

              if (confirmed == true) {
                await redeemPass(days, cost);
              }
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(24, 28, 24, MediaQuery.of(context).viewInsets.bottom + 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 5,
                      decoration: BoxDecoration(
                        color: kBorderMuted,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Icon(Icons.people_rounded, color: kBrandYellow, size: 28),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Referrals & Shop',
                                style: GoogleFonts.poppins(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: kTextPrimary,
                                  letterSpacing: -0.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: kBrandYellow.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: kBrandYellow.withValues(alpha: 0.3), width: 1),
                        ),
                        child: Row(
                          children: [
                            const Text('🪙', style: TextStyle(fontSize: 14)),
                            const SizedBox(width: 4),
                            Text(
                              '$points Points',
                              style: GoogleFonts.montserrat(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: kBrandYellow,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Invite friends using your referral code. Once your referred friend upgrades to Pro, you will be credited with 🪙 100 Points! Use your points below to redeem premium Pro passes.',
                    style: GoogleFonts.poppins(fontSize: 13, color: kTextSecondary, height: 1.5),
                  ),
                  const SizedBox(height: 20),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: kBgBase,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: kBorderMuted, width: 1.5),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'YOUR REFERRAL CODE',
                              style: GoogleFonts.poppins(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: kTextMuted,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              referralCode,
                              style: GoogleFonts.montserrat(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                color: kBrandYellow,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.copy_rounded, color: kSuccess, size: 20),
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: referralCode));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Referral code copied to clipboard!')),
                                );
                              },
                              tooltip: 'Copy Code',
                            ),
                            IconButton(
                              icon: Icon(Icons.share_rounded, color: kBrandYellow, size: 20),
                              onPressed: () {
                                SharePlus.instance.share(
                                  ShareParams(
                                    text: 'Join me on FXH Forex & Crypto Alerts! Get instant 24/7 price alerts on Forex, Gold (XAU/USD), Bitcoin, and Altcoins. Use my referral code $referralCode to unlock Pro features: https://fxhalerts.com/download',
                                  ),
                                );
                              },
                              tooltip: 'Share Code',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (referredBy != null && referredBy.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.link_rounded, size: 14, color: kSuccess),
                            const SizedBox(width: 4),
                            Text(
                              'Referred by: $referredBy',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: kSuccess,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),

                  if (hasActivePass) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: kSuccess.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kSuccess.withValues(alpha: 0.2), width: 1),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded, color: kSuccess, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Active Pro Pass Expiry:\n${expiry.toLocal().toString().substring(0, 16)}',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                color: kSuccess,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  Text(
                    'REDEEM PRO PASSES',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: kTextMuted,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 12),

                  _buildShopItem(
                    title: '1-Day Pro Pass',
                    description: 'Get full Pro access for 24 hours',
                    cost: 50,
                    points: points,
                    isRedeeming: isRedeeming,
                    onRedeem: () => confirmAndRedeem(1, 50),
                  ),
                  const SizedBox(height: 12),

                  _buildShopItem(
                    title: '7-Day Pro Pass',
                    description: 'Get full Pro access for 1 week',
                    cost: 200,
                    points: points,
                    isRedeeming: isRedeeming,
                    onRedeem: () => confirmAndRedeem(7, 200),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildShopItem({
    required String title,
    required String description,
    required int cost,
    required int points,
    required bool isRedeeming,
    required VoidCallback onRedeem,
  }) {
    final bool canAfford = points >= cost;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorderMuted, width: 1.5),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: kTextPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: kTextMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton(
            onPressed: (canAfford && !isRedeeming) ? onRedeem : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: kBrandYellow,
              foregroundColor: Colors.black,
              disabledBackgroundColor: kBorderMuted,
              disabledForegroundColor: kTextMuted,
              elevation: 0,
              minimumSize: const Size(100, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: isRedeeming
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : Text(
                    '🪙 $cost Pts',
                    style: GoogleFonts.montserrat(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _showEditProfileSheet(BuildContext context) {
    int localSelectedAvatarIndex = _avatarIndex();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.only(
                top: 24,
                left: 24,
                right: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 32,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kBorderMuted,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Edit Profile',
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: kTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: kPresetAvatars[localSelectedAvatarIndex].color,
                        ),
                        child: Icon(
                          kPresetAvatars[localSelectedAvatarIndex].icon,
                          size: 40,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Choose Avatar',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: kTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 60,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: kPresetAvatars.length,
                        itemBuilder: (context, index) {
                          final avatar = kPresetAvatars[index];
                          final isSelected = localSelectedAvatarIndex == index;
                          return GestureDetector(
                            onTap: () => setModalState(() => localSelectedAvatarIndex = index),
                            child: Container(
                              width: 50,
                              height: 50,
                              margin: const EdgeInsets.only(right: 12),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: avatar.color,
                                border: Border.all(
                                  color: isSelected
                                      ? (Theme.of(context).brightness == Brightness.dark
                                          ? Colors.white
                                          : Colors.black)
                                      : Colors.transparent,
                                  width: 2.5,
                                ),
                              ),
                              child: Icon(
                                avatar.icon,
                                size: 22,
                                color: Colors.white,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Username (Locked)',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: kTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      enabled: false,
                      decoration: InputDecoration(
                        hintText: _displayName(),
                        prefixIcon: Icon(Icons.lock_rounded, color: kBrandYellow, size: 18),
                        fillColor: kBgBase,
                        filled: true,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Email Address',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: kTextSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      enabled: false,
                      decoration: InputDecoration(
                        hintText: _userEmail(),
                        prefixIcon: const Icon(Icons.email_outlined, size: 18),
                        fillColor: kBgBase,
                        filled: true,
                      ),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          try {
                            final userId = _user?.id;
                            if (userId != null) {
                              try {
                                await Supabase.instance.client
                                    .from('profiles')
                                    .update({'avatar_index': localSelectedAvatarIndex})
                                    .eq('id', userId);
                              } catch (profilesErr) {
                                debugPrint('Error updating profiles table: $profilesErr');
                              }
                            }

                            await Supabase.instance.client.auth.updateUser(
                              UserAttributes(
                                data: {
                                  ..._user?.userMetadata ?? {},
                                  'avatar_index': localSelectedAvatarIndex,
                                },
                              ),
                            );

                            setState(() {
                              _user = Supabase.instance.client.auth.currentUser;
                            });

                            if (context.mounted) Navigator.pop(context);
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Could not save profile changes. Please try again.'),
                                  backgroundColor: kRedAccent,
                                ),
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kBrandYellow,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: Text(
                          'Save Changes',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showDeleteAccountDialog(BuildContext context) {
    final textController = TextEditingController();
    bool isDeleteEnabled = false;

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              backgroundColor: kBgSurface,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: kBorderMuted, width: 1.5),
              ),
              child: Container(
                padding: const EdgeInsets.all(24),
                width: min(MediaQuery.of(context).size.width * 0.85, 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: kRedAccent.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            color: kRedAccent,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            'Delete Account',
                            style: GoogleFonts.montserrat(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: kTextPrimary,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'This action is permanent and cannot be undone. All active alerts, watchlists, and persistent alert preferences will be wiped completely from the watcher servers.',
                      style: GoogleFonts.poppins(
                        color: kTextSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Type "DELETE" to confirm:',
                      style: GoogleFonts.poppins(
                        color: kTextMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: textController,
                      style: GoogleFonts.montserrat(
                        color: kTextPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          isDeleteEnabled = val == 'DELETE';
                        });
                      },
                      decoration: InputDecoration(
                        hintText: 'DELETE',
                        hintStyle: TextStyle(
                          color: kTextMuted.withValues(alpha: 0.3),
                          fontWeight: FontWeight.w700,
                        ),
                        fillColor: kBgBase,
                        filled: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: kBorderMuted, width: 1.5),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: kRedAccent, width: 1.5),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: kBorderMuted, width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            onPressed: () => Navigator.pop(context),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: kBorderMuted, width: 1.5),
                              ),
                              backgroundColor: Colors.transparent,
                            ),
                            child: Text(
                              'CANCEL',
                              style: GoogleFonts.poppins(
                                color: kTextSecondary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: isDeleteEnabled
                                ? () async {
                                    try {
                                      final userId = Supabase.instance.client.auth.currentUser?.id;
                                      if (userId != null) {
                                        await Supabase.instance.client.from('user_alerts').insert({
                                          'user_id': userId,
                                          'symbol': 'DELETE_ACCOUNT_REQUEST',
                                          'target_price': 0.0,
                                          'alert_type': 'DELETE',
                                          'status': 'active',
                                          'fcm_token': 'delete_request',
                                        });
                                      }

                                      final prefs = await SharedPreferences.getInstance();
                                      await prefs.remove('onboarding_completed');
                                      await prefs.remove('temp_username');
                                      await prefs.remove('temp_avatar_index');

                                      await Supabase.instance.client.auth.signOut();

                                      if (context.mounted) {
                                        Navigator.pop(context);
                                        Navigator.of(context).pushAndRemoveUntil(
                                          MaterialPageRoute(builder: (_) => const AuthScreen()),
                                          (route) => false,
                                        );
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Your account has been permanently deleted.'),
                                            backgroundColor: kSuccess,
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Could not delete account. Please try again.'),
                                            backgroundColor: kRedAccent,
                                          ),
                                        );
                                      }
                                    }
                                  }
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kRedAccent,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: kBorderMuted,
                              disabledForegroundColor: kTextMuted.withValues(alpha: 0.5),
                              elevation: 0,
                              shadowColor: Colors.transparent,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: Text(
                              'DELETE',
                              style: GoogleFonts.poppins(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showLogoutConfirmationDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return Dialog(
          backgroundColor: kBgSurface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: kBorderMuted, width: 1.5),
          ),
          child: Container(
            padding: const EdgeInsets.all(24),
            width: min(MediaQuery.of(context).size.width * 0.85, 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: kRedAccent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.logout_rounded,
                        color: kRedAccent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Logout Session',
                        style: GoogleFonts.montserrat(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: kTextPrimary,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'Are you sure you want to log out of your session? You will need to sign in again to configure or monitor your Forex & Crypto alerts.',
                  style: GoogleFonts.poppins(
                    color: kTextSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: kBorderMuted, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          'CANCEL',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: kTextSecondary,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.remove('onboarding_completed');
                          await prefs.remove('temp_username');
                          await prefs.remove('temp_avatar_index');
                          await Supabase.instance.client.auth.signOut();
                          if (context.mounted) {
                            Navigator.of(context).pushAndRemoveUntil(
                              MaterialPageRoute(builder: (_) => const AuthScreen()),
                              (route) => false,
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kRedAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          'LOGOUT',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThemeSelectionTile() {
    final themeProvider = ThemeProvider.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.palette_rounded, color: kTextPrimary, size: 22),
              const SizedBox(width: 16),
              Text(
                'Theme Appearance',
                style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: kTextPrimary),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment<ThemeMode>(
                  value: ThemeMode.light,
                  label: Text(
                    'Light',
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.light_mode_rounded, size: 16),
                ),
                ButtonSegment<ThemeMode>(
                  value: ThemeMode.dark,
                  label: Text(
                    'Dark',
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.dark_mode_rounded, size: 16),
                ),
                ButtonSegment<ThemeMode>(
                  value: ThemeMode.system,
                  label: Text(
                    'System',
                    maxLines: 1,
                    softWrap: false,
                    style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.settings_suggest_rounded, size: 16),
                ),
              ],
              selected: {themeProvider.themeMode},
              onSelectionChanged: (Set<ThemeMode> selection) {
                themeProvider.setThemeMode(selection.first);
              },
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                selectedBackgroundColor: kBrandYellow,
                selectedForegroundColor: Colors.black,
                backgroundColor: kBgBase,
                foregroundColor: kTextMuted,
                side: BorderSide(color: kBorderMuted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingsSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: kTextMuted,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 16),
        ...children,
      ],
    );
  }

  Widget _settingsTile(IconData icon, String title, String subtitle, bool? toggleValue, {ValueChanged<bool>? onChanged}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: kTextPrimary, size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: kTextPrimary),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted),
                ),
              ],
            ),
          ),
          if (toggleValue != null)
            Switch.adaptive(
              value: toggleValue,
              onChanged: onChanged,
              activeTrackColor: kBrandYellow,
            ),
        ],
      ),
    );
  }

  Widget _settingsActionTile({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: color.withValues(alpha: 0.15),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: color,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: kTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: color.withValues(alpha: 0.5),
                    size: 14,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _verticalCubeTransition(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final rotateAnim = Tween<double>(begin: pi / 2, end: 0.0).animate(animation);
        return Transform(
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateX(rotateAnim.value),
          alignment: Alignment.center,
          child: Opacity(
            opacity: animation.value.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _loadDismissedAlerts() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('dismissed_alert_ids') ?? [];
    if (mounted) {
      setState(() {
        _dismissedAlertIds.addAll(saved);
      });
    }
  }

  Future<void> _loadEditedTimestamps() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('edited_alert_timestamps') ?? [];
    if (mounted) {
      setState(() {
        for (final entry in saved) {
          final parts = entry.split('|');
          if (parts.length == 2) {
            _editedTimestamps[parts[0]] = parts[1];
          }
        }
      });
    }
  }

  Future<void> _saveEditedTimestamp(String alertId, String timestampStr) async {
    _editedTimestamps[alertId] = timestampStr;
    final prefs = await SharedPreferences.getInstance();
    final List<String> list = [];
    _editedTimestamps.forEach((key, val) {
      list.add('$key|$val');
    });
    await prefs.setStringList('edited_alert_timestamps', list);
  }

  void _checkLocalProximityWarnings(Map<String, double> prices) async {
    if (!_isPro) return;

    for (final alert in _allAlerts) {
      if (alert.status != 'active') continue;

      final double? livePrice = prices[alert.symbol];
      if (livePrice == null || livePrice <= 0) continue;

      final String? note = alert.alertNote;
      if (note == null || note.isEmpty) continue;

      final regex = RegExp(r'\[Proximity:\s*([0-9.]+)%\]');
      final match = regex.firstMatch(note);
      if (match == null) continue;

      final double? warningPercent = double.tryParse(match.group(1) ?? '');
      if (warningPercent == null) continue;

      if (_firedProximityWarnings.contains(alert.id)) continue;

      final double diff = (alert.targetPrice - livePrice).abs();
      final double diffPercent = (diff / alert.targetPrice) * 100;

      if (diffPercent <= warningPercent) {
        _firedProximityWarnings.add(alert.id);

        final symbolInfo = _allSymbols.firstWhere(
          (s) => s['symbol'] == alert.symbol,
          orElse: () => _initialPairs.firstWhere(
            (s) => s['symbol'] == alert.symbol,
            orElse: () => <String, dynamic>{},
          ),
        );
        final String displayName = (symbolInfo['short'] as String?) ?? alert.symbol;

        await NotificationService.showLocalProximityWarning(
          symbol: alert.symbol,
          displayName: displayName,
          targetPrice: alert.targetPrice,
          diffPercent: diffPercent,
        );
      }
    }
  }

  Future<void> _dismissAlert(AlertModel alert) async {
    NotificationService.cancelBySymbol(alert.symbol);
    final bool hasAutoReset = alert.alertNote != null && alert.alertNote!.contains('[Auto-Reset]');

    if (mounted) {
      setState(() {
        if (!hasAutoReset) {
          _dismissedAlertIds.add(alert.id);
          final index = _allAlerts.indexWhere((a) => a.id == alert.id);
          if (index != -1) {
            final oldAlert = _allAlerts[index];
            _allAlerts[index] = AlertModel(
              id: oldAlert.id,
              userId: oldAlert.userId,
              symbol: oldAlert.symbol,
              targetPrice: oldAlert.targetPrice,
              alertType: oldAlert.alertType,
              status: 'dismissed',
              alertNote: oldAlert.alertNote,
              soundKey: oldAlert.soundKey,
              createdAt: oldAlert.createdAt,
              triggeredAt: oldAlert.triggeredAt ?? DateTime.now(),
            );
          }
        }
      });
    }

    SharedPreferences.getInstance().then((prefs) {
      prefs.setStringList('dismissed_alert_ids', _dismissedAlertIds.toList());
    }).catchError((e) {
      debugPrint('Error saving dismissed alert IDs: $e');
    });

    Future.microtask(() async {
      try {
        if (hasAutoReset) {
          _triggeredSoundedAlertIds.remove(alert.id);
          await Supabase.instance.client.from('user_alerts').update({
            'status': 'active',
            'triggered_at': null,
          }).eq('id', alert.id);
          await _refreshAlerts();

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Alert Auto-Reset Triggered: Monitoring Re-armed!'), backgroundColor: kSuccess),
            );
          }
        } else {
          await _alertsRepo.updateAlertStatus(alert.id, 'dismissed');
          await _refreshAlerts();
        }
      } catch (e) {
        debugPrint('Error updating alert status: $e');
        try {
          await _alertsRepo.updateAlertStatus(alert.id, 'dismissed');
          await _refreshAlerts();
        } catch (_) {}
      }
    });
  }

  Future<void> _deleteAlert(AlertModel alert) async {
    if (_processingAlertIds.contains(alert.id)) return;

    HapticFeedback.mediumImpact();
    if (mounted) {
      setState(() {
        _processingAlertIds.add(alert.id);
      });
    }

    try {
      await _alertsRepo.deleteAlert(alert.id);
      await _refreshAlerts();
    } catch (e) {
      debugPrint('Error deleting alert: $e');
      if (mounted && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete alert: ${e.toString()}'),
            backgroundColor: kRedAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _processingAlertIds.remove(alert.id);
        });
      }
    }
  }

  void _showProUpsellSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 28),
          decoration: BoxDecoration(
            color: kBgSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: kBrandYellow.withValues(alpha: 0.3), width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: kBorderMuted,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 24),
              Icon(Icons.stars_rounded, color: kBrandYellow, size: 48),
              const SizedBox(height: 16),
              Text(
                'Unlock FXH Pro',
                style: GoogleFonts.montserrat(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: kTextPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Supercharge your Forex, Indices, Futures & Crypto setup with FXH Pro (\$6.99/mo) or unlock both apps with the All-Access Bundle (\$9.99/mo).',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: kTextSecondary,
                ),
              ),
              const SizedBox(height: 24),
              _buildProFeatureRow('Unlimited Active Alerts', 'Monitor as many Forex, Gold & Crypto key levels as you need'),
              const SizedBox(height: 12),
              _buildProFeatureRow('Custom Alert Sound Override', 'Set specific loud alarms per alert level'),
              const SizedBox(height: 12),
              _buildProFeatureRow('90-Day History Logs', 'Go back 3 months for detailed backtesting review'),
              const SizedBox(height: 12),
              _buildProFeatureRow('Premium Export & Virality', 'Export CSV logs & share cards without watermark'),
              const SizedBox(height: 12),
              _buildProFeatureRow('Proximity Warning Push', 'Get pre-alert warnings before levels are hit'),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('In-App Purchases will be enabled in the production release. During Beta, please use Referrals to unlock Pro!'),
                          backgroundColor: kSuccess,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kBrandYellow,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: Text(
                    'GLOBAL PRO | \$6.99/MO',
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('All-Access Bundle unlocks both FXH Global Alerts & FXH Synthetic Alerts. Coming to Google Play!'),
                          backgroundColor: kSuccess,
                        ),
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: Text(
                    'ALL-ACCESS BUNDLE | \$9.99/MO',
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showReferralsSheet(context);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kBrandYellow,
                    side: BorderSide(color: kBrandYellow.withValues(alpha: 0.5), width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(
                    'invite_friends_pro'.tr(),
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  'Maybe Later',
                  style: GoogleFonts.poppins(
                    color: kTextMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProFeatureRow(String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.check_circle_rounded, color: kSuccess, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: kTextPrimary,
                ),
              ),
              Text(
                subtitle,
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: kTextMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dateFilterChip(String value, String label) {
    final bool isActive = _selectedDateFilter == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedDateFilter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? kSuccess : kBgSurface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isActive ? kSuccess : kBorderMuted,
            width: 1.2,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color: isActive ? Colors.black : kTextMuted,
            ),
          ),
        ),
      ),
    );
  }

  Timer? _homeWidgetDebounceTimer;
  void _scheduleHomeWidgetUpdate() {
    _homeWidgetDebounceTimer?.cancel();
    _homeWidgetDebounceTimer = Timer(const Duration(seconds: 3), () {
      _updateHomeWidgetData();
    });
  }

  Future<void> _updateHomeWidgetData() async {
    try {
      final trackedSymbols = <String>{};
      for (final a in _allAlerts) {
        if (a.status == 'active') {
          trackedSymbols.add(a.symbol);
        }
      }

      final List<String> symbolsToShow = trackedSymbols.toList();
      while (symbolsToShow.length < 3) {
        for (final pair in _pairs) {
          final sym = pair['symbol'] as String;
          if (!symbolsToShow.contains(sym)) {
            symbolsToShow.add(sym);
            if (symbolsToShow.length == 3) break;
          }
        }
        if (symbolsToShow.length >= 3) break;
        symbolsToShow.add('frxXAUUSD');
        symbolsToShow.add('frxEURUSD');
        symbolsToShow.add('BTCUSDT');
      }

      for (int i = 0; i < 3; i++) {
        final String symbol = symbolsToShow[i];
        final double price = _lastPrices[symbol] ?? 0.0;
        final String priceStr = price > 0 ? MarketStreamService.formatPrice(symbol, price) : '---';

        final pair = _pairs.firstWhere((p) => p['symbol'] == symbol, orElse: () => <String, dynamic>{});
        final bool? isUp = pair['up'] as bool?;
        final String trend = isUp == null ? '─' : (isUp ? '🟢' : '🔴');

        final int alertCount = _allAlerts.where((a) => a.symbol == symbol && a.status == 'active').length;

        await HomeWidget.saveWidgetData<String>('symbol_${i + 1}', symbol);
        await HomeWidget.saveWidgetData<String>('price_${i + 1}', priceStr);
        await HomeWidget.saveWidgetData<String>('trend_${i + 1}', trend);
        await HomeWidget.saveWidgetData<int>('count_${i + 1}', alertCount);
      }

      final totalActive = _allAlerts.where((a) => a.status == 'active').length;
      await HomeWidget.saveWidgetData<int>('total_active_alerts', totalActive);

      await HomeWidget.updateWidget(
        name: 'FXHWidgetProvider',
        androidName: 'FXHWidgetProvider',
      );
    } catch (e) {
      debugPrint('Error updating home widget data: $e');
    }
  }

  void _showLanguageSelectionSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: kBgSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: kBorderMuted, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: kBorderMuted,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  'language'.tr(),
                  style: GoogleFonts.poppins(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: kTextPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ...LocalizationService.languages.entries.map((entry) {
                final isSelected = LocalizationService.currentLanguage == entry.key;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 4),
                  leading: Icon(
                    Icons.language_rounded,
                    color: isSelected ? kBrandYellow : kTextSecondary,
                  ),
                  title: Text(
                    entry.value,
                    style: GoogleFonts.poppins(
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? kBrandYellow : kTextPrimary,
                    ),
                  ),
                  trailing: isSelected
                      ? const Icon(Icons.check_circle_rounded, color: kSuccess)
                      : null,
                  onTap: () async {
                    await LocalizationService.setLanguage(entry.key);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                );
              }),
              const SizedBox(height: 28),
            ],
          ),
        );
      },
    );
  }

  Future<void> _exportBackup() async {
    try {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) return;

      final rawResponse = await Supabase.instance.client
          .from('user_alerts')
          .select('symbol, target_price, alert_type, status, alert_note, sound_key')
          .eq('user_id', userId);
      final response = (rawResponse as List)
          .where((r) => AlertsRepository.isForexCryptoSymbol((r['symbol'] ?? '').toString()))
          .toList();

      if (response.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No alerts to export.')),
          );
        }
        return;
      }

      final jsonString = jsonEncode(response);
      final jsonBytes = Uint8List.fromList(utf8.encode(jsonString));

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              jsonBytes,
              mimeType: 'application/json',
              name: 'fxh_alerts_backup.json',
            ),
          ],
          text: 'FXH Forex & Crypto Alerts Backup',
        ),
      );
    } catch (e) {
      debugPrint('Export error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to export: $e'), backgroundColor: kRedAccent),
        );
      }
    }
  }

  Future<void> _importBackup() async {
    if (!_isPro) {
      _showProUpsellSheet(context);
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );

      if (result == null || result.files.single.bytes == null) return;

      final content = utf8.decode(result.files.single.bytes!);
      final List<dynamic> data = jsonDecode(content);

      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null) return;

      final fcmToken = await FirebaseMessaging.instance.getToken() ?? '';

      int importedCount = 0;
      for (var item in data) {
        if (item is Map<String, dynamic>) {
          await Supabase.instance.client.from('user_alerts').insert({
            'user_id': userId,
            'symbol': item['symbol'],
            'target_price': item['target_price'],
            'alert_type': item['alert_type'] ?? 'ABOVE',
            'status': item['status'] ?? 'active',
            'fcm_token': fcmToken,
            'alert_note': item['alert_note'],
            'sound_key': item['sound_key'] ?? 'major_fx',
          });
          importedCount++;
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🎉 Successfully imported $importedCount alerts!'),
            backgroundColor: kSuccess,
          ),
        );
      }
    } catch (e) {
      debugPrint('Import error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to import backup: $e'), backgroundColor: kRedAccent),
        );
      }
    }
  }
}

class ShakeWidget extends StatefulWidget {
  final Widget child;
  final int shakeCount;
  final Duration duration;

  const ShakeWidget({
    super.key,
    required this.child,
    required this.shakeCount,
    this.duration = const Duration(milliseconds: 300),
  });

  @override
  State<ShakeWidget> createState() => _ShakeWidgetState();
}

class _ShakeWidgetState extends State<ShakeWidget> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didUpdateWidget(ShakeWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeCount != oldWidget.shakeCount && widget.shakeCount > 0) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double getSineValue(double percent) {
    return sin(percent * 3 * 2 * pi);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final double offset = getSineValue(_controller.value) * 8.0;
        return Transform.translate(
          offset: Offset(offset, 0),
          child: child,
        );
      },
    );
  }
}

// ─── Create Alert Page (Simple & Advanced SMC Mode) ─────────────────────────
class CreateAlertPage extends StatefulWidget {
  final bool isActiveTab;
  final Map<String, dynamic>? initialAsset;
  final double? initialPrice;
  final String? initialNote;
  final String? initialDirection;
  final List<Map<String, dynamic>> allSymbols;
  final List<Map<String, dynamic>> initialPairs;
  final List<AlertModel> allAlerts;
  final bool isPro;
  final AlertsRepository alertsRepo;
  final ProService proService;
  final VoidCallback onShowProUpsell;
  final VoidCallback onAlertCreated;
  final ValueChanged<Map<String, dynamic>?> onAssetChanged;

  const CreateAlertPage({
    super.key,
    this.isActiveTab = false,
    required this.initialAsset,
    this.initialPrice,
    this.initialNote,
    this.initialDirection,
    required this.allSymbols,
    required this.initialPairs,
    required this.allAlerts,
    required this.isPro,
    required this.alertsRepo,
    required this.proService,
    required this.onShowProUpsell,
    required this.onAlertCreated,
    required this.onAssetChanged,
  });

  @override
  State<CreateAlertPage> createState() => _CreateAlertPageState();
}

class _CreateAlertPageState extends State<CreateAlertPage> {
  Color get kBgBase => Theme.of(context).scaffoldBackgroundColor;
  Color get kBgSurface => Theme.of(context).colorScheme.surface;
  Color get kBrandYellow => Theme.of(context).colorScheme.primary;
  Color get kTextPrimary => Theme.of(context).colorScheme.onSurface;
  Color get kTextSecondary => Theme.of(context).brightness == Brightness.dark ? const Color(0xFFC4C4C4) : const Color(0xFF536471);
  Color get kTextMuted => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF9CA3AF) : const Color(0xFF8899A6);
  Color get kBorderMuted => Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2A2A2A) : const Color(0xFFE1E8ED);

  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _alertPriceController;
  late final TextEditingController _alertNoteController;
  late final FocusNode _priceFocusNode;

  Map<String, dynamic>? _selectedAssetForAlert;
  String _alertDirection = 'ABOVE';
  bool _isAdvancedMode = false;
  String _selectedTimeframeBias = 'H1';
  String? _selectedSmcTag;
  bool _autoResetEnabled = false;
  bool _proximityWarningEnabled = false;
  double _proximityWarningPercent = 0.5;
  String _selectedSoundKey = 'major_fx';
  bool _isProcessing = false;

  int _assetShakeCount = 0;
  int _priceShakeCount = 0;

  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _currentlyPlayingSoundKey;

  static const List<Map<String, String>> _availableSounds = [
    {'key': 'major_fx',      'label': 'Forex Majors Alert'},
    {'key': 'metals',        'label': 'Gold & Metals Alert'},
    {'key': 'crypto_majors', 'label': 'Crypto Majors Alert'},
    {'key': 'silent',        'label': 'Silent (Vibration Only)'},
  ];

  @override
  void initState() {
    super.initState();
    _alertPriceController = TextEditingController(
      text: widget.initialPrice != null ? widget.initialPrice!.toString() : '',
    );
    _alertNoteController = TextEditingController(
      text: widget.initialNote ?? '',
    );
    _priceFocusNode = FocusNode();

    _selectedAssetForAlert = widget.initialAsset;
    if (widget.initialDirection != null &&
        (widget.initialDirection == 'ABOVE' || widget.initialDirection == 'BELOW')) {
      _alertDirection = widget.initialDirection!;
    }

    _alertPriceController.addListener(_onInputChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCreationModePreference();
    });
  }

  Future<void> _loadCreationModePreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _isAdvancedMode = prefs.getBool('alert_creation_mode') ?? false;
      });
    }
  }

  void _onInputChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(CreateAlertPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActiveTab && !oldWidget.isActiveTab) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }
    bool updated = false;

    if (widget.initialAsset != oldWidget.initialAsset && widget.initialAsset != null) {
      _selectedAssetForAlert = widget.initialAsset;
      _alertPriceController.clear();
      updated = true;
    }

    if (widget.initialPrice != oldWidget.initialPrice && widget.initialPrice != null) {
      _alertPriceController.text = widget.initialPrice!.toString();
      updated = true;
    }

    if (widget.initialNote != oldWidget.initialNote && widget.initialNote != null) {
      _alertNoteController.text = widget.initialNote!;
      updated = true;
    }

    if (widget.initialDirection != oldWidget.initialDirection && widget.initialDirection != null) {
      _alertDirection = widget.initialDirection!;
      updated = true;
    }

    if (updated && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _alertPriceController.removeListener(_onInputChanged);
    _alertPriceController.dispose();
    _alertNoteController.dispose();
    _priceFocusNode.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  bool get _canCreateAlert {
    return _selectedAssetForAlert != null && _alertPriceController.text.trim().isNotEmpty;
  }

  void _triggerCreateAlertValidationFeedback() {
    if (_selectedAssetForAlert == null) {
      setState(() => _assetShakeCount++);
    }
    if (_alertPriceController.text.trim().isEmpty) {
      setState(() => _priceShakeCount++);
      FocusScope.of(context).requestFocus(_priceFocusNode);
    }
  }

  Future<void> _previewSound(String soundKey) async {
    try {
      if (_currentlyPlayingSoundKey == soundKey) {
        await _audioPlayer.stop();
        setState(() => _currentlyPlayingSoundKey = null);
        return;
      }

      await _audioPlayer.stop();

      if (soundKey == 'silent') {
        setState(() => _currentlyPlayingSoundKey = null);
        return;
      }

      String assetPath = 'sounds/volatility_alert.wav';
      if (soundKey == 'metals' || soundKey == 'step_alert') {
        assetPath = 'sounds/step_alert.wav';
      } else if (soundKey == 'crypto_majors' || soundKey == 'boom_alert') {
        assetPath = 'sounds/boom_alert.wav';
      }

      setState(() => _currentlyPlayingSoundKey = soundKey);
      await _audioPlayer.play(AssetSource(assetPath));
    } catch (e) {
      debugPrint('Error previewing sound: $e');
    }
  }

  void _showSoundSelectionSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: kBorderMuted,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      'Select Alert Sound',
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: kTextPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ..._availableSounds.map((s) {
                    final isSelected = _selectedSoundKey == s['key'];
                    final isPlaying = _currentlyPlayingSoundKey == s['key'];
                    final isSilent = s['key'] == 'silent';

                    return ListTile(
                      leading: Icon(
                        isSilent ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                        color: isSelected ? kSuccess : kTextMuted,
                      ),
                      title: Text(
                        s['label'] ?? '',
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? kTextPrimary : kTextSecondary,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isSilent)
                            IconButton(
                              icon: Icon(
                                isPlaying ? Icons.stop_circle_rounded : Icons.play_circle_fill_rounded,
                                color: isPlaying ? kRedAccent : kBrandYellow,
                                size: 28,
                              ),
                              onPressed: () async {
                                await _previewSound(s['key'] ?? '');
                                setModalState(() {});
                              },
                            ),
                          if (isSelected) ...[
                            const SizedBox(width: 8),
                            const Icon(Icons.check_circle_rounded, color: kSuccess),
                          ],
                        ],
                      ),
                      onTap: () {
                        _audioPlayer.stop();
                        _currentlyPlayingSoundKey = null;
                        setState(() {
                          _selectedSoundKey = s['key'] ?? 'major_fx';
                        });
                        Navigator.pop(ctx);
                      },
                    );
                  }),
                  const SizedBox(height: 32),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showAssetSelectionSheet() {
    String searchQuery = '';

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final sheetBgColor = theme.colorScheme.surface;
    final textPrimaryColor = theme.colorScheme.onSurface;
    final textMutedColor = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF64748B);
    final borderMutedColor = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE2E8F0);
    final searchBarBgColor = isDark ? kBgSurface : const Color(0xFFF1F5F9);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final query = searchQuery.toLowerCase();
            final filteredSymbols = widget.allSymbols.where((s) {
              final name = (s['name'] ?? s['symbol']).toString().toLowerCase();
              final sym = (s['symbol'] ?? '').toString().toLowerCase();
              final short = (s['short'] ?? '').toString().toLowerCase();
              return name.contains(query) || sym.contains(query) || short.contains(query);
            }).toList();

            return Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Container(
                height: MediaQuery.of(context).size.height * 0.75,
                decoration: BoxDecoration(
                  color: sheetBgColor,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 16),
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: borderMutedColor,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'Select Asset',
                        style: GoogleFonts.poppins(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: textPrimaryColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: searchBarBgColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderMutedColor, width: 1),
                        ),
                        child: TextField(
                          onChanged: (val) => setSheetState(() => searchQuery = val),
                          style: GoogleFonts.poppins(fontSize: 14, color: textPrimaryColor),
                          decoration: InputDecoration(
                            hintText: 'Search Forex, Gold, Indices, Futures, Crypto...',
                            hintStyle: GoogleFonts.poppins(fontSize: 14, color: textMutedColor),
                            prefixIcon: Icon(Icons.search_rounded, color: textMutedColor, size: 22),
                            suffixIcon: searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: Icon(Icons.clear_rounded, color: textMutedColor, size: 20),
                                    onPressed: () => setSheetState(() => searchQuery = ''),
                                  )
                                : null,
                            border: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: widget.allSymbols.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(color: kBrandYellow, strokeWidth: 3),
                                  const SizedBox(height: 16),
                                  Text(
                                    'Fetching assets...',
                                    style: TextStyle(color: textMutedColor, fontSize: 13),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                              physics: const BouncingScrollPhysics(),
                              itemCount: filteredSymbols.length,
                              itemBuilder: (context, index) {
                                final s = filteredSymbols[index];
                                return InkWell(
                                  onTap: () {
                                    setState(() {
                                      _selectedAssetForAlert = s;
                                    });
                                    widget.onAssetChanged(s);
                                    Navigator.pop(ctx);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                                    decoration: BoxDecoration(
                                      border: Border(bottom: BorderSide(color: borderMutedColor, width: 0.5)),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            s['name'] ?? s['symbol'],
                                            style: GoogleFonts.poppins(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: textPrimaryColor,
                                            ),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: (kCategoryColor[s['cat']] ?? textMutedColor).withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(
                                              color: (kCategoryColor[s['cat']] ?? textMutedColor).withValues(alpha: 0.3),
                                            ),
                                          ),
                                          child: Text(
                                            (s['cat'] as String?) ?? 'Forex Majors',
                                            style: GoogleFonts.poppins(
                                              fontSize: 10,
                                              color: kCategoryColor[s['cat'] ?? 'Forex Majors'] ?? textMutedColor,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<bool> _ensureBackgroundDeliveryReady() async {
    if (kIsWeb) return true;
    try {
      if (await Permission.ignoreBatteryOptimizations.isGranted) return true;
    } catch (e) {
      debugPrint('Could not read battery optimisation status: $e');
      return true;
    }

    if (!mounted) return true;

    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: kBgSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.battery_alert_rounded, color: kBrandYellow, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'One step before you arm this',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: kTextPrimary,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Android is still allowed to put FXH Alerts to sleep. If it does, this '
          'alert may never reach you — even though it is set correctly.\n\n'
          'Allow background activity to make sure it rings.',
          style: GoogleFonts.poppins(fontSize: 13, color: kTextSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              'Continue anyway',
              style: GoogleFonts.poppins(fontSize: 12, color: kTextMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: ElevatedButton.styleFrom(
              backgroundColor: kBrandYellow,
              foregroundColor: Colors.black,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              'Allow',
              style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (proceed == true) return true;

    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (e) {
      debugPrint('Battery optimisation request failed: $e');
    }
    return true;
  }

  Future<void> _activateAlert() async {
    if (_isProcessing) return;

    HapticFeedback.mediumImpact();
    if (mounted) {
      setState(() => _isProcessing = true);
    }

    try {
      final priceStr = _alertPriceController.text.trim();
      if (_selectedAssetForAlert == null || priceStr.isEmpty) {
        if (mounted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please select an asset and enter a target price'), backgroundColor: kRedAccent),
          );
        }
        return;
      }

      if (double.tryParse(priceStr) == null) {
        if (mounted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please enter a valid target price'), backgroundColor: kRedAccent),
          );
        }
        return;
      }

      final isPro = await widget.proService.isUserPro();
      if (!isPro) {
        final userId = Supabase.instance.client.auth.currentUser?.id;
        if (userId != null) {
          try {
            final activeAlertsResponse = await Supabase.instance.client
                .from('user_alerts')
                .select('id, symbol')
                .eq('user_id', userId)
                .neq('status', 'triggered')
                .neq('status', 'dismissed');
            final fxActiveCount = (activeAlertsResponse as List)
                .where((r) => AlertsRepository.isForexCryptoSymbol((r['symbol'] ?? '').toString()))
                .length;

            if (fxActiveCount >= 5) {
              if (mounted) {
                widget.onShowProUpsell();
              }
              return;
            }
          } catch (e) {
            debugPrint('Error checking active alerts count: $e');
          }
        }
      }

      if (!await _ensureBackgroundDeliveryReady()) return;

      try {
        String? fcmToken;
        if (kIsWeb) {
          fcmToken = await NotificationService.requestWebPushToken() ?? 'web_unregistered';
        } else {
          try {
            fcmToken = await FirebaseMessaging.instance.getToken();
          } catch (_) {
            fcmToken = 'mobile_fallback';
          }
        }
        if (fcmToken == null) throw Exception('Could not retrieve device token for notifications');

        String? finalNote = _alertNoteController.text.isNotEmpty ? _alertNoteController.text.trim() : null;
        if (_isAdvancedMode) {
          final List<String> tags = ['[HTF:$_selectedTimeframeBias]'];
          if (_selectedSmcTag != null) {
            tags.add(_selectedSmcTag!);
          }
          if (_autoResetEnabled) {
            tags.add('[Auto-Reset]');
          }
          if (_proximityWarningEnabled) {
            tags.add('[Proximity: $_proximityWarningPercent%]');
          }
          final prefix = tags.join(' ');
          finalNote = finalNote == null || finalNote.isEmpty ? prefix : '$prefix $finalNote';
        }

        await widget.alertsRepo.createAlert(
          symbol: _selectedAssetForAlert!['symbol'],
          targetPrice: double.parse(priceStr),
          alertType: _alertDirection,
          fcmToken: fcmToken,
          alertNote: finalNote,
          soundKey: _selectedSoundKey,
        );

        if (mounted) {
          setState(() {
            _alertPriceController.clear();
            _alertNoteController.clear();
            _selectedAssetForAlert = null;
            _selectedSoundKey = 'major_fx';
            _selectedSmcTag = null;
            _autoResetEnabled = false;
            _proximityWarningEnabled = false;
          });

          widget.onAlertCreated();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Alert Activated & Synced Successfully!'), backgroundColor: kSuccess),
            );
          }
        }
      } catch (e) {
        if (mounted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not activate alert. Please check your connection and try again.'),
              backgroundColor: kRedAccent,
            ),
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Create Alerts',
            style: GoogleFonts.montserrat(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: kTextPrimary,
              letterSpacing: -1.0,
            ),
          ),
          const SizedBox(height: 24),

          // Simple vs Advanced SMC Mode Toggle
          Center(
            child: Container(
              margin: const EdgeInsets.only(bottom: 28),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBorderMuted, width: 1.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () async {
                      await HapticFeedback.lightImpact();
                      setState(() => _isAdvancedMode = false);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('alert_creation_mode', false);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      decoration: BoxDecoration(
                        color: !_isAdvancedMode ? kBrandYellow : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.flash_on_rounded,
                            size: 16,
                            color: !_isAdvancedMode ? Colors.black : kTextMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Simple Mode',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: !_isAdvancedMode ? Colors.black : kTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () async {
                      await HapticFeedback.lightImpact();
                      setState(() => _isAdvancedMode = true);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('alert_creation_mode', true);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                      decoration: BoxDecoration(
                        color: _isAdvancedMode ? kBrandYellow : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.science_rounded,
                            size: 16,
                            color: _isAdvancedMode ? Colors.black : kTextMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'SMC Mode',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: _isAdvancedMode ? Colors.black : kTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Select Asset
          Text(
            'Select Asset',
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: kBrandYellow,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          ShakeWidget(
            shakeCount: _assetShakeCount,
            child: GestureDetector(
              onTap: () async {
                await HapticFeedback.lightImpact();
                _showAssetSelectionSheet();
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                decoration: BoxDecoration(
                  color: kBgSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kBorderMuted, width: 1),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.token_outlined, color: kSuccess, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _selectedAssetForAlert != null
                            ? (_selectedAssetForAlert!['name'] ?? _selectedAssetForAlert!['symbol'])
                            : 'Choose Forex, Gold, or Crypto Symbol...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: _selectedAssetForAlert != null ? FontWeight.w700 : FontWeight.w500,
                          color: _selectedAssetForAlert != null ? kTextPrimary : kTextMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.keyboard_arrow_down_rounded, color: kTextMuted),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),

          // Price Target
          Text(
            'Price Target',
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: kSuccess,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: kBgSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kBorderMuted, width: 1),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Current Market Price', style: GoogleFonts.poppins(fontSize: 12, color: kTextMuted)),
                      StreamBuilder<Map<String, double>>(
                        stream: MarketStreamService.instance.priceStream.sampleTime(const Duration(milliseconds: 500)),
                        builder: (context, snapshot) {
                          final prices = snapshot.data ?? MarketStreamService.instance.currentPrices;
                          final sym = _selectedAssetForAlert?['symbol'] as String?;
                          final currentPriceVal = sym != null && prices.containsKey(sym)
                              ? MarketStreamService.formatPrice(sym, prices[sym]!)
                              : sym != null
                                  ? 'Fetching...'
                                  : '0.00';
                          return Text(
                            currentPriceVal,
                            style: GoogleFonts.montserrat(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: kBrandYellow,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Divider(color: kBorderMuted, height: 1),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TRIGGER PRICE',
                        style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w700, color: kTextMuted, letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 4),
                      ShakeWidget(
                        shakeCount: _priceShakeCount,
                        child: TextField(
                          controller: _alertPriceController,
                          focusNode: _priceFocusNode,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: GoogleFonts.montserrat(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: kTextPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: '0.0000',
                            hintStyle: GoogleFonts.montserrat(
                              fontSize: 28,
                              color: kBorderMuted,
                              fontWeight: FontWeight.w800,
                            ),
                            border: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          StreamBuilder<Map<String, double>>(
            stream: MarketStreamService.instance.priceStream.sampleTime(const Duration(milliseconds: 500)),
            builder: (context, snapshot) {
              final prices = snapshot.data ?? MarketStreamService.instance.currentPrices;
              return _buildPriceContextCard(prices);
            },
          ),
          const SizedBox(height: 28),

          // Direction Selector (ABOVE / BELOW)
          Text(
            'Direction',
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: kRedAccent,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: kBgSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kBorderMuted, width: 1),
            ),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      await HapticFeedback.lightImpact();
                      setState(() => _alertDirection = 'ABOVE');
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: _alertDirection == 'ABOVE' ? kSuccess.withValues(alpha: 0.14) : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _alertDirection == 'ABOVE' ? kSuccess : Colors.transparent,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.trending_up_rounded,
                            size: 16,
                            color: _alertDirection == 'ABOVE' ? kSuccess : kTextMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'ABOVE',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: _alertDirection == 'ABOVE' ? kSuccess : kTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      await HapticFeedback.lightImpact();
                      setState(() => _alertDirection = 'BELOW');
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: _alertDirection == 'BELOW' ? kRedAccent.withValues(alpha: 0.14) : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _alertDirection == 'BELOW' ? kRedAccent : Colors.transparent,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.trending_down_rounded,
                            size: 16,
                            color: _alertDirection == 'BELOW' ? kRedAccent : kTextMuted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'BELOW',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: _alertDirection == 'BELOW' ? kRedAccent : kTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),

          // Advanced SMC Mode Options
          if (_isAdvancedMode) ...[
            Text(
              'HTF Bias Timeframe',
              style: GoogleFonts.poppins(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: kBrandYellow,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: ['M15', 'H1', 'H4', 'D1'].map((tf) {
                final isSelected = _selectedTimeframeBias == tf;
                return Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedTimeframeBias = tf),
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: isSelected ? kBrandYellow : kBgSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: isSelected ? kBrandYellow : kBorderMuted),
                      ),
                      child: Center(
                        child: Text(
                          tf,
                          style: GoogleFonts.montserrat(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isSelected ? Colors.black : kTextMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 24),

            Text(
              'SMC Structure Tag',
              style: GoogleFonts.poppins(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: kSuccess,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _biasTag('[OB]'),
                _biasTag('[FVG]'),
                _biasTag('[BOS]'),
                _biasTag('[CHoCH]'),
                _biasTag('[Liquidity Sweep]'),
              ],
            ),
            const SizedBox(height: 28),

            // Auto-Reset Toggle
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Row(
                children: [
                  const Icon(Icons.autorenew_rounded, color: kSuccess, size: 24),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Auto-Reset Alert',
                              style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.bold, color: kTextPrimary),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: kBrandYellow, borderRadius: BorderRadius.circular(4)),
                              child: Text('PRO', style: GoogleFonts.montserrat(fontSize: 8, fontWeight: FontWeight.w900, color: Colors.black)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Automatically re-arms the alert after it triggers.',
                          style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: _autoResetEnabled,
                    activeTrackColor: kSuccess,
                    onChanged: (val) async {
                      await HapticFeedback.lightImpact();
                      if (!widget.isPro) {
                        widget.onShowProUpsell();
                        return;
                      }
                      setState(() => _autoResetEnabled = val);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
          ],

          // Alert Note
          Text(
            'Alert Note (Optional)',
            style: GoogleFonts.poppins(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: kTextPrimary,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            decoration: BoxDecoration(
              color: kBgSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: kBorderMuted, width: 1),
            ),
            child: TextField(
              controller: _alertNoteController,
              keyboardType: TextInputType.text,
              style: GoogleFonts.poppins(fontSize: 15, color: kTextPrimary),
              decoration: InputDecoration(
                hintText: 'Enter level context or strategy note...',
                hintStyle: GoogleFonts.poppins(fontSize: 15, color: kTextMuted),
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                filled: false,
              ),
            ),
          ),
          const SizedBox(height: 28),

          // Custom Trigger Sounds
          Row(
            children: [
              Text(
                'Trigger Sound',
                style: GoogleFonts.poppins(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: kTextPrimary,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: kBrandYellow, borderRadius: BorderRadius.circular(4)),
                child: Text('PRO', style: GoogleFonts.montserrat(fontSize: 8, fontWeight: FontWeight.w900, color: Colors.black)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () async {
              await HapticFeedback.lightImpact();
              if (!widget.isPro) {
                widget.onShowProUpsell();
                return;
              }
              _showSoundSelectionSheet();
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Row(
                children: [
                  const Icon(Icons.music_note_rounded, color: kSuccess, size: 20),
                  const SizedBox(width: 12),
                  Text(
                    (_availableSounds.firstWhere(
                          (s) => s['key'] == _selectedSoundKey,
                          orElse: () => _availableSounds.first,
                        )['label']) ??
                        'Forex Majors Alert',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: kTextPrimary,
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.keyboard_arrow_down_rounded, color: kTextMuted),
                ],
              ),
            ),
          ),

          const SizedBox(height: 36),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: !_isProcessing
                  ? () async {
                      await HapticFeedback.lightImpact();
                      if (!_canCreateAlert) {
                        _triggerCreateAlertValidationFeedback();
                      } else {
                        _activateAlert();
                      }
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: _canCreateAlert ? kSuccess : kSuccess.withValues(alpha: 0.12),
                foregroundColor: _canCreateAlert ? Colors.black : kTextMuted.withValues(alpha: 0.4),
                padding: const EdgeInsets.symmetric(vertical: 18),
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: _isProcessing
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                      ),
                    )
                  : Text(
                      'Save Alert',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _canCreateAlert ? Colors.black : kTextMuted.withValues(alpha: 0.4),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Disclaimer: All alerts generated by FXH Forex & Crypto Alerts are for educational/informational purposes only and do not constitute financial advice. Trading Forex, Gold, and Crypto involves significant risk of loss.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 10,
                color: kTextMuted.withValues(alpha: 0.6),
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _biasTag(String label) {
    final isSelected = _selectedSmcTag == label;
    return GestureDetector(
      onTap: () async {
        await HapticFeedback.lightImpact();
        setState(() {
          _selectedSmcTag = isSelected ? null : label;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? kSuccess : kBgSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? kSuccess : kBorderMuted,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.black : kTextMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildPriceContextCard(Map<String, double> prices) {
    if (_selectedAssetForAlert == null) return const SizedBox.shrink();
    final String symbol = _selectedAssetForAlert!['symbol'] as String;
    final double? livePrice = prices[symbol];
    final String priceText = _alertPriceController.text.trim();
    final double? targetPrice = double.tryParse(priceText);

    if (livePrice == null || targetPrice == null || targetPrice <= 0) {
      return const SizedBox.shrink();
    }

    final double diff = (targetPrice - livePrice).abs();
    final double pct = (diff / livePrice) * 100;
    final String directionSign = targetPrice > livePrice ? '+' : '-';

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: kBgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: kBorderMuted, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_selectedAssetForAlert!['short'] ?? symbol} CONTEXT AT ALERT LEVEL',
            style: GoogleFonts.poppins(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: kBrandYellow,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Distance from live price:', style: GoogleFonts.poppins(fontSize: 12, color: kTextMuted)),
              Text(
                '$directionSign${MarketStreamService.formatPrice(symbol, diff)} (${pct.toStringAsFixed(2)}%)',
                style: GoogleFonts.montserrat(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: targetPrice > livePrice ? kSuccess : kRedAccent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
