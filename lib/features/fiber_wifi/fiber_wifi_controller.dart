import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/storage/repositories.dart';

class FiberWifiState {
  const FiberWifiState({
    this.loading = false,
    this.saving = false,
    this.optical,
    this.deviceInfo,
    this.wlans = const [],
    this.lastSync,
    this.error,
  });

  final bool loading;
  final bool saving;
  final OpticalInfo? optical;
  final DeviceInfo? deviceInfo;
  final List<WlanConfig> wlans;
  final DateTime? lastSync;
  final Object? error;

  FiberWifiState copyWith({
    bool? loading,
    bool? saving,
    OpticalInfo? optical,
    DeviceInfo? deviceInfo,
    List<WlanConfig>? wlans,
    DateTime? lastSync,
    Object? error,
    bool clearError = false,
  }) =>
      FiberWifiState(
        loading: loading ?? this.loading,
        saving: saving ?? this.saving,
        optical: optical ?? this.optical,
        deviceInfo: deviceInfo ?? this.deviceInfo,
        wlans: wlans ?? this.wlans,
        lastSync: lastSync ?? this.lastSync,
        error: clearError ? null : (error ?? this.error),
      );
}

final fiberWifiProvider = NotifierProvider<FiberWifiController, FiberWifiState>(FiberWifiController.new);

class FiberWifiController extends Notifier<FiberWifiState> {
  @override
  FiberWifiState build() {
    ref.listen(connectionProvider, (prev, next) {
      if (next.isOnline) {
        unawaited(refresh());
      } else {
        unawaited(_loadOffline());
      }
    });

    Future.microtask(() async {
      await _loadOffline();
      if (ref.read(connectionProvider).isOnline) await refresh();
    });
    return const FiberWifiState(loading: true);
  }

  Future<void> refresh() async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) {
      await _loadOffline();
      return;
    }
    state = state.copyWith(loading: true, clearError: true);
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DeviceInfo? info = state.deviceInfo;
    List<WlanConfig> wlans = state.wlans;

    try {
      optical = await adapter.getOpticalInfo();
      await snaps.save('optical', optical.toJson());
    } catch (_) {}

    try {
      info = await adapter.getDeviceInfo();
      await snaps.save('device_info', info.toJson());
    } catch (_) {}

    try {
      wlans = await adapter.getWlanConfigs();
      // Passwords are never written to snapshots (WlanConfig.toJson omits password).
      await snaps.save('wlans', [for (final w in wlans) w.toJson()]);
    } catch (_) {}

    state = state.copyWith(
      loading: false,
      optical: optical,
      deviceInfo: info,
      wlans: wlans,
      lastSync: DateTime.now(),
    );
  }

  Future<void> _loadOffline() async {
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DeviceInfo? info = state.deviceInfo;
    List<WlanConfig> wlans = state.wlans;
    DateTime? latest = state.lastSync;

    final optSnap = await snaps.load('optical');
    if (optSnap != null && optSnap.data is Map) {
      optical = OpticalInfo.fromJson(Map<String, Object?>.from(optSnap.data as Map));
      latest = optSnap.at;
    }
    final devSnap = await snaps.load('device_info');
    if (devSnap != null && devSnap.data is Map) {
      info = DeviceInfo.fromJson(Map<String, Object?>.from(devSnap.data as Map));
    }
    final wlanSnap = await snaps.load('wlans');
    if (wlanSnap != null && wlanSnap.data is List) {
      wlans = (wlanSnap.data as List)
          .whereType<Map>()
          .map((m) => WlanConfig.fromJson(Map<String, Object?>.from(m)))
          .toList();
    }

    state = state.copyWith(loading: false, optical: optical, deviceInfo: info, wlans: wlans, lastSync: latest);
  }

  Future<void> updateWlan(WlanUpdate update) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.updateWlan(update);
      await ref.read(eventRepoProvider).add(
            EventType.wlanChange,
            'Updated Wi-Fi ${update.target.is5g ? "5GHz" : "2.4GHz"} (${update.ssid ?? update.target.ssid})',
          );
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }
}

/// Builds a standard Wi-Fi QR payload (`WIFI:T:WPA;S:...;P:...;H:...;;`) with
/// proper escaping of `\`, `;`, `,`, and `:` characters.
String buildWifiQrPayload({required String ssid, required String password, bool hidden = false}) {
  String esc(String s) => s.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll(':', r'\:');
  final enc = password.isEmpty ? 'nopass' : 'WPA';
  return 'WIFI:T:$enc;S:${esc(ssid)};P:${esc(password)};H:${hidden ? 'true' : 'false'};;';
}
