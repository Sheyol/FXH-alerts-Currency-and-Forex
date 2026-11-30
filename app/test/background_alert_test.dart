import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fxh_forex_crypto_alerts/core/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  AndroidFlutterLocalNotificationsPlugin.registerWith();

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'background alert posts an Android alarm with the selected sound',
    () async {
      final notifications = <Map<Object?, Object?>>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'show') {
          notifications.add(
            call.arguments['platformSpecifics'] as Map<Object?, Object?>,
          );
        }
        return true;
      });

      await NotificationService.handleInternalMessage(
        const RemoteMessage(
          data: {'symbol': 'BTCUSDT', 'sound_key': 'boom_alert'},
        ),
      );

      expect(notifications.single['channelId'], 'boom_channel_v11');
      expect(notifications.single['sound'], 'boom_alert');
      expect(notifications.single['playSound'], isTrue);
      expect(notifications.single['additionalFlags'], contains(4));
    },
  );

  test('fallback posting preserves a silent alert', () async {
    final notifications = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'show') {
        notifications.add(
          call.arguments['platformSpecifics'] as Map<Object?, Object?>,
        );
        if (notifications.length == 1) throw PlatformException(code: 'test');
      }
      return true;
    });

    await NotificationService.handleInternalMessage(
      const RemoteMessage(data: {'symbol': 'EURUSD', 'sound_key': 'silent'}),
    );

    expect(notifications, hasLength(2));
    for (final notification in notifications) {
      expect(notification['channelId'], 'silent_channel_v11');
      expect(notification['playSound'], isFalse);
      expect(notification['fullScreenIntent'], isFalse);
    }
  });
}
