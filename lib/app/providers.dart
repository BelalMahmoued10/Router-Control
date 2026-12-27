import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/connection/connection_controller.dart';
import '../core/router/models.dart';
import '../core/storage/database.dart';
import '../core/storage/device_repository.dart';
import '../core/storage/repositories.dart';
import '../core/storage/secure_store.dart';

class KvKeys {
  KvKeys._();
  static const activeProfile = 'active_profile';
  static const autoSwitch = 'auto_switch';
  static const locale = 'locale';
  static const themeMode = 'theme_mode';
}

/// Overridden in main() with the opened database.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('databaseProvider not overridden'));

final kvProvider = Provider((ref) => KvStore(ref.watch(databaseProvider)));
final profileRepoProvider = Provider((ref) => ProfileRepository(ref.watch(databaseProvider)));
final snapshotRepoProvider = Provider((ref) => SnapshotRepository(ref.watch(databaseProvider)));
final eventRepoProvider = Provider((ref) => EventRepository(ref.watch(databaseProvider)));
final usageRepoProvider = Provider((ref) => UsageRepository(ref.watch(databaseProvider), ref.watch(kvProvider)));
final deviceRepoProvider = Provider((ref) => DeviceRepository(ref.watch(databaseProvider)));
final secureStoreProvider = Provider((ref) => const SecureStore());

final profilesProvider = FutureProvider<List<RouterProfile>>((ref) => ref.watch(profileRepoProvider).all());

final connectionProvider =
    NotifierProvider<ConnectionController, RouterConnection>(ConnectionController.new);

final autoSwitchProvider = FutureProvider<bool>(
    (ref) async => await ref.watch(kvProvider).get(KvKeys.autoSwitch) != '0');

final localeProvider = StateProvider<Locale>((ref) => const Locale('ar'));
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

final quotaConfigProvider = FutureProvider<QuotaConfig>((ref) => QuotaConfig.load(ref.watch(kvProvider)));

/// Live router identity; refreshes whenever the session changes.
final deviceInfoProvider = FutureProvider.autoDispose<DeviceInfo?>((ref) async {
  final adapter = ref.watch(connectionProvider.select((c) => c.adapter));
  return adapter?.getDeviceInfo();
});

ThemeMode parseThemeMode(String? s) => switch (s) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
