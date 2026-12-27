import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/services/background_service.dart';
import 'core/services/notification_service.dart';
import 'core/storage/database.dart';
import 'core/storage/repositories.dart';
import 'features/devices/devices_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await AppDatabase.open();
  final kv = KvStore(db);
  final lang = await kv.get(KvKeys.locale) ?? 'ar';
  final theme = parseThemeMode(await kv.get(KvKeys.themeMode));
  final lockEnabled = await kv.get('lock.enabled') == '1';

  await NotificationService.initialize();
  unawaited(NotificationService.requestPermission());
  try {
    await BackgroundService.initialize();
  } catch (_) {
    // Non-Android / test host fallback.
  }

  runApp(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      localeProvider.overrideWith((ref) => Locale(lang)),
      themeModeProvider.overrideWith((ref) => theme),
      timedUnblockSchedulerProvider.overrideWithValue(BackgroundService.scheduleTimedUnblock),
      newDeviceNotifierProvider.overrideWithValue(NotificationService.showNewDevices),
    ],
    child: RouterControlApp(initialLocked: lockEnabled),
  ));
}
