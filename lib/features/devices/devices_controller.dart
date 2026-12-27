import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:network_info_plus/network_info_plus.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/storage/device_repository.dart';
import '../../core/storage/repositories.dart';

/// Unified view of a device combining live router state + local metadata/blocks/schedules.
class ManagedDevice {
  const ManagedDevice({
    required this.mac,
    this.ip,
    this.hostName,
    this.customName,
    this.type = DeviceType.other,
    this.known = false,
    this.online = false,
    this.kind = ConnectionKind.unknown,
    this.rssi,
    this.linkRateMbps,
    this.port,
    this.blocked = false,
    this.isSelf = false,
    this.timedBlock,
    this.schedules = const [],
  });

  final String mac;
  final String? ip;
  final String? hostName;
  final String? customName;
  final DeviceType type;
  final bool known;
  final bool online;
  final ConnectionKind kind;
  final int? rssi;
  final int? linkRateMbps;
  final String? port;
  final bool blocked;
  final bool isSelf;
  final TimedBlock? timedBlock;
  final List<BlockSchedule> schedules;

  String get displayName {
    if (customName != null && customName!.trim().isNotEmpty) return customName!.trim();
    if (hostName != null && hostName!.trim().isNotEmpty && hostName != '*') return hostName!.trim();
    return mac;
  }
}

class DevicesState {
  const DevicesState({
    this.loading = false,
    this.busyMacs = const {},
    this.devices = const [],
    this.selfMac,
    this.lastSync,
    this.error,
  });

  final bool loading;
  final Set<String> busyMacs;
  final List<ManagedDevice> devices;
  final String? selfMac;
  final DateTime? lastSync;
  final Object? error;

  DevicesState copyWith({
    bool? loading,
    Set<String>? busyMacs,
    List<ManagedDevice>? devices,
    String? selfMac,
    DateTime? lastSync,
    Object? error,
    bool clearError = false,
  }) =>
      DevicesState(
        loading: loading ?? this.loading,
        busyMacs: busyMacs ?? this.busyMacs,
        devices: devices ?? this.devices,
        selfMac: selfMac ?? this.selfMac,
        lastSync: lastSync ?? this.lastSync,
        error: clearError ? null : (error ?? this.error),
      );
}

/// Hooks filled in Phase 3 for Android AlarmManager & local notifications.
final timedUnblockSchedulerProvider = Provider<Future<void> Function(String mac, DateTime until)>(
  (_) => (_, __) async {},
);
final newDeviceNotifierProvider = Provider<Future<void> Function(List<ConnectedDevice> devices)>(
  (_) => (_) async {},
);

final devicesProvider = NotifierProvider<DevicesController, DevicesState>(DevicesController.new);

class DevicesController extends Notifier<DevicesState> {
  Timer? _expiryTimer;

  @override
  DevicesState build() {
    ref.onDispose(() {
      _expiryTimer?.cancel();
      _expiryTimer = null;
    });

    ref.listen(connectionProvider, (prev, next) {
      if (next.isOnline) {
        unawaited(refresh());
      } else {
        unawaited(_loadOffline());
      }
    });

    _expiryTimer = Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_checkExpiredTimedBlocks()));

    Future.microtask(() async {
      await _loadOffline();
      if (ref.read(connectionProvider).isOnline) await refresh();
    });
    return const DevicesState(loading: true);
  }

  Future<void> refresh() async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) {
      await _loadOffline();
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final live = await adapter.getDevices();
      MacFilterState macFilter = const MacFilterState();
      try {
        macFilter = await adapter.getMacFilter();
      } catch (_) {}

      final snaps = ref.read(snapshotRepoProvider);
      await snaps.save('devices', [for (final d in live) d.toJson()]);
      await snaps.save('mac_filter_macs', [for (final e in macFilter.entries) e.mac]);
      await snaps.save('mac_filter_count', {'count': macFilter.entries.length});

      final repo = ref.read(deviceRepoProvider);
      final newlySeen = await repo.recordSeen(live);
      if (newlySeen.isNotEmpty) {
        final events = ref.read(eventRepoProvider);
        for (final d in newlySeen) {
          await events.add(
            EventType.newDevice,
            'New device connected: ${d.hostName ?? d.mac} (${d.ip ?? 'no IP'})',
            mac: d.mac,
          );
        }
        await ref.read(newDeviceNotifierProvider)(newlySeen);
      }

      final selfMac = await _detectSelfMac(live);
      final blockedSet = {for (final e in macFilter.entries) e.mac};
      final merged = await _merge(live: live, blockedMacs: blockedSet, selfMac: selfMac);

      state = state.copyWith(
        loading: false,
        devices: merged,
        selfMac: selfMac,
        lastSync: DateTime.now(),
        clearError: true,
      );
      await _checkExpiredTimedBlocks();
    } catch (e) {
      state = state.copyWith(loading: false, error: e);
    }
  }

  Future<void> _loadOffline() async {
    final snaps = ref.read(snapshotRepoProvider);
    var live = <ConnectedDevice>[];
    var blocked = <String>{};
    DateTime? at;

    final devSnap = await snaps.load('devices');
    if (devSnap != null && devSnap.data is List) {
      live = (devSnap.data as List)
          .whereType<Map>()
          .map((m) => ConnectedDevice.fromJson(Map<String, Object?>.from(m)))
          .toList();
      at = devSnap.at;
    }
    final macSnap = await snaps.load('mac_filter_macs');
    if (macSnap != null && macSnap.data is List) {
      blocked = (macSnap.data as List).whereType<String>().map(normalizeMac).toSet();
    }
    final selfMac = await ref.read(kvProvider).get('self.mac');
    final merged = await _merge(live: live, blockedMacs: blocked, selfMac: selfMac);
    state = state.copyWith(loading: false, devices: merged, selfMac: selfMac, lastSync: at);
  }

  /// Matches the phone's Wi-Fi IPv4 (via network_info_plus) against the router's
  /// device table to resolve the real MAC (bypassing Android Randomized MAC).
  Future<String?> _detectSelfMac(List<ConnectedDevice> live) async {
    final kv = ref.read(kvProvider);
    try {
      final ip = await NetworkInfo().getWifiIP();
      if (ip != null && ip.isNotEmpty) {
        for (final d in live) {
          if (d.ip == ip) {
            await kv.set('self.mac', d.mac);
            return d.mac;
          }
        }
      }
    } catch (_) {
      // Fall back to last detected self MAC (e.g. when connected via VPN).
    }
    return kv.get('self.mac');
  }

  Future<List<ManagedDevice>> _merge({
    required List<ConnectedDevice> live,
    required Set<String> blockedMacs,
    required String? selfMac,
  }) async {
    final repo = ref.read(deviceRepoProvider);
    final meta = await repo.allMeta();
    final timed = await repo.allTimedBlocks();
    final schedules = await repo.allSchedules();

    final schedByMac = <String, List<BlockSchedule>>{};
    for (final s in schedules) {
      schedByMac.putIfAbsent(s.mac, () => []).add(s);
    }

    final liveByMac = {for (final d in live) d.mac: d};
    final allMacs = <String>{...liveByMac.keys, ...meta.keys, ...blockedMacs};

    final list = <ManagedDevice>[];
    for (final mac in allMacs) {
      final d = liveByMac[mac];
      final m = meta[mac];
      final isSelf = selfMac != null && mac == normalizeMac(selfMac);
      list.add(ManagedDevice(
        mac: mac,
        ip: d?.ip ?? m?.lastIp,
        hostName: d?.hostName ?? m?.lastHost,
        customName: m?.customName,
        type: m?.type ?? DeviceType.other,
        known: m?.known ?? false,
        online: d?.online ?? false,
        kind: d?.kind ?? ConnectionKind.unknown,
        rssi: d?.rssi,
        linkRateMbps: d?.linkRateMbps,
        port: d?.port,
        blocked: blockedMacs.contains(mac),
        isSelf: isSelf,
        timedBlock: timed[mac],
        schedules: schedByMac[mac] ?? const [],
      ));
    }

    list.sort((a, b) {
      if (a.isSelf != b.isSelf) return a.isSelf ? -1 : 1;
      if (a.online != b.online) return a.online ? -1 : 1;
      if (a.blocked != b.blocked) return a.blocked ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  Future<void> saveDeviceDetails(String mac, {String? customName, required DeviceType type}) async {
    await ref.read(deviceRepoProvider).saveDetails(mac, customName: customName, type: type, known: true);
    await _reloadLocalOnly();
  }

  Future<void> setBlocked(String mac, {required bool block}) async {
    final m = normalizeMac(mac);
    if (m == state.selfMac) throw StateError('Cannot block protected phone');
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');

    state = state.copyWith(busyMacs: {...state.busyMacs, m});
    try {
      if (block) {
        await adapter.blockMac(m);
        await ref.read(eventRepoProvider).add(EventType.block, 'Blocked device $m', mac: m);
      } else {
        await adapter.unblockMac(m);
        await ref.read(deviceRepoProvider).clearTimedBlock(m);
        await ref.read(eventRepoProvider).add(EventType.unblock, 'Unblocked device $m', mac: m);
      }
      await refresh();
    } finally {
      final next = {...state.busyMacs}..remove(m);
      state = state.copyWith(busyMacs: next);
    }
  }

  Future<void> startTimedBlock(String mac, Duration duration) async {
    final m = normalizeMac(mac);
    if (m == state.selfMac) throw StateError('Cannot block protected phone');
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');

    final until = DateTime.now().add(duration);
    state = state.copyWith(busyMacs: {...state.busyMacs, m});
    try {
      await adapter.blockMac(m);
      await ref.read(deviceRepoProvider).setTimedBlock(m, until);
      await ref.read(timedUnblockSchedulerProvider)(m, until);
      await ref.read(eventRepoProvider).add(
            EventType.timedBlock,
            'Timed pause for $m (${duration.inHours}h ${duration.inMinutes % 60}m)',
            mac: m,
          );
      await refresh();
    } finally {
      final next = {...state.busyMacs}..remove(m);
      state = state.copyWith(busyMacs: next);
    }
  }

  Future<void> saveSchedule(BlockSchedule schedule) async {
    if (normalizeMac(schedule.mac) == state.selfMac) throw StateError('Cannot schedule protected phone');
    await ref.read(deviceRepoProvider).saveSchedule(schedule);
    await ref.read(eventRepoProvider).add(EventType.schedule, 'Saved schedule for ${schedule.mac}', mac: schedule.mac);
    await _reloadLocalOnly();
  }

  Future<void> deleteSchedule(int id, String mac) async {
    await ref.read(deviceRepoProvider).deleteSchedule(id);
    await ref.read(eventRepoProvider).add(EventType.schedule, 'Deleted schedule #$id for $mac', mac: mac);
    await _reloadLocalOnly();
  }

  Future<void> _reloadLocalOnly() async {
    final live = [
      for (final d in state.devices)
        ConnectedDevice(
          mac: d.mac,
          ip: d.ip,
          hostName: d.hostName,
          online: d.online,
          kind: d.kind,
          rssi: d.rssi,
          linkRateMbps: d.linkRateMbps,
          port: d.port,
        ),
    ];
    final blocked = {for (final d in state.devices) if (d.blocked) d.mac};
    final merged = await _merge(live: live, blockedMacs: blocked, selfMac: state.selfMac);
    state = state.copyWith(devices: merged);
  }

  Future<void> _checkExpiredTimedBlocks() async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) return;
    final now = DateTime.now();
    final timed = await ref.read(deviceRepoProvider).allTimedBlocks();
    var changed = false;
    for (final tb in timed.values) {
      if (!tb.isExpiredAt(now)) continue;
      try {
        await adapter.unblockMac(tb.mac);
        await ref.read(deviceRepoProvider).clearTimedBlock(tb.mac);
        await ref.read(eventRepoProvider).add(EventType.unblock, 'Timed pause finished for ${tb.mac}', mac: tb.mac);
        changed = true;
      } catch (_) {}
    }
    if (changed) await refresh();
  }
}
