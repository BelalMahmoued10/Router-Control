import 'models.dart';

/// Features an adapter can provide. The UI hides actions the active adapter lacks.
enum RouterCapability {
  deviceInfo,
  optical,
  devices,
  traffic,
  wlanRead,
  wlanWrite,
  macFilter,
  reboot,
  rawRequest,
}

/// Fine-grained capabilities exposed by each router model so the UI renders
/// only features genuinely supported by the currently connected router.
class RouterCapabilities {
  const RouterCapabilities({
    this.supportsOptical = false,
    this.supportsDsl = false,
    this.supportsGuestWifi = false,
    this.supportsWps = false,
    this.supportsBandwidth = false,
    this.supportsStaticDhcp = false,
    this.supportsUpnp = false,
    this.supportsDnsConfig = false,
    this.supportsChannelEdit = false,
    this.supportsPortForwarding = false,
  });

  final bool supportsOptical;
  final bool supportsDsl;
  final bool supportsGuestWifi;
  final bool supportsWps;
  final bool supportsBandwidth;
  final bool supportsStaticDhcp;
  final bool supportsUpnp;
  final bool supportsDnsConfig;
  final bool supportsChannelEdit;
  final bool supportsPortForwarding;

  RouterCapabilities copyWith({
    bool? supportsOptical,
    bool? supportsDsl,
    bool? supportsGuestWifi,
    bool? supportsWps,
    bool? supportsBandwidth,
    bool? supportsStaticDhcp,
    bool? supportsUpnp,
    bool? supportsDnsConfig,
    bool? supportsChannelEdit,
    bool? supportsPortForwarding,
  }) =>
      RouterCapabilities(
        supportsOptical: supportsOptical ?? this.supportsOptical,
        supportsDsl: supportsDsl ?? this.supportsDsl,
        supportsGuestWifi: supportsGuestWifi ?? this.supportsGuestWifi,
        supportsWps: supportsWps ?? this.supportsWps,
        supportsBandwidth: supportsBandwidth ?? this.supportsBandwidth,
        supportsStaticDhcp: supportsStaticDhcp ?? this.supportsStaticDhcp,
        supportsUpnp: supportsUpnp ?? this.supportsUpnp,
        supportsDnsConfig: supportsDnsConfig ?? this.supportsDnsConfig,
        supportsChannelEdit: supportsChannelEdit ?? this.supportsChannelEdit,
        supportsPortForwarding: supportsPortForwarding ?? this.supportsPortForwarding,
      );
}

/// Contract every router model implements. One instance = one authenticated
/// session against one connection profile.
abstract class RouterAdapter {
  RouterProfile get profile;
  Set<RouterCapability> get capabilities;
  RouterCapabilities get routerCapabilities => const RouterCapabilities();

  /// Authenticates. Throws [RouterAuthException] on bad credentials.
  Future<void> login();

  /// Ends the router session. Huawei ONTs allow a single admin session, so
  /// leaving one open locks the web UI out.
  Future<void> logout();

  Future<DeviceInfo> getDeviceInfo();
  Future<OpticalInfo> getOpticalInfo();
  Future<List<ConnectedDevice>> getDevices();
  Future<TrafficCounters> getTrafficCounters();
  Future<List<WlanConfig>> getWlanConfigs();
  Future<void> updateWlan(WlanUpdate update);
  Future<MacFilterState> getMacFilter();

  /// Ensures MAC filtering is on in blacklist mode. Throws if the router is in
  /// whitelist mode (switching it would cut off every unlisted device).
  Future<void> ensureBlacklistMode();
  Future<void> blockMac(String mac);
  Future<void> unblockMac(String mac);
  Future<void> reboot();

  /// Optional extended features — adapters that do not support them inherit
  /// safe defaults without breaking existing implementations.
  Future<DslInfo?> getDslInfo() async => null;
  Future<WlanAdvancedInfo?> getWlanAdvanced() async => null;
  Future<void> setWpsEnabled(bool enabled) async =>
      throw const RouterUnsupportedException('WPS is not supported on this router');
  Future<void> setGuestWifi({required bool enabled, String? ssid, String? password}) async =>
      throw const RouterUnsupportedException('Guest Wi-Fi is not supported on this router');
  Future<AdvancedNetworkInfo?> getAdvancedNetwork() async => null;
  Future<void> setUpnpEnabled(bool enabled) async =>
      throw const RouterUnsupportedException('UPnP is not supported on this router');
  Future<void> setDnsServers(String primary, {String? secondary}) async =>
      throw const RouterUnsupportedException('DNS configuration is not supported on this router');
  Future<void> addStaticDhcp({required String mac, required String ip, String? hostName}) async =>
      throw const RouterUnsupportedException('Static DHCP is not supported on this router');
  Future<void> addPortForward(PortForwardRule rule) async =>
      throw const RouterUnsupportedException('Port forwarding is not supported on this router');

  /// Debug Inspector: any path on the router, raw body returned untouched.
  Future<RawResponse> rawRequest(String path, {String method = 'GET', Map<String, String>? form});

  void dispose();
}

class RouterException implements Exception {
  const RouterException(this.message);
  final String message;
  @override
  String toString() => message;
}

class RouterAuthException extends RouterException {
  const RouterAuthException(super.message);
}

class RouterUnreachableException extends RouterException {
  const RouterUnreachableException(super.message);
}

class RouterUnsupportedException extends RouterException {
  const RouterUnsupportedException(super.message);
}
