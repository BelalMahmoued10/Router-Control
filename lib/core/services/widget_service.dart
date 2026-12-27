import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import '../../ui/widgets/common.dart';
import 'background_service.dart';

/// Home-screen widget background tap handler. Must be top-level + vm:entry-point
/// so Dart AOT tree-shaking keeps it in release APKs.
@pragma('vm:entry-point')
Future<void> widgetBackgroundCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri?.host == 'refresh') {
    await BackgroundService.runRouterSyncNow();
  }
}

class WidgetService {
  WidgetService._();
  static const _androidProvider = 'RouterWidgetProvider';

  static Future<void> registerInteractivity() => HomeWidget.registerInteractivityCallback(widgetBackgroundCallback);

  static Future<void> update({
    required int todayBytes,
    int? onlineDevices,
    double? downMbps,
    DateTime? at,
  }) async {
    try {
      await HomeWidget.saveWidgetData<String>('usage_today', formatBytes(todayBytes));
      await HomeWidget.saveWidgetData<String>('online_devices', onlineDevices?.toString() ?? '—');
      await HomeWidget.saveWidgetData<String>('line_speed', downMbps == null ? '—' : formatMbps(downMbps));
      await HomeWidget.saveWidgetData<String>('updated_at', DateFormat('HH:mm').format(at ?? DateTime.now()));
      await HomeWidget.updateWidget(name: _androidProvider, androidName: _androidProvider);
    } catch (_) {
      // Widget may not be pinned on home screen yet.
    }
  }
}
