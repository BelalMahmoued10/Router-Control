import 'dart:async';

import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:workmanager/workmanager.dart';

import '../../app/providers.dart';
import '../net/router_http.dart';
import '../router/adapter_registry.dart';
import '../router/models.dart';
import '../router/router_adapter.dart';
import '../storage/database.dart';
import '../storage/device_repository.dart';
import '../storage/repositories.dart';
import '../storage/secure_store.dart';
import 'notification_service.dart';
import 'widget_service.dart';

const _periodicTaskUniqueName = 'router_control_periodic_sync';
const _periodicTaskName = 'router_sync';

/// Workmanager entrypoint. Kept in release builds via `@pragma('vm:entry-point')`.
@pragma('vm:entry-point')
void workmanagerCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      await BackgroundService.runRouterSyncNow();
      return true;
    } catch (_) {
      return false;
    }
  });
}

/// AlarmManager exact-time callback for timed internet unblocks.
@pragma('vm:entry-point')
Future<void> alarmUnblockCallback(int id, Map<String, dynamic> params) async {
  WidgetsFlutterBinding.ensureInitialized();
  final mac = params['mac'] as String?;
  await BackgroundService.runTimedUnblock(mac);
}

class BackgroundService {
  BackgroundService._();

  static Future<void> initialize() async {
    await AndroidAlarmManager.initialize();
    await Workmanager().initialize(workmanagerCallbackDispatcher);
    await Workmanager().registerPeriodicTask(
      _periodicTaskUniqueName,
      _periodicTaskName,
      frequency: const Duration(minutes: 15),
      initialDelay: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
    );
    await WidgetService.registerInteractivity();
  }

  /// Schedules an exact Android alarm to restore a timed-blocked MAC even if the app is closed.
  static Future<void> scheduleTimedUnblock(String mac, DateTime until) async {
    final m = normalizeMac(mac);
    final alarmId = 100000 + (m.hashCode.abs() % 800000);
    await AndroidAlarmManager.oneShotAt(
      until,
      alarmId,
      alarmUnblockCallback,
      exact: true,
      wakeup: true,
      rescheduleOnReboot: true,
      params: {'mac': m},
    );
  }

  static Future<void> runTimedUnblock(String? targetMac) async {
    final db = await AppDatabase.open(singleInstance: false);
    try {
      final devRepo = DeviceRepository(db);
      final events = EventRepository(db);
      final now = DateTime.now();
      final timed = await devRepo.allTimedBlocks();
      final due = <String>[
        for (final tb in timed.values)
          if (tb.isExpiredAt(now) || (targetMac != null && tb.mac == normalizeMac(targetMac))) tb.mac,
      ];
      if (due.isEmpty) return;

      final adapter = await _connectFirstReachable(db);
      if (adapter == null) return;
      try {
        for (final mac in due) {
          await adapter.unblockMac(mac);
          await devRepo.clearTimedBlock(mac);
          await events.add(EventType.unblock, 'Auto-restored internet for $mac', mac: mac);
          await NotificationService.showTimedUnblock(mac);
        }
      } finally {
        await adapter.logout();
        adapter.dispose();
      }
    } finally {
      await db.db.close();
    }
  }

  /// Full periodic background sync: traffic delta, quota alert, new devices,
  /// expired timed blocks, daily schedules, and home-screen widget update.
  static Future<void> runRouterSyncNow() async {
    final db = await AppDatabase.open(singleInstance: false);
    try {
      final kv = KvStore(db);
      final snaps = SnapshotRepository(db);
      final usage = UsageRepository(db, kv);
      final devRepo = DeviceRepository(db);
      final events = EventRepository(db);

      final adapter = await _connectFirstReachable(db);
      if (adapter == null) return;

      int? onlineCount;
      double? downMbps;
      try {
        // 1. Traffic counters + live speed estimate (two quick samples 1.5s apart)
        try {
          final c1 = await adapter.getTrafficCounters();
          await usage.record(c1);
          await Future<void>.delayed(const Duration(milliseconds: 1500));
          final c2 = await adapter.getTrafficCounters();
          await usage.record(c2);
          final sec = c2.at.difference(c1.at).inMilliseconds / 1000.0;
          if (sec > 0.2) {
            final rx = UsageRepository.counterDelta(c1.rxBytes, c2.rxBytes, c2.at.difference(c1.at));
            downMbps = (rx * 8) / (sec * 1e6);
          }
        } catch (_) {}

        // 2. Devices + new device alert
        try {
          final live = await adapter.getDevices();
          onlineCount = live.where((d) => d.online).length;
          await snaps.save('devices', [for (final d in live) d.toJson()]);
          final newlySeen = await devRepo.recordSeen(live);
          if (newlySeen.isNotEmpty) {
            for (final d in newlySeen) {
              await events.add(EventType.newDevice, 'New device: ${d.hostName ?? d.mac}', mac: d.mac);
            }
            await NotificationService.showNewDevices(newlySeen);
          }
        } catch (_) {}

        // 3. Expired timed blocks & daily schedules
        await _enforceBlocksAndSchedules(adapter, devRepo, events, await kv.get('self.mac'));

        // 4. Quota threshold notification
        final now = DateTime.now();
        final quota = await QuotaConfig.load(kv);
        final cycleBytes = await usage.totalSince(quota.cycleStart(now));
        if (quota.limitBytes > 0) {
          final pct = (cycleBytes * 100) ~/ quota.limitBytes;
          final cycleKey = DateFormat('yyyy-MM-dd').format(quota.cycleStart(now));
          for (final t in [quota.warnPercent, quota.critPercent]) {
            if (pct < t) continue;
            final k = 'quota.alert.$cycleKey.$t';
            if (await kv.get(k) == null) {
              await kv.set(k, '1');
              await events.add(EventType.quotaAlert, 'Monthly quota reached $pct% ($t% threshold)');
              await NotificationService.showQuotaAlert(pct, quota.limitGb);
            }
          }
        }

        // 5. Update home-screen widget
        final today = DateTime(now.year, now.month, now.day);
        final todayBytes = await usage.totalSince(today);
        await WidgetService.update(
          todayBytes: todayBytes,
          onlineDevices: onlineCount,
          downMbps: downMbps,
          at: now,
        );
        await events.prune();
      } finally {
        await adapter.logout();
        adapter.dispose();
      }
    } finally {
      await db.db.close();
    }
  }

  static Future<void> _enforceBlocksAndSchedules(
    RouterAdapter adapter,
    DeviceRepository devRepo,
    EventRepository events,
    String? selfMac,
  ) async {
    final now = DateTime.now();
    final timed = await devRepo.allTimedBlocks();
    for (final tb in timed.values) {
      if (!tb.isExpiredAt(now)) continue;
      try {
        await adapter.unblockMac(tb.mac);
        await devRepo.clearTimedBlock(tb.mac);
        await events.add(EventType.unblock, 'Timed pause finished for ${tb.mac}', mac: tb.mac);
        await NotificationService.showTimedUnblock(tb.mac);
      } catch (_) {}
    }

    final schedules = (await devRepo.allSchedules()).where((s) => s.enabled).toList();
    if (schedules.isEmpty) return;

    MacFilterState filter;
    try {
      filter = await adapter.getMacFilter();
    } catch (_) {
      return;
    }

    final byMac = <String, List<BlockSchedule>>{};
    for (final s in schedules) {
      if (selfMac != null && normalizeMac(s.mac) == normalizeMac(selfMac)) continue;
      byMac.putIfAbsent(normalizeMac(s.mac), () => []).add(s);
    }

    for (final entry in byMac.entries) {
      final mac = entry.key;
      final shouldBlock = entry.value.any((s) => s.isActiveAt(now));
      final hasActiveTimed = timed[mac] != null && !timed[mac]!.isExpiredAt(now);
      final isBlocked = filter.contains(mac);
      try {
        if (shouldBlock && !isBlocked) {
          await adapter.blockMac(mac);
          await events.add(EventType.schedule, 'Schedule blocked $mac', mac: mac);
        } else if (!shouldBlock && isBlocked && !hasActiveTimed) {
          await adapter.unblockMac(mac);
          await events.add(EventType.schedule, 'Schedule unblocked $mac', mac: mac);
        }
      } catch (_) {}
    }
  }

  static Future<RouterAdapter?> _connectFirstReachable(AppDatabase db) async {
    final kv = KvStore(db);
    final profiles = await ProfileRepository(db).all();
    if (profiles.isEmpty) return null;
    final activeId = int.tryParse(await kv.get(KvKeys.activeProfile) ?? '');
    final auto = await kv.get(KvKeys.autoSwitch) != '0';
    final ordered = [
      ...profiles.where((p) => p.id == activeId),
      ...profiles.where((p) => p.id != activeId),
    ];
    final order = auto ? ordered : ordered.take(1).toList();
    const secure = SecureStore();

    for (final p in order) {
      if (!await RouterHttp.probe(p)) continue;
      final pwd = await secure.readPassword(p.id!);
      if (pwd == null) continue;
      final adapter = AdapterRegistry.create(p, pwd);
      try {
        await adapter.login();
        return adapter;
      } catch (_) {
        adapter.dispose();
      }
    }
    return null;
  }
}
