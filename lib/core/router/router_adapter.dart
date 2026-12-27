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

/// Contract every router model implements. One instance = one authenticated
/// session against one connection profile.
abstract class RouterAdapter {
  RouterProfile get profile;
  Set<RouterCapability> get capabilities;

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
