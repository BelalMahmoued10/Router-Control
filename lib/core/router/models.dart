/// Router-agnostic data models. Every value here comes from a live router
/// response (or a cached copy of one); nothing is ever synthesised.
library;

enum ConnectionKind { wifi24, wifi5, lan, unknown }

enum SignalGrade { excellent, acceptable, weak, unknown }

class RouterProfile {
  const RouterProfile({
    this.id,
    required this.name,
    required this.baseUrl,
    required this.username,
    this.model = 'huawei_hg8145v5',
    this.priority = 0,
    this.isVpn = false,
  });

  final int? id;
  final String name;

  /// Scheme + host (+ optional port), no trailing slash. e.g. https://192.168.100.1
  final String baseUrl;
  final String username;
  final String model;

  /// Lower = tried first during automatic failover.
  final int priority;
  final bool isVpn;

  Uri get uri => Uri.parse(baseUrl);
  String get host => uri.host;
  int get port => uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);

  /// Normalises user input into `scheme://host[:port]`. Returns null when invalid.
  static String? normalizeBaseUrl(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty || (u.scheme != 'http' && u.scheme != 'https')) return null;
    return u.hasPort ? '${u.scheme}://${u.host}:${u.port}' : '${u.scheme}://${u.host}';
  }

  RouterProfile copyWith({
    int? id,
    String? name,
    String? baseUrl,
    String? username,
    String? model,
    int? priority,
    bool? isVpn,
  }) =>
      RouterProfile(
        id: id ?? this.id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        username: username ?? this.username,
        model: model ?? this.model,
        priority: priority ?? this.priority,
        isVpn: isVpn ?? this.isVpn,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'base_url': baseUrl,
        'username': username,
        'model': model,
        'priority': priority,
        'is_vpn': isVpn ? 1 : 0,
      };

  factory RouterProfile.fromMap(Map<String, Object?> m) => RouterProfile(
        id: m['id'] as int?,
        name: m['name'] as String,
        baseUrl: m['base_url'] as String,
        username: m['username'] as String,
        model: m['model'] as String,
        priority: (m['priority'] as int?) ?? 0,
        isVpn: (m['is_vpn'] as int?) == 1,
      );
}

class DeviceInfo {
  const DeviceInfo({
    this.model,
    this.serial,
    this.softwareVersion,
    this.hardwareVersion,
    this.uptime,
    this.cpuPercent,
    this.memPercent,
  });

  final String? model;
  final String? serial;
  final String? softwareVersion;
  final String? hardwareVersion;
  final Duration? uptime;
  final double? cpuPercent;
  final double? memPercent;

  Map<String, Object?> toJson() => {
        'model': model,
        'serial': serial,
        'sw': softwareVersion,
        'hw': hardwareVersion,
        'uptime': uptime?.inSeconds,
        'cpu': cpuPercent,
        'mem': memPercent,
      };

  factory DeviceInfo.fromJson(Map<String, Object?> j) => DeviceInfo(
        model: j['model'] as String?,
        serial: j['serial'] as String?,
        softwareVersion: j['sw'] as String?,
        hardwareVersion: j['hw'] as String?,
        uptime: j['uptime'] == null ? null : Duration(seconds: (j['uptime'] as num).toInt()),
        cpuPercent: (j['cpu'] as num?)?.toDouble(),
        memPercent: (j['mem'] as num?)?.toDouble(),
      );
}

class OpticalInfo {
  const OpticalInfo({this.rxDbm, this.txDbm, this.temperatureC, this.voltageV, this.biasMa});

  final double? rxDbm;
  final double? txDbm;
  final double? temperatureC;
  final double? voltageV;
  final double? biasMa;

  /// GPON class B+ window: sensitivity -27 dBm, overload -8 dBm.
  SignalGrade get rxGrade => gradeRx(rxDbm);

  static SignalGrade gradeRx(double? rx) {
    if (rx == null) return SignalGrade.unknown;
    if (rx > -8 || rx < -27) return SignalGrade.weak;
    if (rx >= -24) return SignalGrade.excellent;
    return SignalGrade.acceptable;
  }

  Map<String, Object?> toJson() =>
      {'rx': rxDbm, 'tx': txDbm, 'temp': temperatureC, 'volt': voltageV, 'bias': biasMa};

  factory OpticalInfo.fromJson(Map<String, Object?> j) => OpticalInfo(
        rxDbm: (j['rx'] as num?)?.toDouble(),
        txDbm: (j['tx'] as num?)?.toDouble(),
        temperatureC: (j['temp'] as num?)?.toDouble(),
        voltageV: (j['volt'] as num?)?.toDouble(),
        biasMa: (j['bias'] as num?)?.toDouble(),
      );
}

class DslInfo {
  const DslInfo({
    this.connected = false,
    this.status,
    this.modulation,
    this.snrDownDb,
    this.snrUpDb,
    this.attenuationDownDb,
    this.attenuationUpDb,
    this.currentDownKbps,
    this.currentUpKbps,
    this.maxDownKbps,
    this.maxUpKbps,
    this.crcErrors,
    this.fecErrors,
  });

  final bool connected;
  final String? status;
  final String? modulation;
  final double? snrDownDb;
  final double? snrUpDb;
  final double? attenuationDownDb;
  final double? attenuationUpDb;
  final int? currentDownKbps;
  final int? currentUpKbps;
  final int? maxDownKbps;
  final int? maxUpKbps;
  final int? crcErrors;
  final int? fecErrors;

  SignalGrade get lineGrade {
    if (!connected || snrDownDb == null) return SignalGrade.unknown;
    final crc = crcErrors ?? 0;
    if (snrDownDb! >= 12 && crc < 50) return SignalGrade.excellent;
    if (snrDownDb! >= 7 && crc < 500) return SignalGrade.acceptable;
    return SignalGrade.weak;
  }

  Map<String, Object?> toJson() => {
        'connected': connected,
        'status': status,
        'mod': modulation,
        'snr_d': snrDownDb,
        'snr_u': snrUpDb,
        'att_d': attenuationDownDb,
        'att_u': attenuationUpDb,
        'cur_d': currentDownKbps,
        'cur_u': currentUpKbps,
        'max_d': maxDownKbps,
        'max_u': maxUpKbps,
        'crc': crcErrors,
        'fec': fecErrors,
      };

  factory DslInfo.fromJson(Map<String, Object?> j) => DslInfo(
        connected: j['connected'] as bool? ?? false,
        status: j['status'] as String?,
        modulation: j['mod'] as String?,
        snrDownDb: (j['snr_d'] as num?)?.toDouble(),
        snrUpDb: (j['snr_u'] as num?)?.toDouble(),
        attenuationDownDb: (j['att_d'] as num?)?.toDouble(),
        attenuationUpDb: (j['att_u'] as num?)?.toDouble(),
        currentDownKbps: (j['cur_d'] as num?)?.toInt(),
        currentUpKbps: (j['cur_u'] as num?)?.toInt(),
        maxDownKbps: (j['max_d'] as num?)?.toInt(),
        maxUpKbps: (j['max_u'] as num?)?.toInt(),
        crcErrors: (j['crc'] as num?)?.toInt(),
        fecErrors: (j['fec'] as num?)?.toInt(),
      );
}

class WlanAdvancedInfo {
  const WlanAdvancedInfo({
    this.wpsEnabled,
    this.guestWifiEnabled,
    this.guestSsid,
    this.channel2g,
    this.bandwidth2g,
    this.channel5g,
    this.bandwidth5g,
  });

  final bool? wpsEnabled;
  final bool? guestWifiEnabled;
  final String? guestSsid;
  final String? channel2g;
  final String? bandwidth2g;
  final String? channel5g;
  final String? bandwidth5g;

  Map<String, Object?> toJson() => {
        'wps': wpsEnabled,
        'guest_en': guestWifiEnabled,
        'guest_ssid': guestSsid,
        'ch2g': channel2g,
        'bw2g': bandwidth2g,
        'ch5g': channel5g,
        'bw5g': bandwidth5g,
      };

  factory WlanAdvancedInfo.fromJson(Map<String, Object?> j) => WlanAdvancedInfo(
        wpsEnabled: j['wps'] as bool?,
        guestWifiEnabled: j['guest_en'] as bool?,
        guestSsid: j['guest_ssid'] as String?,
        channel2g: j['ch2g'] as String?,
        bandwidth2g: j['bw2g'] as String?,
        channel5g: j['ch5g'] as String?,
        bandwidth5g: j['bw5g'] as String?,
      );
}

class DhcpReservation {
  const DhcpReservation({required this.mac, required this.ip, this.hostName});

  final String mac;
  final String ip;
  final String? hostName;

  Map<String, Object?> toJson() => {'mac': mac, 'ip': ip, 'host': hostName};

  factory DhcpReservation.fromJson(Map<String, Object?> j) => DhcpReservation(
        mac: j['mac'] as String,
        ip: j['ip'] as String,
        hostName: j['host'] as String?,
      );
}

class PortForwardRule {
  const PortForwardRule({
    required this.name,
    required this.protocol,
    required this.externalPort,
    required this.internalPort,
    required this.internalIp,
    this.enabled = true,
  });

  final String name;
  final String protocol;
  final String externalPort;
  final String internalPort;
  final String internalIp;
  final bool enabled;

  Map<String, Object?> toJson() => {
        'name': name,
        'proto': protocol,
        'ext': externalPort,
        'int': internalPort,
        'ip': internalIp,
        'en': enabled,
      };

  factory PortForwardRule.fromJson(Map<String, Object?> j) => PortForwardRule(
        name: j['name'] as String,
        protocol: j['proto'] as String,
        externalPort: j['ext'] as String,
        internalPort: j['int'] as String,
        internalIp: j['ip'] as String,
        enabled: j['en'] as bool? ?? true,
      );
}

class AdvancedNetworkInfo {
  const AdvancedNetworkInfo({
    this.upnpEnabled,
    this.primaryDns,
    this.secondaryDns,
    this.firewallLevel,
    this.staticDhcp = const [],
    this.portForwards = const [],
  });

  final bool? upnpEnabled;
  final String? primaryDns;
  final String? secondaryDns;
  final String? firewallLevel;
  final List<DhcpReservation> staticDhcp;
  final List<PortForwardRule> portForwards;

  bool get hasAny =>
      upnpEnabled != null ||
      (primaryDns != null && primaryDns!.isNotEmpty) ||
      (firewallLevel != null && firewallLevel!.isNotEmpty) ||
      staticDhcp.isNotEmpty ||
      portForwards.isNotEmpty;
}

class ConnectedDevice {
  const ConnectedDevice({
    required this.mac,
    this.ip,
    this.hostName,
    this.online = true,
    this.kind = ConnectionKind.unknown,
    this.rssi,
    this.linkRateMbps,
    this.port,
    this.wifiMode,
  });

  /// Upper-case, colon separated.
  final String mac;
  final String? ip;
  final String? hostName;
  final bool online;
  final ConnectionKind kind;
  final int? rssi;
  final int? linkRateMbps;
  final String? port;

  /// Router-reported Wi-Fi mode (WifiWorkingModes), e.g. "11ax".
  final String? wifiMode;

  ConnectedDevice copyWith({ConnectionKind? kind, int? rssi, int? linkRateMbps}) => ConnectedDevice(
        mac: mac,
        ip: ip,
        hostName: hostName,
        online: online,
        kind: kind ?? this.kind,
        rssi: rssi ?? this.rssi,
        linkRateMbps: linkRateMbps ?? this.linkRateMbps,
        port: port,
        wifiMode: wifiMode,
      );

  Map<String, Object?> toJson() => {
        'mac': mac,
        'ip': ip,
        'host': hostName,
        'online': online,
        'kind': kind.name,
        'rssi': rssi,
        'rate': linkRateMbps,
        'port': port,
        'mode': wifiMode,
      };

  factory ConnectedDevice.fromJson(Map<String, Object?> j) => ConnectedDevice(
        mac: j['mac'] as String,
        ip: j['ip'] as String?,
        hostName: j['host'] as String?,
        online: j['online'] as bool? ?? false,
        kind: ConnectionKind.values.asNameMap()[j['kind']] ?? ConnectionKind.unknown,
        rssi: j['rssi'] as int?,
        linkRateMbps: j['rate'] as int?,
        port: j['port'] as String?,
        wifiMode: j['mode'] as String?,
      );
}

class TrafficCounters {
  const TrafficCounters({required this.rxBytes, required this.txBytes, required this.at});

  /// Download (bytes received from the internet).
  final int rxBytes;

  /// Upload.
  final int txBytes;
  final DateTime at;
}

class WlanConfig {
  const WlanConfig({
    required this.domain,
    required this.index,
    required this.ssid,
    this.enabled = true,
    this.hidden = false,
    this.password,
    this.channel,
    this.bandwidth,
    this.isGuest = false,
  });

  /// TR-069 path or API ID, e.g. InternetGatewayDevice.LANDevice.1.WLANConfiguration.1
  final String domain;
  final int index;
  final String ssid;
  final bool enabled;
  final bool hidden;

  /// Null when the firmware does not expose it.
  final String? password;
  final String? channel;
  final String? bandwidth;
  final bool isGuest;

  /// HG8145V5: WLANConfiguration 1-4 are 2.4 GHz, 5-8 are 5 GHz.
  bool get is5g => index >= 5;

  /// Snapshot form for offline cache; the Wi-Fi password is never written to SQLite.
  Map<String, Object?> toJson() => {
        'domain': domain,
        'index': index,
        'ssid': ssid,
        'enabled': enabled,
        'hidden': hidden,
        if (channel != null) 'channel': channel,
        if (bandwidth != null) 'bandwidth': bandwidth,
        if (isGuest) 'guest': true,
      };

  factory WlanConfig.fromJson(Map<String, Object?> j) => WlanConfig(
        domain: j['domain'] as String,
        index: j['index'] as int,
        ssid: j['ssid'] as String,
        enabled: j['enabled'] as bool? ?? true,
        hidden: j['hidden'] as bool? ?? false,
        channel: j['channel'] as String?,
        bandwidth: j['bandwidth'] as String?,
        isGuest: j['guest'] as bool? ?? false,
      );
}

class WlanUpdate {
  const WlanUpdate({
    required this.target,
    this.ssid,
    this.password,
    this.hidden,
    this.channel,
    this.bandwidth,
  });

  final WlanConfig target;
  final String? ssid;
  final String? password;
  final bool? hidden;
  final String? channel;
  final String? bandwidth;

  /// Returns an error key (see l10n) or null when valid.
  String? validate() {
    if (ssid != null) {
      final len = ssid!.codeUnits.length;
      if (ssid!.trim().isEmpty || len > 32) return 'err.ssid_length';
    }
    if (password != null && (password!.length < 8 || password!.length > 63)) return 'err.wifi_pwd_length';
    return null;
  }
}

class MacFilterEntry {
  const MacFilterEntry({required this.domain, required this.mac});
  final String domain;
  final String mac;
}

class MacFilterState {
  const MacFilterState({this.enabled, this.isBlacklist, this.entries = const []});

  /// Null when the firmware page did not expose the flag.
  final bool? enabled;
  final bool? isBlacklist;
  final List<MacFilterEntry> entries;

  bool contains(String mac) => entries.any((e) => e.mac == normalizeMac(mac));
}

class RawResponse {
  const RawResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
    required this.elapsed,
  });

  final int statusCode;
  final Map<String, List<String>> headers;
  final String body;
  final Duration elapsed;
}

/// Upper-case, colon-separated MAC.
String normalizeMac(String mac) => mac.trim().toUpperCase().replaceAll('-', ':');
