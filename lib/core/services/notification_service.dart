import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../router/models.dart';

class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static const _channelId = 'router_control_alerts';
  static const _channelName = 'Router Control Alerts';

  static Future<void> initialize() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('ic_stat_router');
    await _plugin.initialize(const InitializationSettings(android: android));
    _initialized = true;
  }

  static Future<bool> requestPermission() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return (await android?.requestNotificationsPermission()) ?? true;
  }

  static Future<void> showNewDevices(List<ConnectedDevice> devices) async {
    if (devices.isEmpty) return;
    await initialize();
    final first = devices.first;
    final title = devices.length == 1 ? 'New device connected' : '${devices.length} new devices connected';
    final body = devices.length == 1
        ? '${first.hostName ?? first.mac}${first.ip != null ? ' (${first.ip})' : ''}'
        : devices.map((d) => d.hostName ?? d.mac).take(3).join(', ');
    await _show(id: 2000 + first.mac.hashCode.abs() % 500, title: title, body: body);
  }

  static Future<void> showQuotaAlert(int percent, int limitGb) async {
    await initialize();
    await _show(
      id: 3000 + percent,
      title: 'WE Monthly Quota Alert',
      body: 'Usage reached $percent% of your $limitGb GB monthly quota.',
    );
  }

  static Future<void> showTimedUnblock(String mac) async {
    await initialize();
    await _show(
      id: 4000 + mac.hashCode.abs() % 500,
      title: 'Internet restored',
      body: 'Timed pause ended for $mac.',
    );
  }

  static Future<void> _show({required int id, required String title, required String body}) => _plugin.show(
        id,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_stat_router',
          ),
        ),
      );
}
