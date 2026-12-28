import '../models.dart';

/// A JS constructor call found in a Huawei page, e.g.
/// `new stOpticInfo("InternetGatewayDevice\x2eX_HW_DEBUG...","2.21","-19.10",...)`.
class JsObject {
  const JsObject(this.className, this.args, this.fields);

  final String className;
  final List<String> args;

  /// Lower-cased parameter name -> value, plus positional keys '0', '1', ...
  final Map<String, String> fields;

  String? pick(List<String> keys) => HuaweiParser.pick(fields, keys);
}

/// Pure parsing of Huawei ONT web pages. No I/O, fully unit-testable.
///
/// Field mapping prefers the `function stXxx(a,b,c)` signature declared in the
/// same page, so it adapts to firmware variants. Positional fallbacks are the
/// layouts seen on HG8145V5 firmware; verify them with the Debug Inspector.
class HuaweiParser {
  HuaweiParser._();

  static final macRe = RegExp(r'^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}$');
  static final ipv4Re = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');
  static const _builtins = {'Array', 'Date', 'RegExp', 'Object', 'Image', 'Option', 'Error', 'XMLHttpRequest'};

  static String clean(String body) {
    var s = body;
    if (s.startsWith('\uFEFF')) s = s.substring(1);
    return s.trim();
  }

  static bool looksLikeLoginPage(String body) =>
      RegExp(r'txt_Username|txt_Password|loginbutton|id="?btnLogin', caseSensitive: false).hasMatch(body);

  /// `function Name(a, b, c)` -> {'Name': ['a','b','c']} (lower-cased).
  static Map<String, List<String>> parseFunctionDefs(String src) {
    final out = <String, List<String>>{};
    for (final m in RegExp(r'function\s+([A-Za-z_]\w*)\s*\(([^)]*)\)').allMatches(src)) {
      final params = m.group(2)!.split(',').map((p) => p.trim().toLowerCase()).where((p) => p.isNotEmpty).toList();
      if (params.isNotEmpty) out[m.group(1)!] = params;
    }
    return out;
  }

  static List<JsObject> parseObjects(
    String src, {
    String? className,
    List<String>? fallbackParams,
    Map<String, List<String>> extraDefs = const {},
  }) {
    final defs = {...extraDefs, ...parseFunctionDefs(src)};
    final re = className == null
        ? RegExp(r'new\s+([A-Za-z_]\w*)\s*\(')
        : RegExp('new\\s+(${RegExp.escape(className)})\\s*\\(');
    final out = <JsObject>[];
    for (final m in re.allMatches(src)) {
      final name = m.group(1)!;
      if (_builtins.contains(name)) continue;
      final args = _parseArgs(src, m.end);
      if (args == null || args.isEmpty) continue;
      final params = defs[name] ?? (className != null ? fallbackParams : null) ?? const <String>[];
      final fields = <String, String>{};
      for (var i = 0; i < args.length; i++) {
        fields['$i'] = args[i];
        if (i < params.length) fields[params[i]] = args[i];
      }
      out.add(JsObject(name, args, fields));
    }
    return out;
  }

  /// `var name = 'value';` / `"value"` / number -> {lower-cased name: value}.
  static Map<String, String> parseVars(String src) {
    final out = <String, String>{};
    final re = RegExp(
        r'''var\s+([A-Za-z_]\w*)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|(-?\d+(?:\.\d+)?))\s*;''');
    for (final m in re.allMatches(src)) {
      final v = m.group(2) ?? m.group(3);
      out[m.group(1)!.toLowerCase()] = v != null ? unescapeJs(v) : m.group(4)!;
    }
    return out;
  }

  static String? pick(Map<String, String> fields, List<String> keys) {
    for (final k in keys) {
      final v = fields[k];
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  /// CSRF token embedded in pages: `<input type="hidden" name="onttoken" id="hwonttoken" value="...">`.
  static String? extractPageToken(String body) {
    final tag = RegExp(r'<input[^>]*onttoken[^>]*>', caseSensitive: false).firstMatch(body)?.group(0);
    if (tag != null) {
      final v = RegExp(r'''value\s*=\s*["']([^"']+)["']''', caseSensitive: false).firstMatch(tag)?.group(1);
      if (v != null && v.isNotEmpty) return v;
    }
    return parseVars(body)['token'];
  }

  /// Non-null when the login page reports a lockout / failure counter.
  static String? loginFailureHint(String body) {
    final vars = parseVars(body);
    final lock = int.tryParse(vars['locklefttime'] ?? vars['lockedlefttime'] ?? '');
    if (lock != null && lock > 0) return 'locked:$lock';
    final left = int.tryParse(vars['logintimes'] ?? vars['lefttimes'] ?? '');
    if (left != null) return 'attempts:$left';
    return null;
  }

  // ---------------------------------------------------------------- domains

  static DeviceInfo parseDeviceInfo(String body) {
    final o = parseObjects(body, className: 'stDeviceInfo', fallbackParams: const [
      'domain', 'manufacturer', 'manufactureroui', 'modelname', 'description', 'productclass', //
      'serialnumber', 'hardwareversion', 'softwareversion', 'modemfirmwareversion', 'enabledoptions',
      'additionalhardwareversion', 'additionalsoftwareversion', 'specversion', 'provisioningcode', 'uptime',
    ]);
    final f = o.isEmpty ? const <String, String>{} : o.first.fields;
    final vars = parseVars(body);
    final upSec = int.tryParse(pick(f, ['uptime']) ?? pick(vars, ['uptime', 'systemuptime', 'devuptime']) ?? '');
    return DeviceInfo(
      model: pick(f, ['modelname', 'productclass']) ?? RegExp(r'\bHG\d{4}\w*').firstMatch(body)?.group(0),
      serial: pick(f, ['serialnumber']),
      softwareVersion: pick(f, ['softwareversion']),
      hardwareVersion: pick(f, ['hardwareversion']),
      uptime: upSec == null ? null : Duration(seconds: upSec),
      cpuPercent: _num(pick(vars, ['cpuused', 'cpuusage', 'cpu'])),
      memPercent: _num(pick(vars, ['memused', 'memusage', 'mem'])),
    );
  }

  static OpticalInfo parseOptical(String body) {
    final o = parseObjects(body, className: 'stOpticInfo', fallbackParams: const [
      'domain', 'transopticpower', 'revopticpower', 'voltage', 'temperature', 'bias',
    ]);
    final f = {if (o.isNotEmpty) ...o.first.fields, ...parseVars(body)};
    var volt = _num(pick(f, ['voltage', 'supplyvoltage']));
    if (volt != null && volt > 100) volt /= 1000; // reported in mV
    var bias = _num(pick(f, ['bias', 'biascurrent']));
    if (bias != null && bias > 200) bias /= 1000; // reported in uA
    return OpticalInfo(
      txDbm: _num(pick(f, ['transopticpower', 'txpower', 'txopticalpower'])),
      rxDbm: _num(pick(f, ['revopticpower', 'rxpower', 'rxopticalpower'])),
      temperatureC: _num(pick(f, ['temperature'])),
      voltageV: volt,
      biasMa: bias,
    );
  }

  static final _statusRe = RegExp(r'^(online|offline)$', caseSensitive: false);

  /// GetLanUserDevInfo.asp. Reads only `var UserDevList = new Array(...)`: the
  /// page repeats the same hosts as `UserDevinfo` inside if/else branches, which
  /// would double-count. Falls back to the whole page on firmware without UserDevList.
  /// Result is de-duplicated by MAC (Online wins) and enriched with RSSI from
  /// `WifiWorkingModes` matched by MAC, then IP.
  static List<ConnectedDevice> parseLanDevices(String body) {
    final defs = parseFunctionDefs(body);
    final list = extractArrayBody(body, 'UserDevList') ?? body;
    final objs = parseObjects(list, className: 'USERDevice', extraDefs: defs, fallbackParams: const [
      'domain', 'ipaddr', 'macaddr', 'port', 'iptype', 'devtype', 'devstatus', 'porttype', 'time', 'hostname',
    ]);
    final modes = parseWifiWorkingModes(body);
    final modeByMac = {for (final m in modes) if (m.mac != null) m.mac!: m};
    final modeByIp = {for (final m in modes) if (m.ip != null) m.ip!: m};

    final byMac = <String, ConnectedDevice>{};
    for (final o in objs) {
      final rawMac = _firstMatching(o, ['macaddr', 'mac'], macRe);
      if (rawMac == null) continue;
      final mac = normalizeMac(rawMac);
      final ip = _firstMatching(o, ['ipaddr', 'ip'], ipv4Re);
      final port = o.pick(['port']) ?? '';
      final named = o.pick(['devstatus', 'status']);
      final status = (named != null && _statusRe.hasMatch(named))
          ? named
          : o.args.firstWhere(_statusRe.hasMatch, orElse: () => '');
      final mode = modeByMac[mac] ?? (ip == null ? null : modeByIp[ip]);
      var kind = kindFromPort(port, o.pick(['porttype']));
      if (kind == ConnectionKind.unknown && mode?.wifiMode != null) kind = kindFromWifiMode(mode!.wifiMode!);

      final d = ConnectedDevice(
        mac: mac,
        ip: ip,
        hostName: o.pick(['hostname', 'userdevalias']),
        online: status.toLowerCase() == 'online',
        kind: kind,
        rssi: mode?.rssi,
        port: port.isEmpty ? null : port,
        wifiMode: mode?.wifiMode,
      );
      final prev = byMac[mac];
      if (prev == null || (!prev.online && d.online) || (prev.online == d.online && prev.ip == null && d.ip != null)) {
        byMac[mac] = d;
      }
    }
    return byMac.values.toList();
  }

  /// `new stWifiWorkingMode(domain, WifiMode, IPAddress, MacAddress, rssi)`.
  static List<({String? mac, String? ip, int? rssi, String? wifiMode})> parseWifiWorkingModes(String body) {
    final src = extractArrayBody(body, 'WifiWorkingModes') ?? body;
    return [
      for (final o in parseObjects(src,
          className: 'stWifiWorkingMode',
          extraDefs: parseFunctionDefs(body),
          fallbackParams: const ['domain', 'wifimode', 'ipaddress', 'macaddress', 'rssi']))
        (
          mac: _firstMatching(o, ['macaddress', 'macaddr', 'mac'], macRe) == null
              ? null
              : normalizeMac(_firstMatching(o, ['macaddress', 'macaddr', 'mac'], macRe)!),
          ip: _firstMatching(o, ['ipaddress', 'ipaddr', 'ip'], ipv4Re),
          rssi: int.tryParse(o.pick(['rssi']) ?? ''),
          wifiMode: o.pick(['wifimode']),
        ),
    ];
  }

  /// Band from a WifiMode string such as "5G" / "2.4GHz"; unknown otherwise.
  static ConnectionKind kindFromWifiMode(String mode) {
    final m = mode.toUpperCase();
    if (m.contains('2.4')) return ConnectionKind.wifi24;
    if (RegExp(r'(^|[^0-9.])5\s*G').hasMatch(m)) return ConnectionKind.wifi5;
    return ConnectionKind.unknown;
  }

  /// Contents between the parentheses of `var <name> = new Array(...)`, or null.
  static String? extractArrayBody(String src, String varName) {
    final m = RegExp('var\\s+${RegExp.escape(varName)}\\s*=\\s*new\\s+Array\\s*\\(').firstMatch(src);
    if (m == null) return null;
    var depth = 0;
    for (var i = m.end; i < src.length; i++) {
      final c = src[i];
      if (c == '"' || c == "'") {
        i++;
        while (i < src.length && src[i] != c) {
          if (src[i] == '\\') i++;
          i++;
        }
      } else if (c == '(') {
        depth++;
      } else if (c == ')') {
        if (depth == 0) return src.substring(m.end, i);
        depth--;
      }
    }
    return null;
  }

  /// Wi-Fi association tables (wlaninfo.asp / getassociateddeviceinfo.asp).
  static List<ConnectedDevice> parseWifiStations(String body, {Map<String, List<String>> extraDefs = const {}}) {
    final out = <ConnectedDevice>[];
    for (final o in parseObjects(body, extraDefs: extraDefs)) {
      // Skip WLAN/BSSID objects: only association entries describe clients.
      if (!o.args.first.contains('AssociatedDevice') &&
          !RegExp('assoc|station', caseSensitive: false).hasMatch(o.className)) {
        continue;
      }
      final mac = _firstMatching(o, ['macaddress', 'macaddr', 'mac'], macRe);
      if (mac == null) continue;
      var rssi = int.tryParse(o.pick(['rssi', 'signalstrength', 'signal']) ?? '');
      rssi ??= o.args.map(int.tryParse).firstWhere((v) => v != null && v <= -10 && v >= -110, orElse: () => null);
      var rate = _num(o.pick(['txrate', 'linkrate', 'rxrate', 'txratekbps']));
      if (rate != null && rate > 10000) rate /= 1000; // kbps -> Mbps
      final idx = int.tryParse(RegExp(r'WLANConfiguration\.(\d+)').firstMatch(o.args.first)?.group(1) ?? '');
      out.add(ConnectedDevice(
        mac: normalizeMac(mac),
        rssi: rssi,
        linkRateMbps: rate?.round(),
        kind: idx == null ? ConnectionKind.unknown : (idx >= 5 ? ConnectionKind.wifi5 : ConnectionKind.wifi24),
      ));
    }
    return out;
  }

  /// HG8145V5 ports: SSID1-4 = 2.4 GHz, SSID5-8 = 5 GHz, LAN1-4 = Ethernet.
  static ConnectionKind kindFromPort(String port, [String? portType]) {
    final ssid = RegExp(r'SSID\s*(\d+)', caseSensitive: false).firstMatch(port);
    if (ssid != null) return int.parse(ssid.group(1)!) >= 5 ? ConnectionKind.wifi5 : ConnectionKind.wifi24;
    if (RegExp(r'^LAN|ETH', caseSensitive: false).hasMatch(port) ||
        RegExp(r'ETH', caseSensitive: false).hasMatch(portType ?? '')) {
      return ConnectionKind.lan;
    }
    return ConnectionKind.unknown;
  }

  /// Sums byte counters found in a statistics page. [lanSide] flips direction:
  /// on LAN ports "sent" is what the router pushed to clients, i.e. download.
  static ({int rx, int tx})? parseByteCounters(String body, {bool lanSide = false}) {
    var sent = 0, received = 0;
    var found = false;
    for (final o in parseObjects(body)) {
      final s = int.tryParse(o.pick(['bytessent', 'txbytes', 'sentbytes', 'totalbytessent']) ?? '');
      final r = int.tryParse(o.pick(['bytesreceived', 'rxbytes', 'receivedbytes', 'totalbytesreceived']) ?? '');
      if (s != null || r != null) {
        sent += s ?? 0;
        received += r ?? 0;
        found = true;
      }
    }
    if (!found) {
      // Pages without a function signature: Huawei stat objects lay out (domain, BytesSent, BytesReceived, ...).
      for (final o in parseObjects(body)) {
        if (!RegExp('stat', caseSensitive: false).hasMatch(o.className) || o.args.length < 3) continue;
        final s = int.tryParse(o.args[1]), r = int.tryParse(o.args[2]);
        if (s == null || r == null) continue;
        sent += s;
        received += r;
        found = true;
      }
    }
    if (!found) return null;
    return lanSide ? (rx: sent, tx: received) : (rx: received, tx: sent);
  }

  static List<WlanConfig> parseWlanConfigs(String body) {
    final keys = <String, String>{};
    for (final o in parseObjects(body)) {
      final d = o.args.first;
      if (!d.contains('PreSharedKey') && !RegExp('psk|presharedkey', caseSensitive: false).hasMatch(o.className)) {
        continue;
      }
      final wlan = RegExp(r'^(.*WLANConfiguration\.\d+)').firstMatch(d)?.group(1);
      final key = o.pick(['presharedkey', 'keypassphrase', 'value']) ?? (o.args.length > 1 ? o.args[1] : null);
      if (wlan != null && key != null && key.isNotEmpty && !RegExp(r'^\*+$').hasMatch(key)) keys[wlan] = key;
    }

    final out = <String, WlanConfig>{};
    for (final o in parseObjects(body, className: 'stWlan', fallbackParams: const ['domain', 'name', 'enable', 'ssid'])) {
      final domain = o.args.first;
      final idx = int.tryParse(RegExp(r'WLANConfiguration\.(\d+)$').firstMatch(domain)?.group(1) ?? '');
      final ssid = o.pick(['ssid']);
      if (idx == null || ssid == null) continue;
      bool? hidden;
      for (final e in o.fields.entries) {
        if (e.key.contains('advertis')) hidden = e.value == '0';
        if (e.key.contains('hide')) hidden = e.value == '1';
      }
      out[domain] = WlanConfig(
        domain: domain,
        index: idx,
        ssid: ssid,
        enabled: (o.pick(['enable', 'wlanenable']) ?? '1') == '1',
        hidden: hidden ?? false,
        password: keys[domain],
      );
    }
    return out.values.toList()..sort((a, b) => a.index.compareTo(b.index));
  }

  static MacFilterState parseMacFilter(String body) {
    final vars = parseVars(body);
    final objs = parseObjects(body);
    final flags = <String, String>{...vars};
    final entries = <MacFilterEntry>[];
    for (final o in objs) {
      final mac = _firstMatching(o, ['sourcemacaddress', 'macaddress', 'mac'], macRe);
      if (mac != null && o.args.first.contains('MacFilter')) {
        entries.add(MacFilterEntry(domain: o.args.first, mac: normalizeMac(mac)));
      } else {
        o.fields.forEach((k, v) => flags.putIfAbsent(k, () => v));
      }
    }
    final enable = pick(flags, ['macfilterright', 'macfilterenable', 'enablemacfilter']);
    final policy = pick(flags, ['macfilterpolicy', 'macfiltermode', 'filtermode']);
    return MacFilterState(
      enabled: enable == null ? null : enable == '1',
      // Huawei: MacFilterPolicy 0 = blacklist, 1 = whitelist.
      isBlacklist: policy == null ? null : policy == '0',
      entries: entries,
    );
  }

  // ---------------------------------------------------------------- helpers

  static String? _firstMatching(JsObject o, List<String> keys, RegExp re) {
    final named = o.pick(keys);
    if (named != null && re.hasMatch(named)) return named;
    for (final a in o.args) {
      if (re.hasMatch(a)) return a;
    }
    return null;
  }

  static double? _num(String? s) {
    if (s == null) return null;
    final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(s);
    return m == null ? null : double.tryParse(m.group(0)!);
  }

  /// Decodes JS string escapes; Huawei encodes '.' as `\x2e` throughout.
  static String unescapeJs(String s) {
    if (!s.contains('\\')) return s;
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c != '\\' || i + 1 >= s.length) {
        b.write(c);
        continue;
      }
      final n = s[++i];
      switch (n) {
        case 'x':
          final code = i + 2 < s.length ? int.tryParse(s.substring(i + 1, i + 3), radix: 16) : null;
          if (code != null) {
            b.writeCharCode(code);
            i += 2;
          } else {
            b.write(n);
          }
        case 'u':
          final code = i + 4 < s.length ? int.tryParse(s.substring(i + 1, i + 5), radix: 16) : null;
          if (code != null) {
            b.writeCharCode(code);
            i += 4;
          } else {
            b.write(n);
          }
        case 'n':
          b.write('\n');
        case 't':
          b.write('\t');
        case 'r':
          b.write('\r');
        default:
          b.write(n);
      }
    }
    return b.toString();
  }

  /// Reads a JS argument list starting right after '('. Null if unterminated.
  static List<String>? _parseArgs(String src, int start) {
    final args = <String>[];
    var i = start;
    while (i < src.length && args.length < 256) {
      while (i < src.length && (src[i] == ' ' || src[i] == '\n' || src[i] == '\r' || src[i] == '\t')) {
        i++;
      }
      if (i >= src.length) return null;
      final c = src[i];
      if (c == ')') return args;
      if (c == ',') {
        i++;
        continue;
      }
      if (c == '"' || c == "'") {
        final b = StringBuffer();
        i++;
        while (i < src.length && src[i] != c) {
          if (src[i] == '\\' && i + 1 < src.length) {
            b.write(src[i]);
            i++;
          }
          b.write(src[i]);
          i++;
        }
        if (i >= src.length) return null;
        i++; // closing quote
        args.add(unescapeJs(b.toString()));
        continue;
      }
      // Bare token (number, null, identifier, nested call): read to top-level ',' or ')'.
      final tokStart = i;
      var depth = 0;
      while (i < src.length) {
        final ch = src[i];
        if (ch == '"' || ch == "'") {
          i++;
          while (i < src.length && src[i] != ch) {
            if (src[i] == '\\') i++;
            i++;
          }
        } else if (ch == '(') {
          depth++;
        } else if (ch == ')') {
          if (depth == 0) break;
          depth--;
        } else if (ch == ',' && depth == 0) {
          break;
        }
        i++;
      }
      if (i >= src.length) return null;
      final tok = src.substring(tokStart, i).trim();
      if (tok.isNotEmpty) args.add(tok == 'null' ? '' : tok);
    }
    return null;
  }
}
