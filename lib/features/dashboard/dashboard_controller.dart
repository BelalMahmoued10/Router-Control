import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/router/router_adapter.dart';
import '../../core/services/widget_service.dart';
import '../../core/storage/device_repository.dart';
import '../../core/storage/repositories.dart';

class SpeedSample {
  const SpeedSample({required this.rxMbps, required this.txMbps, required this.at});
  final double rxMbps;
  final double txMbps;
  final DateTime at;
}

class DashboardState {
  const DashboardState({
    this.loading = false,
    this.speedHistory = const [],
    this.todayBytes = 0,
    this.cycleBytes = 0,
    this.dailyUsage = const [],
    this.optical,
    this.dsl,
    this.onlineDevices,
    this.blockedDevices,
    this.lastSync,
    this.error,
  });

  final bool loading;
  final List<SpeedSample> speedHistory;
  final int todayBytes;
  final int cycleBytes;
  final List<DailyUsage> dailyUsage;
  final OpticalInfo? optical;
  final DslInfo? dsl;
  final int? onlineDevices;
  final int? blockedDevices;
  final DateTime? lastSync;
  final Object? error;

  SpeedSample? get latestSpeed => speedHistory.isEmpty ? null : speedHistory.last;

  DashboardState copyWith({
    bool? loading,
    List<SpeedSample>? speedHistory,
    int? todayBytes,
    int? cycleBytes,
    List<DailyUsage>? dailyUsage,
    OpticalInfo? optical,
    DslInfo? dsl,
    int? onlineDevices,
    int? blockedDevices,
    DateTime? lastSync,
    Object? error,
    bool clearError = false,
  }) =>
      DashboardState(
        loading: loading ?? this.loading,
        speedHistory: speedHistory ?? this.speedHistory,
        todayBytes: todayBytes ?? this.todayBytes,
        cycleBytes: cycleBytes ?? this.cycleBytes,
        dailyUsage: dailyUsage ?? this.dailyUsage,
        optical: optical ?? this.optical,
        dsl: dsl ?? this.dsl,
        onlineDevices: onlineDevices ?? this.onlineDevices,
        blockedDevices: blockedDevices ?? this.blockedDevices,
        lastSync: lastSync ?? this.lastSync,
        error: clearError ? null : (error ?? this.error),
      );
}

final dashboardProvider = NotifierProvider<DashboardController, DashboardState>(DashboardController.new);

class DashboardController extends Notifier<DashboardState> {
  Timer? _speedTimer;
  TrafficCounters? _prevCounters;
  bool _sampling = false;

  @override
  DashboardState build() {
    ref.onDispose(() {
      _speedTimer?.cancel();
      _speedTimer = null;
    });

    // React whenever the active router session comes online or goes offline.
    ref.listen(connectionProvider, (prev, next) {
      _prevCounters = null;
      if (next.isOnline) {
        _startSpeedPolling();
        unawaited(refresh());
      } else {
        _speedTimer?.cancel();
        _speedTimer = null;
        unawaited(_loadOffline());
      }
    });

    // Recompute cycle totals when quota config changes.
    ref.listen(quotaConfigProvider, (_, __) => unawaited(_loadUsageFromDb()));

    Future.microtask(() async {
      await _loadOffline();
      if (ref.read(connectionProvider).isOnline) {
        _startSpeedPolling();
        await refresh();
      }
    });
    return const DashboardState(loading: true);
  }

  void _startSpeedPolling() {
    _speedTimer?.cancel();
    _speedTimer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(_sampleSpeed()));
    unawaited(_sampleSpeed());
  }

  Future<void> _sampleSpeed() async {
    if (_sampling) return;
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) return;
    _sampling = true;
    try {
      final cur = await adapter.getTrafficCounters();
      final added = await ref.read(usageRepoProvider).record(cur);
      final prev = _prevCounters;
      _prevCounters = cur;

      var history = state.speedHistory;
      if (prev != null) {
        final sec = cur.at.difference(prev.at).inMilliseconds / 1000.0;
        if (sec > 0.2) {
          final rxBytes = UsageRepository.counterDelta(prev.rxBytes, cur.rxBytes, cur.at.difference(prev.at));
          final txBytes = UsageRepository.counterDelta(prev.txBytes, cur.txBytes, cur.at.difference(prev.at));
          final sample = SpeedSample(
            rxMbps: (rxBytes * 8) / (sec * 1e6),
            txMbps: (txBytes * 8) / (sec * 1e6),
            at: cur.at,
          );
          history = [...history, sample];
          if (history.length > 20) history = history.sublist(history.length - 20);
        }
      }

      if (added.rx > 0 || added.tx > 0) {
        await _loadUsageFromDb();
        await _checkQuotaAlerts();
      }
      state = state.copyWith(speedHistory: history, lastSync: cur.at, clearError: true);
    } on RouterUnreachableException {
      // Let connection status handle full reconnects; keep last known state.
    } catch (_) {
      // Ignore transient counter parse misses during polling.
    } finally {
      _sampling = false;
    }
  }

  Future<void> refresh() async {
    await _loadUsageFromDb();
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) {
      await _loadOffline();
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DslInfo? dsl = state.dsl;
    int? online = state.onlineDevices;
    int? blocked = state.blockedDevices;

    if (adapter.routerCapabilities.supportsOptical) {
      try {
        optical = await adapter.getOpticalInfo();
        await snaps.save('optical', optical.toJson());
      } catch (_) {}
    } else if (adapter.routerCapabilities.supportsDsl) {
      try {
        dsl = await adapter.getDslInfo();
        if (dsl != null) await snaps.save('dsl', dsl.toJson());
      } catch (_) {}
    }

    try {
      final devices = await adapter.getDevices();
      online = devices.where((d) => d.online).length;
      await snaps.save('devices', [for (final d in devices) d.toJson()]);
    } catch (_) {}

    try {
      final macs = await adapter.getMacFilter();
      blocked = macs.entries.length;
      await snaps.save('mac_filter_count', {'count': blocked});
    } catch (_) {}

    await _sampleSpeed();
    await _loadUsageFromDb();
    final syncedAt = DateTime.now();
    state = state.copyWith(
      loading: false,
      optical: optical,
      dsl: dsl,
      onlineDevices: online,
      blockedDevices: blocked,
      lastSync: syncedAt,
    );
    unawaited(WidgetService.update(
      todayBytes: state.todayBytes,
      onlineDevices: online,
      downMbps: state.latestSpeed?.rxMbps,
      at: syncedAt,
    ));
  }

  Future<void> _loadOffline() async {
    await _loadUsageFromDb();
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DslInfo? dsl = state.dsl;
    int? online = state.onlineDevices;
    int? blocked = state.blockedDevices;
    DateTime? latest = state.lastSync;

    final optSnap = await snaps.load('optical');
    if (optSnap != null && optSnap.data is Map) {
      optical = OpticalInfo.fromJson(Map<String, Object?>.from(optSnap.data as Map));
      latest = optSnap.at;
    }
    final dslSnap = await snaps.load('dsl');
    if (dslSnap != null && dslSnap.data is Map) {
      dsl = DslInfo.fromJson(Map<String, Object?>.from(dslSnap.data as Map));
      if (latest == null || dslSnap.at.isAfter(latest)) latest = dslSnap.at;
    }
    final devSnap = await snaps.load('devices');
    if (devSnap != null && devSnap.data is List) {
      final list = (devSnap.data as List)
          .whereType<Map>()
          .map((m) => ConnectedDevice.fromJson(Map<String, Object?>.from(m)))
          .toList();
      online = list.where((d) => d.online).length;
      if (latest == null || devSnap.at.isAfter(latest)) latest = devSnap.at;
    }
    final macSnap = await snaps.load('mac_filter_count');
    if (macSnap != null && macSnap.data is Map) {
      blocked = (macSnap.data as Map)['count'] as int?;
    }

    state = state.copyWith(
      loading: false,
      optical: optical,
      dsl: dsl,
      onlineDevices: online,
      blockedDevices: blocked,
      lastSync: latest,
    );
  }

  Future<void> _loadUsageFromDb() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final usageRepo = ref.read(usageRepoProvider);
    final quota = await QuotaConfig.load(ref.read(kvProvider));

    final daily = await usageRepo.since(today.subtract(const Duration(days: 59)));
    final todayTotal = daily
        .where((d) => d.day.year == today.year && d.day.month == today.month && d.day.day == today.day)
        .fold<int>(0, (s, d) => s + d.total);
    final cycleTotal = await usageRepo.totalSince(quota.cycleStart(now));

    state = state.copyWith(todayBytes: todayTotal, cycleBytes: cycleTotal, dailyUsage: daily);
  }

  Future<void> _checkQuotaAlerts() async {
    final kv = ref.read(kvProvider);
    final quota = await QuotaConfig.load(kv);
    if (quota.limitBytes <= 0) return;
    final pct = (state.cycleBytes * 100) ~/ quota.limitBytes;
    final cycleKey = DateFormat('yyyy-MM-dd').format(quota.cycleStart(DateTime.now()));
    final events = ref.read(eventRepoProvider);

    for (final threshold in [quota.warnPercent, quota.critPercent]) {
      if (pct < threshold) continue;
      final kvKey = 'quota.alert.$cycleKey.$threshold';
      if (await kv.get(kvKey) != null) continue;
      await kv.set(kvKey, '1');
      await events.add(EventType.quotaAlert, 'Monthly quota reached $pct% (threshold $threshold%)');
    }
  }

  Future<void> rebootRouter() async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) return;
    await adapter.reboot();
    await ref.read(eventRepoProvider).add(EventType.reboot, 'Router rebooted by user');
    await ref.read(connectionProvider.notifier).release();
  }
}
