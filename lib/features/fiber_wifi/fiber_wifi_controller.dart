import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/router/router_adapter.dart';
import '../../core/storage/repositories.dart';

class FiberWifiState {
  const FiberWifiState({
    this.loading = false,
    this.saving = false,
    this.optical,
    this.dsl,
    this.deviceInfo,
    this.wlans = const [],
    this.wlanAdvanced,
    this.advancedNetwork,
    this.capabilities = const RouterCapabilities(supportsOptical: true),
    this.lastSync,
    this.error,
  });

  final bool loading;
  final bool saving;
  final OpticalInfo? optical;
  final DslInfo? dsl;
  final DeviceInfo? deviceInfo;
  final List<WlanConfig> wlans;
  final WlanAdvancedInfo? wlanAdvanced;
  final AdvancedNetworkInfo? advancedNetwork;
  final RouterCapabilities capabilities;
  final DateTime? lastSync;
  final Object? error;

  FiberWifiState copyWith({
    bool? loading,
    bool? saving,
    OpticalInfo? optical,
    DslInfo? dsl,
    DeviceInfo? deviceInfo,
    List<WlanConfig>? wlans,
    WlanAdvancedInfo? wlanAdvanced,
    AdvancedNetworkInfo? advancedNetwork,
    RouterCapabilities? capabilities,
    DateTime? lastSync,
    Object? error,
    bool clearError = false,
  }) =>
      FiberWifiState(
        loading: loading ?? this.loading,
        saving: saving ?? this.saving,
        optical: optical ?? this.optical,
        dsl: dsl ?? this.dsl,
        deviceInfo: deviceInfo ?? this.deviceInfo,
        wlans: wlans ?? this.wlans,
        wlanAdvanced: wlanAdvanced ?? this.wlanAdvanced,
        advancedNetwork: advancedNetwork ?? this.advancedNetwork,
        capabilities: capabilities ?? this.capabilities,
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
    state = state.copyWith(loading: true, capabilities: adapter.routerCapabilities, clearError: true);
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DslInfo? dsl = state.dsl;
    DeviceInfo? info = state.deviceInfo;
    List<WlanConfig> wlans = state.wlans;
    WlanAdvancedInfo? wlanAdv = state.wlanAdvanced;
    AdvancedNetworkInfo? advNet = state.advancedNetwork;

    if (adapter.routerCapabilities.supportsOptical) {
      try {
        optical = await adapter.getOpticalInfo();
        await snaps.save('optical', optical.toJson());
      } catch (_) {}
    }

    if (adapter.routerCapabilities.supportsDsl) {
      try {
        dsl = await adapter.getDslInfo();
        if (dsl != null) await snaps.save('dsl', dsl.toJson());
      } catch (_) {}
    }

    try {
      info = await adapter.getDeviceInfo();
      await snaps.save('device_info', info.toJson());
    } catch (_) {}

    try {
      wlans = await adapter.getWlanConfigs();
      // Passwords are never written to snapshots (WlanConfig.toJson omits password).
      await snaps.save('wlans', [for (final w in wlans) w.toJson()]);
    } catch (_) {}

    final caps = adapter.routerCapabilities;
    if (caps.supportsWps || caps.supportsGuestWifi || caps.supportsChannelEdit || caps.supportsBandwidth) {
      try {
        wlanAdv = await adapter.getWlanAdvanced();
        if (wlanAdv != null) await snaps.save('wlan_adv', wlanAdv.toJson());
      } catch (_) {}
    }

    if (caps.supportsUpnp || caps.supportsDnsConfig || caps.supportsStaticDhcp || caps.supportsPortForwarding) {
      try {
        advNet = await adapter.getAdvancedNetwork();
      } catch (_) {}
    }

    state = state.copyWith(
      loading: false,
      optical: optical,
      dsl: dsl,
      deviceInfo: info,
      wlans: wlans,
      wlanAdvanced: wlanAdv,
      advancedNetwork: advNet,
      capabilities: adapter.routerCapabilities,
      lastSync: DateTime.now(),
    );
  }

  Future<void> _loadOffline() async {
    final snaps = ref.read(snapshotRepoProvider);
    OpticalInfo? optical = state.optical;
    DslInfo? dsl = state.dsl;
    DeviceInfo? info = state.deviceInfo;
    List<WlanConfig> wlans = state.wlans;
    WlanAdvancedInfo? wlanAdv = state.wlanAdvanced;
    DateTime? latest = state.lastSync;

    final optSnap = await snaps.load('optical');
    if (optSnap != null && optSnap.data is Map) {
      optical = OpticalInfo.fromJson(Map<String, Object?>.from(optSnap.data as Map));
      latest = optSnap.at;
    }
    final dslSnap = await snaps.load('dsl');
    if (dslSnap != null && dslSnap.data is Map) {
      dsl = DslInfo.fromJson(Map<String, Object?>.from(dslSnap.data as Map));
      latest ??= dslSnap.at;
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
    final advSnap = await snaps.load('wlan_adv');
    if (advSnap != null && advSnap.data is Map) {
      wlanAdv = WlanAdvancedInfo.fromJson(Map<String, Object?>.from(advSnap.data as Map));
    }

    state = state.copyWith(
      loading: false,
      optical: optical,
      dsl: dsl,
      deviceInfo: info,
      wlans: wlans,
      wlanAdvanced: wlanAdv,
      lastSync: latest,
    );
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

  Future<void> setWpsEnabled(bool enabled) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.setWpsEnabled(enabled);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'WPS ${enabled ? "enabled" : "disabled"}');
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }

  Future<void> setGuestWifi({required bool enabled, String? ssid, String? password}) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.setGuestWifi(enabled: enabled, ssid: ssid, password: password);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'Guest Wi-Fi ${enabled ? "enabled" : "disabled"}');
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }

  Future<void> setUpnpEnabled(bool enabled) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.setUpnpEnabled(enabled);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'UPnP ${enabled ? "enabled" : "disabled"}');
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }

  Future<void> setDnsServers(String primary, {String? secondary}) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.setDnsServers(primary, secondary: secondary);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'DNS updated to $primary');
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }

  Future<void> addStaticDhcp({required String mac, required String ip, String? hostName}) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.addStaticDhcp(mac: mac, ip: ip, hostName: hostName);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'Added static DHCP $mac -> $ip');
      await refresh();
    } finally {
      state = state.copyWith(saving: false);
    }
  }

  Future<void> addPortForward(PortForwardRule rule) async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) throw StateError('Offline');
    state = state.copyWith(saving: true);
    try {
      await adapter.addPortForward(rule);
      await ref.read(eventRepoProvider).add(EventType.wlanChange, 'Added port forward ${rule.name} (${rule.externalPort})');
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
