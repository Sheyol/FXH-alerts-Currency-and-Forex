import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audioplayers/audioplayers.dart';
import '../../firebase_options.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (e) {
    debugPrint('Background isolate Firebase init failed: $e');
  }
  await NotificationService.handleInternalMessage(message);
}

@pragma('vm:entry-point')
void onDidReceiveBackgroundNotificationResponse(NotificationResponse response) async {
  await NotificationService.stopAlarmLoop();

  if (response.actionId == 'stop_alarm') {
    if (response.id != null) {
      await NotificationService._notificationsPlugin.cancel(id: response.id!);
    }
    if (response.payload != null) {
      await NotificationService._handleNotificationDismiss(response.payload);
    }
    return;
  }
  if (response.id != null) {
    await FlutterLocalNotificationsPlugin().cancel(id: response.id!);
  }
  if (response.payload != null) {
    await NotificationService._handleNotificationDismiss(response.payload);
  }
}

class NotificationService {
  static final StreamController<String> _onNotificationTapController =
      StreamController<String>.broadcast();
  static Stream<String> get onNotificationTap => _onNotificationTapController.stream;

  static String? _pendingNotificationSymbol;
  static String? get pendingNotificationSymbol => _pendingNotificationSymbol;
  static void clearPendingNotificationSymbol() => _pendingNotificationSymbol = null;

  static void _dispatchTap(String symbol) {
    _pendingNotificationSymbol = symbol;
    if (_onNotificationTapController.hasListener) {
      _onNotificationTapController.add(symbol);
    }
  }

  static final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  static const String _persistentChannelId = 'monitoring_channel';
  static const int _persistentNotificationId = 888;

  static final AudioPlayer _alarmPlayer = AudioPlayer(playerId: 'fxh_alarm_player');

  static const String _channelVersion = 'v11';
  static const List<String> _legacyChannelVersions = ['v7', 'v8', 'v9', 'v10'];

  static const AndroidNotificationChannel _boomChannel = AndroidNotificationChannel(
    'boom_channel_$_channelVersion',
    'Crypto & High-Urgency Alerts',
    description: 'High-urgency alerts for Crypto Majors and Altcoins',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('boom_alert'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
  );

  static const AndroidNotificationChannel _volatilityChannel = AndroidNotificationChannel(
    'volatility_channel_$_channelVersion',
    'Forex & Gold Alerts',
    description: 'Alerts for Forex Majors, Crosses, and Gold',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('volatility_alert'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
  );

  static const AndroidNotificationChannel _stepChannel = AndroidNotificationChannel(
    'step_channel_$_channelVersion',
    'Metals & Indices Alerts',
    description: 'Alerts for Silver, Oil, and Global Indices',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('step_alert'),
    audioAttributesUsage: AudioAttributesUsage.alarm,
    enableVibration: true,
  );

  static const AndroidNotificationChannel _silentChannel = AndroidNotificationChannel(
    'silent_channel_$_channelVersion',
    'Silent Alerts',
    description: 'Silent notifications during quiet hours',
    importance: Importance.low,
    playSound: false,
    showBadge: false,
  );

  static const AndroidNotificationChannel _persistentChannel = AndroidNotificationChannel(
    _persistentChannelId,
    'App Status',
    description: 'Shows that the app is monitoring alerts',
    importance: Importance.low,
    showBadge: false,
  );

  static const AndroidNotificationChannel _proximityChannel = AndroidNotificationChannel(
    'proximity_warning_channel',
    'Proximity Warnings',
    description: 'Pre-alerts for approaching levels',
    importance: Importance.max,
    playSound: true,
  );

  static const AndroidNotificationChannel _fallbackChannel = AndroidNotificationChannel(
    'basic_fallback_channel',
    'Basic Notifications',
    description: 'Fallback channel for alerts',
    importance: Importance.max,
    playSound: true,
  );

  static const String _dndOverridePrefKey = 'dnd_override_enabled';

  static AndroidNotificationChannel _dndVariantOf(AndroidNotificationChannel base) =>
      AndroidNotificationChannel(
        '${base.id}_dnd',
        '${base.name} (Critical)',
        description: base.description,
        importance: base.importance,
        playSound: base.playSound,
        sound: base.sound,
        audioAttributesUsage: base.audioAttributesUsage,
        enableVibration: base.enableVibration,
        bypassDnd: true,
      );

  static AndroidFlutterLocalNotificationsPlugin? _resolveAndroid() =>
      _notificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  static const MethodChannel _dndChannel =
      MethodChannel('com.fxh.forex_crypto_alerts/dnd');

  static Future<bool> isDeviceInDnd() async {
    try {
      return await _dndChannel.invokeMethod<bool>('isDndActive') ?? false;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> hasDndOverrideAccess() async {
    final android = _resolveAndroid();
    if (android == null) return false;
    return await android.hasNotificationPolicyAccess() ?? false;
  }

  static Future<bool> isDndOverrideActive() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_dndOverridePrefKey) ?? false)) return false;
      return await hasDndOverrideAccess();
    } catch (e) {
      return false;
    }
  }

  static Future<bool> setDndOverride(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();

    if (!enabled) {
      await prefs.setBool(_dndOverridePrefKey, false);
      return false;
    }

    final android = _resolveAndroid();
    if (android == null) return false;

    bool granted = await android.hasNotificationPolicyAccess() ?? false;
    if (!granted) {
      granted = await android.requestNotificationPolicyAccess() ?? false;
    }
    if (!granted) {
      await prefs.setBool(_dndOverridePrefKey, false);
      return false;
    }

    await _createDndChannels(android);
    await prefs.setBool(_dndOverridePrefKey, true);
    return true;
  }

  static Future<void> _createDndChannels(
    AndroidFlutterLocalNotificationsPlugin androidPlugin,
  ) async {
    for (final base in [_boomChannel, _volatilityChannel, _stepChannel]) {
      await androidPlugin.createNotificationChannel(_dndVariantOf(base));
    }
  }

  static Future<void> _createChannels(
    AndroidFlutterLocalNotificationsPlugin androidPlugin,
  ) async {
    for (final version in _legacyChannelVersions) {
      for (final base in ['boom_channel', 'volatility_channel', 'step_channel', 'silent_channel']) {
        try {
          await androidPlugin.deleteNotificationChannel(channelId: '${base}_$version');
        } catch (_) {}
      }
    }

    await androidPlugin.createNotificationChannel(_boomChannel);
    await androidPlugin.createNotificationChannel(_volatilityChannel);
    await androidPlugin.createNotificationChannel(_stepChannel);
    await androidPlugin.createNotificationChannel(_silentChannel);
    await androidPlugin.createNotificationChannel(_persistentChannel);
    await androidPlugin.createNotificationChannel(_proximityChannel);
    await androidPlugin.createNotificationChannel(_fallbackChannel);

    try {
      final prefs = await SharedPreferences.getInstance();
      final optedIn = prefs.getBool(_dndOverridePrefKey) ?? false;
      if (optedIn && (await androidPlugin.hasNotificationPolicyAccess() ?? false)) {
        await _createDndChannels(androidPlugin);
      }
    } catch (e) {
      debugPrint('Error creating DnD channels: $e');
    }
  }

  static bool _initialized = false;
  static bool _fcmListenersRegistered = false;
  static final Map<String, DateTime> _recentTriggerTimes = {};

  /// Mandatory Mobile Alarm Rule #3:
  /// Use Default `AudioContext` in `startAlarmLoop()` with `ReleaseMode.loop` and `AssetSource('sounds/$fileName.wav')`.
  static Future<void> startAlarmLoop(String soundKey) async {
    debugPrint('🎵 startAlarmLoop requested for key: $soundKey');
    try {
      await stopAlarmLoop();

      if (soundKey == 'silent') {
        return;
      }

      String assetPath = 'sounds/boom_alert.wav';
      if (soundKey == 'boom_alert' ||
          soundKey == 'crypto_majors' ||
          soundKey == 'default' ||
          soundKey == 'alert_1' ||
          soundKey == 'alert_4') {
        assetPath = 'sounds/boom_alert.wav';
      } else if (soundKey == 'step_alert' || soundKey == 'metals' || soundKey == 'alert_3') {
        assetPath = 'sounds/step_alert.wav';
      } else if (soundKey == 'volatility_alert' || soundKey == 'major_fx' || soundKey == 'alert_2') {
        assetPath = 'sounds/volatility_alert.wav';
      }

      await _alarmPlayer.setVolume(1.0);
      await _alarmPlayer.setReleaseMode(ReleaseMode.loop);
      await _alarmPlayer.play(AssetSource(assetPath));
    } catch (e) {
      debugPrint('❌ Error in startAlarmLoop: $e');
    }
  }

  static Future<void> stopAlarmLoop() async {
    try {
      await _alarmPlayer.stop();
    } catch (e) {
      debugPrint('❌ Error in stopAlarmLoop: $e');
    }
  }

  static Future<void> ensureInitialized() async {
    if (kIsWeb) return;
    if (_initialized) return;

    // Mandatory Mobile Alarm Rule #5: Pass '@mipmap/launcher_icon' to AndroidInitializationSettings
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/launcher_icon');

    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) async {
        await stopAlarmLoop();
        if (response.actionId == 'stop_alarm') {
          if (response.id != null) {
            await _notificationsPlugin.cancel(id: response.id!);
          }
          if (response.payload != null) {
            await _handleNotificationDismiss(response.payload);
          }
          return;
        }
        if (response.id != null) {
          await _notificationsPlugin.cancel(id: response.id!);
        }
        if (response.payload != null) {
          await _handleNotificationDismiss(response.payload);
          _dispatchTap(response.payload!);
        }
      },
      onDidReceiveBackgroundNotificationResponse: onDidReceiveBackgroundNotificationResponse,
    );
    _initialized = true;

  }

  static Future<bool> isWebPushAuthorized() async {
    if (!kIsWeb) return true;
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      return settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> requestWebPushToken() async {
    if (!kIsWeb) {
      return await FirebaseMessaging.instance.getToken();
    }
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      final allowed = settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (!allowed) return null;

      final token = await FirebaseMessaging.instance.getToken(
        vapidKey: DefaultFirebaseOptions.webVapidKey,
      );
      if (token != null && token.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('web_fcm_token', token);
      }
      return token;
    } catch (e) {
      debugPrint('Web push token request failed: $e');
      return null;
    }
  }

  static Future<void> initialize() async {
    if (kIsWeb) {
      if (!_fcmListenersRegistered) {
        _fcmListenersRegistered = true;
        try {
          FirebaseMessaging.onMessage.listen((msg) async {
            await handleInternalMessage(msg, isForeground: true);
          });
        } catch (e) {
          debugPrint('Web FCM foreground listener skipped: $e');
        }
      }
      _initialized = true;
      return;
    }
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/launcher_icon');

    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _notificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) async {
        await stopAlarmLoop();
        if (response.actionId == 'stop_alarm') {
          if (response.id != null) {
            await _notificationsPlugin.cancel(id: response.id!);
          }
          if (response.payload != null) {
            await _handleNotificationDismiss(response.payload);
          }
          return;
        }
        if (response.id != null) {
          await _notificationsPlugin.cancel(id: response.id!);
        }
        if (response.payload != null) {
          await _handleNotificationDismiss(response.payload);
          _dispatchTap(response.payload!);
        }
      },
      onDidReceiveBackgroundNotificationResponse: onDidReceiveBackgroundNotificationResponse,
    );
    _initialized = true;

    final androidPlugin = _notificationsPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin != null) {
      await _createChannels(androidPlugin);
    }

    // Mandatory Mobile Alarm Rule #4: Register FCM listeners BEFORE requesting permissions!
    if (!_fcmListenersRegistered) {
      _fcmListenersRegistered = true;
      FirebaseMessaging.onMessage.listen((msg) async {
        await handleInternalMessage(msg, isForeground: true);
      });

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final symbol = message.data['symbol']?.toString();
        if (symbol != null) {
          _dispatchTap(symbol);
        }
      });

      FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
        if (message != null) {
          final symbol = message.data['symbol']?.toString();
          if (symbol != null) {
            _dispatchTap(symbol);
          }
        }
      });

      _notificationsPlugin.getNotificationAppLaunchDetails().then((details) {
        if (details != null && details.didNotificationLaunchApp) {
          final payload = details.notificationResponse?.payload;
          if (payload != null) {
            _dispatchTap(payload);
          }
        }
      });
    }

    if (androidPlugin != null) {
      try {
        await Permission.notification.request();
      } catch (e) {
        debugPrint('Notification permission request deferred: $e');
      }
    }
  }

  static Future<void> showPersistentNotification({int? activeCount, List<String>? activeSymbols}) async {
    if (kIsWeb) return;
    await ensureInitialized();
    String body = 'Monitoring your Forex & Crypto alerts. You can close the app.';
    if (activeCount != null && activeCount > 0) {
      final String symbolsStr = activeSymbols != null && activeSymbols.isNotEmpty
          ? ': ${activeSymbols.take(3).join(', ')}${activeSymbols.length > 3 ? "..." : ""}'
          : '';
      body = 'Monitoring $activeCount active alert${activeCount > 1 ? "s" : ""}$symbolsStr.';
    } else if (activeCount == 0) {
      body = 'No active alerts set.';
    }

    await _notificationsPlugin.show(
      id: _persistentNotificationId,
      title: 'FXH Forex & Crypto Active',
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _persistentChannelId,
          'App Status',
          channelDescription: 'Shows that the app is monitoring alerts',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
          showWhen: false,
          category: AndroidNotificationCategory.service,
        ),
      ),
    );
  }

  static int _getNotificationId(String symbol) {
    return (symbol.hashCode % 2147483647).abs();
  }

  static Future<void> cancelPersistentNotification() async {
    if (kIsWeb) return;
    await _notificationsPlugin.cancel(id: _persistentNotificationId);
  }

  static Future<void> cancelBySymbol(String symbol) async {
    await stopAlarmLoop();
    if (kIsWeb) return;
    final int id = _getNotificationId(symbol);
    await _notificationsPlugin.cancel(id: id);
  }

  static Future<void> _handleNotificationDismiss(String? symbol) async {
    await stopAlarmLoop();
    if (symbol == null) return;
    try {
      SupabaseClient? client;
      try {
        client = Supabase.instance.client;
      } catch (_) {
        await Supabase.initialize(
          url: const String.fromEnvironment(
            'SUPABASE_URL',
            defaultValue: 'https://nftmwmeawrurwupcswhl.supabase.co',
          ).trim(),
          anonKey: const String.fromEnvironment(
            'SUPABASE_ANON_KEY',
            defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5mdG13bWVhd3J1cnd1cGNzd2hsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzgxODQyMDgsImV4cCI6MjA5Mzc2MDIwOH0.zTwmLLN-X_C8K0rVntbUn5W7c4Pkj7fBgRP_4GFMhQU',
          ).trim(),
        );
        client = Supabase.instance.client;
      }
      final userId = client.auth.currentUser?.id;
      if (userId != null) {
        await client
            .from('user_alerts')
            .update({'status': 'dismissed'})
            .eq('user_id', userId)
            .eq('symbol', symbol)
            .eq('status', 'triggered');
      }
    } catch (e) {
      debugPrint('Error updating alert status from notification callback: $e');
    }
  }

  static Future<void> handleInternalMessage(
    RemoteMessage message, {
    bool isForeground = false,
  }) async {
    RemoteNotification? notification = message.notification;

    if (notification != null || message.data.isNotEmpty) {
      final String title = notification?.title ?? message.data['title'] ?? 'FXH ALERT TRIGGERED!';
      final String body = notification?.body ?? message.data['body'] ?? 'Price target hit!';
      final String category = message.data['category'] ?? 'Forex Majors';
      final String soundKey = message.data['sound_key'] ?? '';

      AndroidNotificationChannel channel;
      if (soundKey == 'boom_alert' ||
          soundKey == 'crypto_majors' ||
          soundKey == 'alert_1' ||
          soundKey == 'alert_4' ||
          category == 'Crypto Majors') {
        channel = _boomChannel;
      } else if (soundKey == 'step_alert' ||
          soundKey == 'metals' ||
          soundKey == 'alert_3' ||
          category == 'Gold & Metals') {
        channel = _stepChannel;
      } else {
        channel = _volatilityChannel;
      }

      bool suppressSound = false;
      try {
        final prefs = await SharedPreferences.getInstance();
        final quietEnabled = prefs.getBool('quiet_hours_enabled') ?? false;
        if (quietEnabled) {
          final startHour = prefs.getInt('quiet_hours_start_hour') ?? 2;
          final startMin = prefs.getInt('quiet_hours_start_min') ?? 0;
          final endHour = prefs.getInt('quiet_hours_end_hour') ?? 6;
          final endMin = prefs.getInt('quiet_hours_end_min') ?? 0;

          final now = DateTime.now();
          final nowMinutes = now.hour * 60 + now.minute;
          final startMinutes = startHour * 60 + startMin;
          final endMinutes = endHour * 60 + endMin;

          if (startMinutes < endMinutes) {
            if (nowMinutes >= startMinutes && nowMinutes <= endMinutes) {
              suppressSound = true;
            }
          } else {
            if (nowMinutes >= startMinutes || nowMinutes <= endMinutes) {
              suppressSound = true;
            }
          }
        }
      } catch (e) {
        debugPrint('Error evaluating quiet hours: $e');
      }

      final bool dndOverrideActive = await isDndOverrideActive();
      final bool isSilent = soundKey == 'silent' || (suppressSound && !dndOverrideActive);

      if (!isSilent && dndOverrideActive) {
        channel = _dndVariantOf(channel);
      }

      final String? symbol = message.data['symbol']?.toString();
      final String dedupeKey = '${symbol ?? ''}_${message.data['target'] ?? message.data['target_price'] ?? ''}';
      final DateTime nowTime = DateTime.now();
      final DateTime? lastTime = _recentTriggerTimes[dedupeKey];
      if (lastTime != null && nowTime.difference(lastTime).inSeconds < 8) {
        return;
      }
      _recentTriggerTimes[dedupeKey] = nowTime;

      final int notificationId = symbol != null ? _getNotificationId(symbol) : DateTime.now().millisecondsSinceEpoch ~/ 1000;

      if (kIsWeb) {
        if (isForeground && !isSilent) {
          await startAlarmLoop(soundKey.isEmpty ? 'boom_alert' : soundKey);
        }
        return;
      }

      try {
        // Android can play the channel sound while the Flutter isolate is backgrounded.
        await ensureInitialized();
        await _notificationsPlugin.show(
          id: notificationId,
          title: title,
          body: body,
          payload: symbol,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              isSilent ? _silentChannel.id : channel.id,
              isSilent ? _silentChannel.name : channel.name,
              channelDescription: isSilent ? _silentChannel.description : channel.description,
              importance: isSilent ? Importance.low : Importance.max,
              priority: isSilent ? Priority.low : Priority.high,
              sound: isSilent ? null : channel.sound,
              playSound: !isSilent,
              channelBypassDnd: !isSilent && dndOverrideActive,
              enableVibration: !isSilent,
              vibrationPattern: isSilent ? null : Int64List.fromList([0, 1000, 500, 1000]),
              audioAttributesUsage: AudioAttributesUsage.alarm,
              category: AndroidNotificationCategory.alarm,
              fullScreenIntent: !isSilent,
              additionalFlags: isSilent ? null : Int32List.fromList([4]),
              autoCancel: false,
              actions: const <AndroidNotificationAction>[
                AndroidNotificationAction(
                  'stop_alarm',
                  'STOP ALARM',
                  showsUserInterface: false,
                  cancelNotification: true,
                ),
              ],
            ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: true,
              presentSound: !isSilent,
            ),
          ),
        );
      } catch (e) {
        debugPrint('Could not post alarm notification: $e');
        await _notificationsPlugin.show(
          id: notificationId,
          title: title,
          body: body,
          payload: symbol,
          notificationDetails: NotificationDetails(
            android: isSilent
                ? AndroidNotificationDetails(
                    _silentChannel.id,
                    _silentChannel.name,
                    importance: Importance.low,
                    priority: Priority.low,
                    playSound: false,
                    enableVibration: false,
                  )
                : const AndroidNotificationDetails(
                    'basic_fallback_channel',
                    'Basic Notifications',
                    channelDescription: 'Fallback channel for alerts',
                    importance: Importance.max,
                    priority: Priority.high,
                  ),
            iOS: DarwinNotificationDetails(
              presentAlert: true,
              presentBadge: true,
              presentSound: !isSilent,
            ),
          ),
        );
      } finally {
        if (isForeground && !isSilent) {
          await startAlarmLoop(soundKey.isEmpty ? 'boom_alert' : soundKey);
        }
      }
    }
  }

  static Future<void> showLocalProximityWarning({
    required String symbol,
    required String displayName,
    required double targetPrice,
    required double diffPercent,
  }) async {
    await ensureInitialized();
    final int notificationId = _getNotificationId('$symbol-proximity');
    const String title = '⚠️ Proximity Warning';
    final String body = '$displayName approaching your alert level — ${diffPercent.toStringAsFixed(2)}% away.';

    try {
      await _notificationsPlugin.show(
        id: notificationId,
        title: title,
        body: body,
        payload: symbol,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'proximity_warning_channel',
            'Proximity Warnings',
            channelDescription: 'Pre-alerts for approaching levels',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Error showing proximity warning: $e');
    }
  }
}
