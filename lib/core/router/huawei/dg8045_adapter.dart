import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../net/router_http.dart';
import '../models.dart';
import '../router_adapter.dart';

/// REST/JSON API endpoints on WE-branded Huawei DG8045 (VDSL/ADSL/AP) firmware.
class Dg8045Paths {
  Dg8045Paths._();

  static const index = '/';
  static const loginNonce = '/api/system/user_login_nonce';
  static const loginProof = '/api/system/user_login_proof';
  static const loginLegacy = '/api/system/user_login';
  static const logout = '/api/system/user_logout';
  static const deviceInfo = '/api/system/deviceinfo';
  static const dslInfo = '/api/system/dslinfo';
  static const hostInfo = '/api/system/HostInfo';
  static const macFilter = '/api/ntwk/macfilter';
  static const wlanBasic = '/api/ntwk/wlanbasic';
  static const wlanAdv = '/api/ntwk/wlanadv';
  static const wlanGuest = '/api/ntwk/wlanguest';
  static const wlanWps = '/api/ntwk/wlanwps';
  static const wan = '/api/ntwk/wan';
  static const upnp = '/api/ntwk/upnp';
  static const dns = '/api/ntwk/dns';
  static const dhcpStatic = '/api/ntwk/dhcp_static';
  static const firewall = '/api/ntwk/firewall';
  static const portMapping = '/api/ntwk/portmapping';
  static const reboot = '/api/service/reboot.cgi';
}

/// Pure-Dart SCRAM-SHA256 & legacy SHA-256 helpers for Huawei DG8045 login.
class Dg8045Crypto {
  Dg8045Crypto._();

  static String randomHex(int byteLength) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return bytesToHex(bytes);
  }

  static String bytesToHex(List<int> bytes) {
    final sb = StringBuffer();
    for (final b in bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  static Uint8List hexToBytes(String hex) {
    final clean = hex.trim();
    if (clean.length.isOdd || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(clean)) {
      return Uint8List.fromList(utf8.encode(clean));
    }
    final out = Uint8List(clean.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// PBKDF2-HMAC-SHA256 returning [keyLength] bytes (32 bytes for SHA-256).
  static Uint8List pbkdf2Sha256({
    required String password,
    required List<int> salt,
    required int iterations,
    int keyLength = 32,
  }) {
    final hmac = Hmac(sha256, utf8.encode(password));
    const hashLen = 32;
    final blocks = (keyLength + hashLen - 1) ~/ hashLen;
    final out = BytesBuilder(copy: false);

    for (var block = 1; block <= blocks; block++) {
      final saltBlock = Uint8List(salt.length + 4);
      saltBlock.setRange(0, salt.length, salt);
      saltBlock[salt.length] = (block >> 24) & 0xff;
      saltBlock[salt.length + 1] = (block >> 16) & 0xff;
      saltBlock[salt.length + 2] = (block >> 8) & 0xff;
      saltBlock[salt.length + 3] = block & 0xff;

      var u = Uint8List.fromList(hmac.convert(saltBlock).bytes);
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = Uint8List.fromList(hmac.convert(u).bytes);
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.add(t);
    }
    return Uint8List.fromList(out.toBytes().sublist(0, keyLength));
  }

  /// Computes Huawei DG8045 SCRAM-SHA256 client proof (lowercase hex).
  static String scramClientProof({
    required String password,
    required String saltHex,
    required int iterations,
    required String firstNonce,
    required String serverNonce,
  }) {
    final saltBytes = hexToBytes(saltHex);
    final saltedPassword = pbkdf2Sha256(
      password: password,
      salt: saltBytes,
      iterations: iterations <= 0 ? 1 : iterations,
    );
    final clientKey = Hmac(sha256, saltedPassword).convert(utf8.encode('Client Key')).bytes;
    final storedKey = sha256.convert(clientKey).bytes;
    final authMessage = '$firstNonce,$serverNonce,$serverNonce';
    final clientSig = Hmac(sha256, storedKey).convert(utf8.encode(authMessage)).bytes;
    final proof = Uint8List(clientKey.length);
    for (var i = 0; i < clientKey.length; i++) {
      proof[i] = clientKey[i] ^ clientSig[i];
    }
    return bytesToHex(proof);
  }

  /// Legacy Huawei REST login hash: sha256(username + base64(sha256_hex(password)) + csrfToken).
  static String legacyLoginHash({
    required String username,
    required String password,
    required String csrfParam,
    required String csrfToken,
  }) {
    final pwdShaHex = sha256.convert(utf8.encode(password)).toString();
    final pwdB64 = base64Encode(utf8.encode(pwdShaHex));
    return sha256.convert(utf8.encode('$username$pwdB64$csrfParam$csrfToken')).toString();
  }
}

/// Pure-Dart parsers for Huawei DG8045 REST/JSON responses.
class Dg8045Parser {
  Dg8045Parser._();

  /// Huawei DG8045 wraps JSON responses with `while(1); /*{...}*/` to deter
  /// JSON hijacking. Strips that wrapper safely before decoding.
  static String unwrapJson(String raw) {
    var s = raw.trim();
    if (s.startsWith('\ufeff')) s = s.substring(1).trim();
    if (s.startsWith('while(1);')) {
      s = s.substring('while(1);'.length).trim();
    }
    if (s.startsWith('/*') && s.endsWith('*/')) {
      s = s.substring(2, s.length - 2).trim();
    }
    return s;
  }

  static dynamic decodeJson(String raw) {
    final cleaned = unwrapJson(raw);
    if (cleaned.isEmpty) return null;
    try {
      return jsonDecode(cleaned);
    } catch (_) {
      return null;
    }
  }

  /// Extracts `<meta name="csrf_param" content="...">` and `csrf_token` from HTML.
  static ({String param, String token})? extractHtmlCsrf(String html) {
    final p = RegExp(r'name=["\x27]csrf_param["\x27][^>]*content=["\x27]([^"\x27]+)["\x27]', caseSensitive: false)
            .firstMatch(html) ??
        RegExp(r'content=["\x27]([^"\x27]+)["\x27][^>]*name=["\x27]csrf_param["\x27]', caseSensitive: false)
            .firstMatch(html);
    final t = RegExp(r'name=["\x27]csrf_token["\x27][^>]*content=["\x27]([^"\x27]+)["\x27]', caseSensitive: false)
            .firstMatch(html) ??
        RegExp(r'content=["\x27]([^"\x27]+)["\x27][^>]*name=["\x27]csrf_token["\x27]', caseSensitive: false)
            .firstMatch(html);
    if (p == null || t == null) return null;
    return (param: p.group(1)!.trim(), token: t.group(1)!.trim());
  }

  static ({String param, String token})? extractJsonCsrf(dynamic decoded) {
    if (decoded is! Map) return null;
    final csrf = decoded['csrf'];
    if (csrf is Map) {
      final p = _str(csrf, ['csrf_param', 'csrfParam']);
      final t = _str(csrf, ['csrf_token', 'csrfToken']);
      if (p != null && t != null) return (param: p, token: t);
    }
    final p = _str(decoded, ['csrf_param', 'csrfParam']);
    final t = _str(decoded, ['csrf_token', 'csrfToken']);
    if (p != null && t != null) return (param: p, token: t);
    return null;
  }

  static int? parseLockoutSeconds(dynamic decoded) {
    if (decoded is! Map) return null;
    final sec = _int(decoded, ['remain_time', 'waittime', 'WaitTime', 'locktime']);
    if (sec != null && sec > 0) return sec;
    return null;
  }

  static bool looksUnauthenticated(String raw, dynamic decoded) {
    if (decoded is Map) {
      final err = _str(decoded, ['errorCategory', 'error', 'err']);
      if (err != null &&
          (err.toLowerCase().contains('csrf') ||
              err.toLowerCase().contains('auth') ||
              err.toLowerCase().contains('session') ||
              err == 'not_login')) {
        return true;
      }
    }
    return raw.contains('user_login_nonce') || raw.contains('txt_Username');
  }

  static DeviceInfo parseDeviceInfo(String raw) {
    final decoded = decodeJson(raw);
    if (decoded is! Map) return const DeviceInfo();
    final uptimeSec = _int(decoded, ['UpTime', 'uptime', 'SystemUpTime']);
    return DeviceInfo(
      model: _str(decoded, ['DeviceName', 'ProductClass', 'ModelName', 'DeviceType']) ?? 'Huawei DG8045',
      serial: _str(decoded, ['SerialNumber', 'SN', 'Serial']),
      softwareVersion: _str(decoded, ['SoftwareVersion', 'SoftVersion', 'FirmwareVersion']),
      hardwareVersion: _str(decoded, ['HardwareVersion', 'HardVersion']),
      uptime: uptimeSec == null ? null : Duration(seconds: uptimeSec),
      cpuPercent: _double(decoded, ['CpuUsed', 'CPUUsage', 'cpu_percent']),
      memPercent: _double(decoded, ['MemUsed', 'MemoryUsage', 'mem_percent']),
    );
  }

  static DslInfo parseDslInfo(String raw) {
    final decoded = decodeJson(raw);
    if (decoded is! Map) return const DslInfo(connected: false);
    final status = _str(decoded, ['Status', 'LineStatus', 'LinkStatus', 'DslStatus']);
    final snrDown = _scaleDslTenths(_double(decoded, ['DownstreamNoiseMargin', 'DownSNR', 'SnrDown', 'SNRDown']));
    final snrUp = _scaleDslTenths(_double(decoded, ['UpstreamNoiseMargin', 'UpSNR', 'SnrUp', 'SNRUp']));
    final attDown = _scaleDslTenths(_double(decoded, ['DownstreamAttenuation', 'DownAttenuation', 'AttenDown']));
    final attUp = _scaleDslTenths(_double(decoded, ['UpstreamAttenuation', 'UpAttenuation', 'AttenUp']));
    final curDown = _int(decoded, ['DownstreamCurrRate', 'DownCurrRate', 'CurrDownRate', 'DownstreamRate']);
    final curUp = _int(decoded, ['UpstreamCurrRate', 'UpCurrRate', 'CurrUpRate', 'UpstreamRate']);
    final maxDown = _int(decoded, ['DownstreamMaxRate', 'DownMaxRate', 'MaxDownRate']);
    final maxUp = _int(decoded, ['UpstreamMaxRate', 'UpMaxRate', 'MaxUpRate']);
    final crc = _int(decoded, ['DownstreamCRCErrors', 'CRCErrors', 'CrcErrors', 'CRC']);
    final fec = _int(decoded, ['DownstreamFECErrors', 'FECErrors', 'FecErrors', 'FEC']);
    final mod = _str(decoded, ['ModulationType', 'StandardUsed', 'DslMode', 'LineMode']);

    final sLower = (status ?? '').toLowerCase();
    final isUp = sLower == 'up' ||
        sLower == 'showtime' ||
        sLower == 'connected' ||
        (curDown != null && curDown > 0);

    return DslInfo(
      connected: isUp,
      status: status,
      modulation: mod,
      snrDownDb: snrDown,
      snrUpDb: snrUp,
      attenuationDownDb: attDown,
      attenuationUpDb: attUp,
      currentDownKbps: curDown,
      currentUpKbps: curUp,
      maxDownKbps: maxDown,
      maxUpKbps: maxUp,
      crcErrors: crc,
      fecErrors: fec,
    );
  }

  /// Huawei DSL APIs often return SNR/Attenuation in tenths of dB (e.g. 142 => 14.2 dB).
  static double? _scaleDslTenths(double? v) {
    if (v == null) return null;
    if (v.abs() > 80) return v / 10.0;
    return v;
  }

  static List<ConnectedDevice> parseHosts(String raw) {
    final decoded = decodeJson(raw);
    final items = _asList(decoded, ['Hosts', 'HostList', 'data']);
    final out = <ConnectedDevice>[];
    final seen = <String>{};

    for (final item in items) {
      if (item is! Map) continue;
      final macRaw = _str(item, ['MACAddress', 'MacAddress', 'mac', 'PhysAddress']);
      if (macRaw == null || macRaw.isEmpty) continue;
      final mac = normalizeMac(macRaw);
      if (!seen.add(mac)) continue;

      final active = _bool(item, ['Active', 'Online', 'Status']) ?? true;
      final iface = _str(item, ['Layer2Interface', 'InterfaceType', 'ConnectType', 'Port', 'AssociatedDevice']) ?? '';
      final kind = _parseKind(iface, _int(item, ['Frequency', 'Band', 'Radio']));
      final rssi = _int(item, ['RSSI', 'SignalStrength', 'Rssi']);
      final rate = _int(item, ['LinkRate', 'TxRate', 'MaxBitRate']);

      out.add(ConnectedDevice(
        mac: mac,
        ip: _str(item, ['IPAddress', 'IpAddress', 'ip']),
        hostName: _str(item, ['HostName', 'ActualName', 'Name', 'DeviceName']),
        online: active,
        kind: kind,
        rssi: (rssi != null && rssi < 0) ? rssi : null,
        linkRateMbps: (rate != null && rate > 0) ? rate : null,
        port: iface.isEmpty ? null : iface,
      ));
    }
    return out;
  }

  static ConnectionKind _parseKind(String iface, int? freq) {
    final lower = iface.toLowerCase();
    if (freq == 5 || lower.contains('5g') || lower.contains('ssid5') || lower.contains('wlan2') || lower.contains('ac')) {
      return ConnectionKind.wifi5;
    }
    if (lower.contains('eth') || lower.contains('lan') || lower.contains('wired')) {
      return ConnectionKind.lan;
    }
    if (freq == 2 ||
        lower.contains('2.4') ||
        lower.contains('2g') ||
        lower.contains('ssid') ||
        lower.contains('wifi') ||
        lower.contains('wlan') ||
        lower.contains('802.11')) {
      return ConnectionKind.wifi24;
    }
    return ConnectionKind.unknown;
  }

  static MacFilterState parseMacFilter(String raw) {
    final decoded = decodeJson(raw);
    if (decoded == null) return const MacFilterState();

    bool? enabled;
    bool? isBlacklist;
    final entries = <MacFilterEntry>[];

    if (decoded is Map) {
      enabled = _bool(decoded, ['Enable', 'Enabled', 'MacFilterEnable', 'MacFilterRight']);
      final mode = _str(decoded, ['FilterMode', 'Mode', 'Policy', 'MacFilterPolicy'])?.toLowerCase();
      if (mode != null) {
        if (mode.contains('black') || mode == '0' || mode == 'deny') {
          isBlacklist = true;
        } else if (mode.contains('white') || mode == '1' || mode == 'allow') {
          isBlacklist = false;
        }
      }
      final list = _asList(decoded, ['MacFilterList', 'MacFilters', 'Entries', 'Rules', 'data']);
      for (var i = 0; i < list.length; i++) {
        final item = list[i];
        if (item is Map) {
          final mac = _str(item, ['MACAddress', 'MacAddress', 'SourceMACAddress', 'mac']);
          if (mac != null && mac.isNotEmpty) {
            final id = _str(item, ['ID', 'id', 'Domain']) ?? '${i + 1}';
            entries.add(MacFilterEntry(domain: id, mac: normalizeMac(mac)));
          }
        } else if (item is String && item.contains(':')) {
          entries.add(MacFilterEntry(domain: '${i + 1}', mac: normalizeMac(item)));
        }
      }
    } else if (decoded is List) {
      for (var i = 0; i < decoded.length; i++) {
        final item = decoded[i];
        if (item is Map) {
          final mac = _str(item, ['MACAddress', 'MacAddress', 'SourceMACAddress', 'mac']);
          if (mac != null && mac.isNotEmpty) {
            final id = _str(item, ['ID', 'id', 'Domain']) ?? '${i + 1}';
            entries.add(MacFilterEntry(domain: id, mac: normalizeMac(mac)));
          }
        }
      }
    }

    return MacFilterState(enabled: enabled, isBlacklist: isBlacklist, entries: entries);
  }

  static List<WlanConfig> parseWlanConfigs(String raw) {
    final decoded = decodeJson(raw);
    final items = _asList(decoded, ['Wlans', 'WlanList', 'SSIDList', 'data']);
    final out = <WlanConfig>[];

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is! Map) continue;
      final ssid = _str(item, ['WifiSsid', 'SSID', 'Ssid', 'ssid']);
      if (ssid == null || ssid.isEmpty) continue;

      final idStr = _str(item, ['ID', 'id', 'Domain']) ?? '${i + 1}';
      final freqStr = (_str(item, ['WifiFrequency', 'Frequency', 'Band', 'Standard']) ?? '').toLowerCase();
      final is5g = freqStr.contains('5g') || freqStr == '5' || freqStr.contains('ac') || idStr.contains('5');
      final rawIdx = _int(item, ['Index', 'index', 'SsidIndex']) ?? (i + 1);
      final normalizedIdx = is5g ? (rawIdx >= 5 ? rawIdx : rawIdx + 4) : (rawIdx >= 5 ? 1 : rawIdx);

      final hidden = _bool(item, ['WifiHide', 'SSIDHide', 'HideSSID']) ??
          (_bool(item, ['SSIDAdvertisementEnabled', 'WifiBroadcast']) == false);
      final enabled = _bool(item, ['WifiEnable', 'Enable', 'Enabled']) ?? true;
      final pwd = _str(item, ['WifiWpaPreSharedKey', 'PreSharedKey', 'Password', 'KeyPassphrase']);
      final ch = _str(item, ['WifiChannel', 'Channel', 'CurrentChannel']);
      final bw = _str(item, ['WifiBandwidth', 'Bandwidth', 'ChannelWidth']);
      final isGuest = _bool(item, ['IsGuest', 'Guest']) ?? idStr.toLowerCase().contains('guest');

      out.add(WlanConfig(
        domain: idStr,
        index: normalizedIdx,
        ssid: ssid,
        enabled: enabled,
        hidden: hidden,
        password: (pwd != null && pwd.isNotEmpty && !pwd.startsWith('***')) ? pwd : null,
        channel: ch,
        bandwidth: bw,
        isGuest: isGuest,
      ));
    }
    return out;
  }

  static WlanAdvancedInfo parseWlanAdvanced({String? advRaw, String? wpsRaw, String? guestRaw}) {
    bool? wps;
    bool? guestEn;
    String? guestSsid;
    String? ch2g;
    String? bw2g;
    String? ch5g;
    String? bw5g;

    if (advRaw != null) {
      final d = decodeJson(advRaw);
      final list = _asList(d, ['WlanAdv', 'data']);
      for (final item in list) {
        if (item is! Map) continue;
        final freq = (_str(item, ['WifiFrequency', 'Frequency', 'Band', 'ID']) ?? '').toLowerCase();
        final is5g = freq.contains('5g') || freq == '5' || freq.contains('2');
        final ch = _str(item, ['WifiChannel', 'Channel']);
        final bw = _str(item, ['WifiBandwidth', 'Bandwidth', 'ChannelWidth']);
        if (is5g) {
          ch5g ??= ch;
          bw5g ??= bw;
        } else {
          ch2g ??= ch;
          bw2g ??= bw;
        }
        wps ??= _bool(item, ['WpsEnable', 'WPSEnable', 'WpsStatus']);
      }
    }

    if (wpsRaw != null) {
      final d = decodeJson(wpsRaw);
      if (d is Map) {
        wps = _bool(d, ['WpsEnable', 'WPSEnable', 'Enable', 'Status']) ?? wps;
      }
    }

    if (guestRaw != null) {
      final d = decodeJson(guestRaw);
      if (d is Map) {
        guestEn = _bool(d, ['Enable', 'GuestEnable', 'WifiEnable']);
        guestSsid = _str(d, ['WifiSsid', 'SSID', 'Ssid']);
      } else if (d is List && d.isNotEmpty && d.first is Map) {
        final m = d.first as Map;
        guestEn = _bool(m, ['Enable', 'GuestEnable', 'WifiEnable']);
        guestSsid = _str(m, ['WifiSsid', 'SSID', 'Ssid']);
      }
    }

    return WlanAdvancedInfo(
      wpsEnabled: wps,
      guestWifiEnabled: guestEn,
      guestSsid: guestSsid,
      channel2g: ch2g,
      bandwidth2g: bw2g,
      channel5g: ch5g,
      bandwidth5g: bw5g,
    );
  }

  static ({int rx, int tx})? parseTrafficCounters(String raw) {
    final decoded = decodeJson(raw);
    final items = _asList(decoded, ['WanList', 'Wans', 'data']);
    var totalRx = 0;
    var totalTx = 0;
    var found = false;

    for (final item in items) {
      if (item is! Map) continue;
      final rx = _int(item, ['TotalBytesReceived', 'BytesReceived', 'RxBytes', 'DownBytes', 'RecvBytes']);
      final tx = _int(item, ['TotalBytesSent', 'BytesSent', 'TxBytes', 'UpBytes', 'SendBytes']);
      if (rx != null || tx != null) {
        found = true;
        totalRx += rx ?? 0;
        totalTx += tx ?? 0;
      }
    }
    return found ? (rx: totalRx, tx: totalTx) : null;
  }

  static AdvancedNetworkInfo parseAdvancedNetwork({
    String? upnpRaw,
    String? dnsRaw,
    String? dhcpRaw,
    String? firewallRaw,
    String? portMapRaw,
  }) {
    bool? upnp;
    if (upnpRaw != null) {
      final d = decodeJson(upnpRaw);
      if (d is Map) upnp = _bool(d, ['Enable', 'UpnpEnable', 'UPnPEnable', 'Status']);
    }

    String? pDns;
    String? sDns;
    if (dnsRaw != null) {
      final d = decodeJson(dnsRaw);
      if (d is Map) {
        pDns = _str(d, ['PrimaryDNS', 'DNSServer1', 'DnsServer1', 'MainDNS']);
        sDns = _str(d, ['SecondaryDNS', 'DNSServer2', 'DnsServer2', 'BackupDNS']);
        final combined = _str(d, ['DNSServers', 'DnsServers']);
        if ((pDns == null || pDns.isEmpty) && combined != null && combined.isNotEmpty) {
          final parts = combined.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
          if (parts.isNotEmpty) pDns = parts[0];
          if (parts.length > 1) sDns = parts[1];
        }
      }
    }

    String? fwLevel;
    if (firewallRaw != null) {
      final d = decodeJson(firewallRaw);
      if (d is Map) fwLevel = _str(d, ['Level', 'FirewallLevel', 'SecurityLevel', 'Mode']);
    }

    final dhcpList = <DhcpReservation>[];
    if (dhcpRaw != null) {
      for (final item in _asList(decodeJson(dhcpRaw), ['StaticDhcp', 'DhcpStaticList', 'data'])) {
        if (item is! Map) continue;
        final mac = _str(item, ['MACAddress', 'MacAddress', 'Chaddr', 'mac']);
        final ip = _str(item, ['IPAddress', 'IpAddress', 'Yiaddr', 'ip']);
        if (mac != null && ip != null) {
          dhcpList.add(DhcpReservation(
            mac: normalizeMac(mac),
            ip: ip,
            hostName: _str(item, ['HostName', 'Name', 'Description']),
          ));
        }
      }
    }

    final pfList = <PortForwardRule>[];
    if (portMapRaw != null) {
      for (final item in _asList(decodeJson(portMapRaw), ['PortMappings', 'Rules', 'data'])) {
        if (item is! Map) continue;
        final ip = _str(item, ['InternalClient', 'InternalIP', 'LocalIP', 'IPAddress']);
        final ext = _str(item, ['ExternalPort', 'StartPort', 'RemotePort']);
        if (ip != null && ext != null) {
          pfList.add(PortForwardRule(
            name: _str(item, ['PortMappingDescription', 'Description', 'Name']) ?? 'Rule',
            protocol: _str(item, ['PortMappingProtocol', 'Protocol']) ?? 'TCP/UDP',
            externalPort: ext,
            internalPort: _str(item, ['InternalPort', 'LocalPort']) ?? ext,
            internalIp: ip,
            enabled: _bool(item, ['PortMappingEnabled', 'Enable', 'Enabled']) ?? true,
          ));
        }
      }
    }

    return AdvancedNetworkInfo(
      upnpEnabled: upnp,
      primaryDns: pDns,
      secondaryDns: sDns,
      firewallLevel: fwLevel,
      staticDhcp: dhcpList,
      portForwards: pfList,
    );
  }

  // ------------------------------------------------------------------ helpers

  static List<dynamic> _asList(dynamic decoded, List<String> wrapperKeys) {
    if (decoded == null) return const [];
    if (decoded is List) return decoded;
    if (decoded is Map) {
      for (final k in wrapperKeys) {
        final v = decoded[k];
        if (v is List) return v;
      }
      return [decoded];
    }
    return const [];
  }

  static String? _str(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v != null) {
        final s = v.toString().trim();
        if (s.isNotEmpty) return s;
      }
    }
    return null;
  }

  static int? _int(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) {
        final p = int.tryParse(v.trim());
        if (p != null) return p;
      }
    }
    return null;
  }

  static double? _double(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is double) return v;
      if (v is num) return v.toDouble();
      if (v is String) {
        final cleaned = v.trim().replaceAll(RegExp(r'[^0-9.\-]'), '');
        final p = double.tryParse(cleaned);
        if (p != null) return p;
      }
    }
    return null;
  }

  static bool? _bool(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is bool) return v;
      if (v is num) return v != 0;
      if (v is String) {
        final s = v.trim().toLowerCase();
        if (s == '1' || s == 'true' || s == 'on' || s == 'yes' || s == 'up' || s == 'enabled') return true;
        if (s == '0' || s == 'false' || s == 'off' || s == 'no' || s == 'down' || s == 'disabled') return false;
      }
    }
    return null;
  }
}

/// Live REST/JSON adapter for WE-branded Huawei DG8045 (VDSL/ADSL & AP mode).
class HuaweiDG8045Adapter extends RouterAdapter {
  HuaweiDG8045Adapter(this.profile, this._password) : _http = RouterHttp.forProfile(profile);

  static const modelId = 'huawei_dg8045';
  static const modelLabel = 'Huawei DG8045 (WE)';
  static const defaultUrl = 'http://192.168.1.1';

  @override
  final RouterProfile profile;
  final String _password;
  final RouterHttp _http;

  bool _loggedIn = false;
  Future<void>? _loginInFlight;
  String? _csrfParam;
  String? _csrfToken;

  RouterCapabilities _caps = const RouterCapabilities(
    supportsOptical: false,
    supportsDsl: true,
    supportsGuestWifi: true,
    supportsWps: true,
    supportsBandwidth: true,
    supportsStaticDhcp: true,
    supportsUpnp: true,
    supportsDnsConfig: true,
    supportsChannelEdit: true,
    supportsPortForwarding: true,
  );

  Dio get _dio => _http.dio;

  @override
  Set<RouterCapability> get capabilities => {
        RouterCapability.deviceInfo,
        RouterCapability.devices,
        RouterCapability.traffic,
        RouterCapability.wlanRead,
        RouterCapability.wlanWrite,
        RouterCapability.macFilter,
        RouterCapability.reboot,
        RouterCapability.rawRequest,
      };

  @override
  RouterCapabilities get routerCapabilities => _caps;

  // ------------------------------------------------------------------ session

  @override
  Future<void> login() => _loginInFlight ??= _doLogin().whenComplete(() => _loginInFlight = null);

  Future<void> _doLogin() async {
    _loggedIn = false;
    _csrfParam = null;
    _csrfToken = null;
    await _http.cookies.deleteAll();

    // Step 1: Fetch index page to obtain initial SessionID cookie and CSRF meta tags.
    final indexRes = await _raw('GET', Dg8045Paths.index);
    _captureCsrfFromHtml(indexRes.data ?? '');

    // Step 2: Try modern SCRAM-SHA256 flow (/api/system/user_login_nonce -> proof).
    final firstNonce = Dg8045Crypto.randomHex(32);
    final nonceRes = await _raw(
      'POST',
      Dg8045Paths.loginNonce,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'username': profile.username,
          'firstnonce': firstNonce,
        },
      },
      allow404: true,
    );

    if (nonceRes.statusCode == 404) {
      await _doLegacyLogin();
      return;
    }

    final nonceJson = Dg8045Parser.decodeJson(nonceRes.data ?? '');
    _captureCsrfFromJson(nonceJson);
    if (nonceJson is! Map) {
      await _doLegacyLogin();
      return;
    }

    final lockSec = Dg8045Parser.parseLockoutSeconds(nonceJson);
    if (lockSec != null) throw RouterAuthException('locked:$lockSec');

    final salt = nonceJson['salt']?.toString();
    final serverNonce = nonceJson['servernonce']?.toString();
    final iterations = (nonceJson['iterations'] is num)
        ? (nonceJson['iterations'] as num).toInt()
        : int.tryParse(nonceJson['iterations']?.toString() ?? '') ?? 100;

    if (salt == null || serverNonce == null || serverNonce.isEmpty) {
      // Some WE builds respond with an error on wrong username or require legacy login.
      final errCat = nonceJson['errorCategory']?.toString().toLowerCase() ?? '';
      if (errCat.contains('user') || errCat.contains('pass') || errCat.contains('auth')) {
        throw const RouterAuthException('rejected');
      }
      await _doLegacyLogin();
      return;
    }

    final proof = Dg8045Crypto.scramClientProof(
      password: _password,
      saltHex: salt,
      iterations: iterations,
      firstNonce: firstNonce,
      serverNonce: serverNonce,
    );

    final proofRes = await _raw(
      'POST',
      Dg8045Paths.loginProof,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'clientproof': proof,
          'finalnonce': serverNonce,
        },
      },
    );

    final proofJson = Dg8045Parser.decodeJson(proofRes.data ?? '');
    _captureCsrfFromJson(proofJson);
    if (proofJson is Map) {
      final lock = Dg8045Parser.parseLockoutSeconds(proofJson);
      if (lock != null) throw RouterAuthException('locked:$lock');
      final errCat = proofJson['errorCategory']?.toString().toLowerCase();
      final errNum = proofJson['err'];
      final ok = errCat == 'ok' ||
          errNum == 0 ||
          proofJson.containsKey('serversignature') ||
          proofJson['rsapubkeysignature'] != null;
      if (!ok) {
        throw const RouterAuthException('rejected');
      }
    }
    _loggedIn = true;
  }

  Future<void> _doLegacyLogin() async {
    final hash = Dg8045Crypto.legacyLoginHash(
      username: profile.username,
      password: _password,
      csrfParam: _csrfParam ?? '',
      csrfToken: _csrfToken ?? '',
    );
    final res = await _raw(
      'POST',
      Dg8045Paths.loginLegacy,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'data': {
          'UserName': profile.username,
          'Password': hash,
        },
      },
    );
    final decoded = Dg8045Parser.decodeJson(res.data ?? '');
    _captureCsrfFromJson(decoded);
    if (decoded is Map) {
      final lock = Dg8045Parser.parseLockoutSeconds(decoded);
      if (lock != null) throw RouterAuthException('locked:$lock');
      final errCat = decoded['errorCategory']?.toString().toLowerCase();
      if (errCat != null && errCat != 'ok' && decoded['err'] != 0) {
        throw const RouterAuthException('rejected');
      }
    }
    _loggedIn = true;
  }

  @override
  Future<void> logout() async {
    if (!_loggedIn) return;
    _loggedIn = false;
    try {
      await _raw(
        'POST',
        Dg8045Paths.logout,
        jsonBody: {
          if (_csrfParam != null && _csrfToken != null)
            'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        },
        allow404: true,
      );
    } on RouterException {
      // Best effort; session times out on the router anyway.
    }
  }

  void _captureCsrfFromHtml(String html) {
    final pair = Dg8045Parser.extractHtmlCsrf(html);
    if (pair != null) {
      _csrfParam = pair.param;
      _csrfToken = pair.token;
    }
  }

  void _captureCsrfFromJson(dynamic decoded) {
    final pair = Dg8045Parser.extractJsonCsrf(decoded);
    if (pair != null) {
      _csrfParam = pair.param;
      _csrfToken = pair.token;
    }
  }

  Future<String> _get(String path) => _send('GET', path);

  Future<String?> _getOptional(String path) async {
    try {
      return await _send('GET', path, allow404: true);
    } on RouterException {
      return null;
    }
  }

  Future<String> _postJson(String path, Map<String, Object?> data, {String action = 'edit'}) async {
    return _send(
      'POST',
      path,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'action': action,
        'data': data,
      },
    );
  }

  Future<String> _send(
    String method,
    String path, {
    Map<String, Object?>? jsonBody,
    bool auth = true,
    bool allow404 = false,
  }) async {
    if (auth && !_loggedIn) await login();
    var res = await _raw(method, path, jsonBody: jsonBody, allow404: allow404);
    if (allow404 && res.statusCode == 404) return '';
    var body = res.data ?? '';
    var decoded = Dg8045Parser.decodeJson(body);
    _captureCsrfFromJson(decoded);

    if (auth && Dg8045Parser.looksUnauthenticated(body, decoded)) {
      _loggedIn = false;
      await login();
      if (jsonBody != null && _csrfParam != null && _csrfToken != null) {
        jsonBody = {...jsonBody, 'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken}};
      }
      res = await _raw(method, path, jsonBody: jsonBody, allow404: allow404);
      if (allow404 && res.statusCode == 404) return '';
      body = res.data ?? '';
      decoded = Dg8045Parser.decodeJson(body);
      _captureCsrfFromJson(decoded);
      if (Dg8045Parser.looksUnauthenticated(body, decoded)) {
        throw const RouterAuthException('session');
      }
    }
    return body;
  }

  Future<Response<String>> _raw(
    String method,
    String path, {
    Map<String, Object?>? jsonBody,
    bool allow404 = false,
  }) async {
    try {
      final r = await _dio.request<String>(
        path,
        data: jsonBody == null ? null : jsonEncode(jsonBody),
        options: Options(
          method: method,
          contentType: jsonBody != null ? Headers.jsonContentType : null,
          headers: {
            HttpHeaders.refererHeader: '${profile.baseUrl}/',
            HttpHeaders.acceptHeader: 'application/json, text/plain, */*',
            if (_csrfToken != null) '__RequestVerificationToken': _csrfToken!,
          },
        ),
      );
      final code = r.statusCode ?? 0;
      if (allow404 && code == 404) return r;
      if (code >= 400) throw RouterException('HTTP $code $path');
      return r;
    } on DioException catch (e) {
      throw _mapDio(e);
    }
  }

  RouterException _mapDio(DioException e) => switch (e.type) {
        DioExceptionType.badCertificate => RouterException('TLS certificate rejected for ${profile.host}'),
        DioExceptionType.connectionTimeout ||
        DioExceptionType.connectionError ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          RouterUnreachableException('${profile.host}: ${e.type.name}'),
        DioExceptionType.unknown when e.error is SocketException =>
          RouterUnreachableException('${profile.host}: ${(e.error as SocketException).message}'),
        _ => RouterException(e.message ?? e.type.name),
      };

  // --------------------------------------------------------------------- data

  @override
  Future<DeviceInfo> getDeviceInfo() async => Dg8045Parser.parseDeviceInfo(await _get(Dg8045Paths.deviceInfo));

  @override
  Future<OpticalInfo> getOpticalInfo() async =>
      throw const RouterUnsupportedException('Huawei DG8045 does not have a GPON optical port');

  @override
  Future<DslInfo?> getDslInfo() async {
    final raw = await _getOptional(Dg8045Paths.dslInfo);
    if (raw == null || raw.isEmpty) {
      return const DslInfo(connected: false);
    }
    return Dg8045Parser.parseDslInfo(raw);
  }

  @override
  Future<List<ConnectedDevice>> getDevices() async => Dg8045Parser.parseHosts(await _get(Dg8045Paths.hostInfo));

  @override
  Future<TrafficCounters> getTrafficCounters() async {
    final raw = await _get(Dg8045Paths.wan);
    final c = Dg8045Parser.parseTrafficCounters(raw);
    if (c == null) {
      throw const RouterUnsupportedException('No byte counters returned by /api/ntwk/wan');
    }
    return TrafficCounters(rxBytes: c.rx, txBytes: c.tx, at: DateTime.now());
  }

  @override
  Future<List<WlanConfig>> getWlanConfigs() async {
    final list = Dg8045Parser.parseWlanConfigs(await _get(Dg8045Paths.wlanBasic));
    list.sort((a, b) => a.index.compareTo(b.index));
    return list;
  }

  @override
  Future<WlanAdvancedInfo?> getWlanAdvanced() async {
    final advRaw = await _getOptional(Dg8045Paths.wlanAdv);
    final wpsRaw = await _getOptional(Dg8045Paths.wlanWps);
    final guestRaw = await _getOptional(Dg8045Paths.wlanGuest);

    _caps = _caps.copyWith(
      supportsChannelEdit: advRaw != null && advRaw.isNotEmpty,
      supportsBandwidth: advRaw != null && advRaw.isNotEmpty,
      supportsWps: (wpsRaw != null && wpsRaw.isNotEmpty) || (advRaw != null && advRaw.contains('Wps')),
      supportsGuestWifi: guestRaw != null && guestRaw.isNotEmpty,
    );

    if ((advRaw == null || advRaw.isEmpty) &&
        (wpsRaw == null || wpsRaw.isEmpty) &&
        (guestRaw == null || guestRaw.isEmpty)) {
      return null;
    }
    return Dg8045Parser.parseWlanAdvanced(advRaw: advRaw, wpsRaw: wpsRaw, guestRaw: guestRaw);
  }

  @override
  Future<void> updateWlan(WlanUpdate u) async {
    final err = u.validate();
    if (err != null) throw RouterException(err);

    await _postJson(Dg8045Paths.wlanBasic, {
      'ID': u.target.domain,
      if (u.ssid != null) 'WifiSsid': u.ssid!,
      if (u.password != null) 'WifiWpaPreSharedKey': u.password!,
      if (u.hidden != null) 'WifiHide': u.hidden!,
    });

    if (u.channel != null || u.bandwidth != null) {
      await _postJson(Dg8045Paths.wlanAdv, {
        'ID': u.target.is5g ? 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.5' : 'InternetGatewayDevice.LANDevice.1.WLANConfiguration.1',
        'WifiFrequency': u.target.is5g ? '5GHz' : '2.4GHz',
        if (u.channel != null) 'WifiChannel': u.channel!,
        if (u.bandwidth != null) 'WifiBandwidth': u.bandwidth!,
      });
    }

    // Live verification on basic SSID / hide change.
    final now = (await getWlanConfigs()).where((w) => w.domain == u.target.domain).toList();
    if (now.isEmpty ||
        (u.ssid != null && now.first.ssid != u.ssid) ||
        (u.hidden != null && now.first.hidden != u.hidden)) {
      throw const RouterException('err.not_applied');
    }
  }

  @override
  Future<void> setWpsEnabled(bool enabled) async {
    final res = await _send(
      'POST',
      Dg8045Paths.wlanWps,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'action': 'edit',
        'data': {'WpsEnable': enabled, 'Enable': enabled},
      },
      allow404: true,
    );
    if (res.isEmpty) {
      throw const RouterUnsupportedException('WPS endpoint unavailable on this firmware');
    }
  }

  @override
  Future<void> setGuestWifi({required bool enabled, String? ssid, String? password}) async {
    final res = await _send(
      'POST',
      Dg8045Paths.wlanGuest,
      jsonBody: {
        if (_csrfParam != null && _csrfToken != null)
          'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
        'action': 'edit',
        'data': {
          'Enable': enabled,
          'WifiEnable': enabled,
          if (ssid != null && ssid.trim().isNotEmpty) 'WifiSsid': ssid.trim(),
          if (password != null && password.isNotEmpty) 'WifiWpaPreSharedKey': password,
        },
      },
      allow404: true,
    );
    if (res.isEmpty) {
      throw const RouterUnsupportedException('Guest Wi-Fi endpoint unavailable on this firmware');
    }
  }

  @override
  Future<AdvancedNetworkInfo?> getAdvancedNetwork() async {
    final upnpRaw = await _getOptional(Dg8045Paths.upnp);
    final dnsRaw = await _getOptional(Dg8045Paths.dns);
    final dhcpRaw = await _getOptional(Dg8045Paths.dhcpStatic);
    final fwRaw = await _getOptional(Dg8045Paths.firewall);
    final pmRaw = await _getOptional(Dg8045Paths.portMapping);

    _caps = _caps.copyWith(
      supportsUpnp: upnpRaw != null && upnpRaw.isNotEmpty,
      supportsDnsConfig: dnsRaw != null && dnsRaw.isNotEmpty,
      supportsStaticDhcp: dhcpRaw != null && dhcpRaw.isNotEmpty,
      supportsPortForwarding: pmRaw != null && pmRaw.isNotEmpty,
    );

    final info = Dg8045Parser.parseAdvancedNetwork(
      upnpRaw: upnpRaw,
      dnsRaw: dnsRaw,
      dhcpRaw: dhcpRaw,
      firewallRaw: fwRaw,
      portMapRaw: pmRaw,
    );
    return info.hasAny ? info : null;
  }

  @override
  Future<void> setUpnpEnabled(bool enabled) async {
    await _postJson(Dg8045Paths.upnp, {'Enable': enabled, 'UpnpEnable': enabled});
  }

  @override
  Future<void> setDnsServers(String primary, {String? secondary}) async {
    await _postJson(Dg8045Paths.dns, {
      'PrimaryDNS': primary,
      if (secondary != null && secondary.isNotEmpty) 'SecondaryDNS': secondary,
      'DNSServers': secondary != null && secondary.isNotEmpty ? '$primary,$secondary' : primary,
    });
  }

  @override
  Future<void> addStaticDhcp({required String mac, required String ip, String? hostName}) async {
    await _postJson(
      Dg8045Paths.dhcpStatic,
      {
        'MACAddress': normalizeMac(mac),
        'IPAddress': ip.trim(),
        if (hostName != null && hostName.trim().isNotEmpty) 'HostName': hostName.trim(),
      },
      action: 'add',
    );
  }

  @override
  Future<void> addPortForward(PortForwardRule rule) async {
    await _postJson(
      Dg8045Paths.portMapping,
      {
        'PortMappingDescription': rule.name,
        'PortMappingProtocol': rule.protocol,
        'ExternalPort': rule.externalPort,
        'InternalPort': rule.internalPort,
        'InternalClient': rule.internalIp,
        'PortMappingEnabled': rule.enabled,
      },
      action: 'add',
    );
  }

  @override
  Future<MacFilterState> getMacFilter() async => Dg8045Parser.parseMacFilter(await _get(Dg8045Paths.macFilter));

  @override
  Future<void> ensureBlacklistMode() async {
    final s = await getMacFilter();
    if (s.isBlacklist == false && s.enabled == true) throw const RouterException('err.whitelist_mode');
    if (s.enabled == true && s.isBlacklist == true) return;
    await _postJson(Dg8045Paths.macFilter, {
      'Enable': true,
      'FilterMode': 'Blacklist',
      'MacFilterRight': 1,
      'MacFilterPolicy': 0,
    });
    final after = await getMacFilter();
    if (after.enabled == false || after.isBlacklist == false) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> blockMac(String mac) async {
    final m = normalizeMac(mac);
    await ensureBlacklistMode();
    if ((await getMacFilter()).contains(m)) return;
    await _postJson(Dg8045Paths.macFilter, {'MACAddress': m, 'SourceMACAddress': m}, action: 'add');
    if (!(await getMacFilter()).contains(m)) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> unblockMac(String mac) async {
    final m = normalizeMac(mac);
    final entries = (await getMacFilter()).entries.where((e) => e.mac == m).toList();
    if (entries.isEmpty) return;
    for (final e in entries) {
      await _postJson(
        Dg8045Paths.macFilter,
        {'ID': e.domain, 'MACAddress': m},
        action: 'delete',
      );
    }
    if ((await getMacFilter()).contains(m)) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> reboot() async {
    try {
      await _postJson(Dg8045Paths.reboot, const {}, action: 'reboot');
    } on RouterUnreachableException {
      // Connection drop while rebooting = success.
    }
    _loggedIn = false;
  }

  @override
  Future<RawResponse> rawRequest(String path, {String method = 'GET', Map<String, String>? form}) async {
    if (!_loggedIn) await login();
    final sw = Stopwatch()..start();
    try {
      final isPost = method.toUpperCase() == 'POST';
      final payload = isPost
          ? jsonEncode({
              if (_csrfParam != null && _csrfToken != null)
                'csrf': {'csrf_param': _csrfParam, 'csrf_token': _csrfToken},
              if (form != null && form.isNotEmpty) 'data': form,
            })
          : null;
      final r = await _dio.request<String>(
        path.startsWith('/') ? path : '/$path',
        data: payload,
        options: Options(
          method: method,
          contentType: isPost ? Headers.jsonContentType : null,
          headers: {
            HttpHeaders.refererHeader: '${profile.baseUrl}/',
            HttpHeaders.acceptHeader: 'application/json, text/plain, */*',
          },
          validateStatus: (_) => true,
        ),
      );
      return RawResponse(
        statusCode: r.statusCode ?? 0,
        headers: r.headers.map,
        body: r.data ?? '',
        elapsed: sw.elapsed,
      );
    } on DioException catch (e) {
      throw _mapDio(e);
    }
  }

  @override
  void dispose() => _dio.close();
}
