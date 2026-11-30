import 'package:flutter_jailbreak_detection/flutter_jailbreak_detection.dart';
import 'package:device_info_plus/device_info_plus.dart';

class DeviceSecurity {
  static Future<Map<String, dynamic>> getDeviceSecurityStatus() async {
    bool isRooted = false;
    bool isDeveloperMode = false;
    String deviceId = '';

    try {
      isRooted = await FlutterJailbreakDetection.jailbroken;
      isDeveloperMode = await FlutterJailbreakDetection.developerMode;
    } catch (e) {
      isRooted = false;
    }

    try {
      final deviceInfo = DeviceInfoPlugin();
      final androidInfo = await deviceInfo.androidInfo;
      deviceId = androidInfo.id;
    } catch (e) {
      deviceId = 'unknown';
    }

    return {
      'is_rooted': isRooted,
      'is_developer_mode': isDeveloperMode,
      'device_id': deviceId,
    };
  }
}
