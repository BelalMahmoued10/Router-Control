import 'package:flutter/services.dart';

class WifiSignalReading {
  const WifiSignalReading({
    required this.rssi,
    required this.frequencyMhz,
    required this.linkSpeedMbps,
    this.ssid,
    this.bssid,
    required this.level,
  });

  final int rssi;
  final int frequencyMhz;
  final int linkSpeedMbps;
  final String? ssid;
  final String? bssid;
  final int level;

  bool get is5Ghz => frequencyMhz >= 4900;
  String get bandLabel => is5Ghz ? '5 GHz' : '2.4 GHz';
}

/// Bridge to MainActivity.kt (`router_control/native`).
class NativeBridge {
  NativeBridge._();
  static const _ch = MethodChannel('router_control/native');

  static Future<WifiSignalReading?> getWifiSignal() async {
    final map = await _ch.invokeMapMethod<String, dynamic>('getWifiSignal');
    if (map == null) return null;
    return WifiSignalReading(
      rssi: (map['rssi'] as num).toInt(),
      frequencyMhz: (map['frequency'] as num).toInt(),
      linkSpeedMbps: (map['linkSpeed'] as num).toInt(),
      ssid: map['ssid'] as String?,
      bssid: map['bssid'] as String?,
      level: (map['level'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<bool> hasLocationPermission() async =>
      (await _ch.invokeMethod<bool>('hasLocationPermission')) ?? false;

  static Future<bool> requestLocationPermission() async =>
      (await _ch.invokeMethod<bool>('requestLocationPermission')) ?? false;

  static Future<bool> requestNotificationPermission() async =>
      (await _ch.invokeMethod<bool>('requestNotificationPermission')) ?? false;

  static Future<bool> isIgnoringBatteryOptimizations() async =>
      (await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations')) ?? false;

  static Future<void> requestIgnoreBatteryOptimizations() =>
      _ch.invokeMethod<void>('requestIgnoreBatteryOptimizations');

  static Future<void> openAppSettings() => _ch.invokeMethod<void>('openAppSettings');
}
