import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../net/router_http.dart';
import '../models.dart';
import '../router_adapter.dart';
import 'huawei_parser.dart';

/// Web UI paths on WE-branded HG8145V5 firmware. Kept in one place so a
/// firmware variant only needs this table changed (check with Debug Inspector).
class HuaweiPaths {
  HuaweiPaths._();
  static const randCount = '/asp/GetRandCount.asp';
  static const login = '/login.cgi';
  static const logout = '/logout.cgi?RequestFile=html/logout.html';
  static const optic = '/html/amp/opticinfo/opticinfo.asp';
  static const deviceInfo = '/html/ssmp/deviceinfo/deviceinfo.asp';
  static const lanUsers = '/html/bbsp/common/GetLanUserDevInfo.asp';
  static const wlanInfo = '/html/amp/wlaninfo/wlaninfo.asp';
  static const wlanAssoc = '/html/amp/wlaninfo/getassociateddeviceinfo.asp';
  static const wlanBasic = '/html/amp/wlanbasic/WlanBasic.asp';
  static const ethInfo = '/html/amp/ethinfo/ethinfo.asp';
  static const wanInfo = '/html/bbsp/waninfo/waninfo.asp';
  static const macFilter = '/html/bbsp/macfilter/macfilter.asp';
  static const reset = '/html/ssmp/reset/reset.asp';

  static const _macReq = 'RequestFile=html/bbsp/macfilter/macfilter.asp';
  static const macFilterMode = '/html/bbsp/macfilter/set.cgi?x=InternetGatewayDevice.X_HW_Security&$_macReq';
  static const macFilterAdd = '/html/bbsp/macfilter/add.cgi?x=InternetGatewayDevice.X_HW_Security.MacFilter&$_macReq';
  static const macFilterDel = '/html/bbsp/macfilter/del.cgi?$_macReq';
  static const resetSet =
      '/html/ssmp/reset/set.cgi?x=InternetGatewayDevice.X_HW_DEBUG.SMP.DM.ResetBoard&RequestFile=html/ssmp/reset/reset.asp';
  static String wlanSet(String domain, {required bool withKey}) =>
      '/html/amp/wlanbasic/set.cgi?y=$domain${withKey ? '&k=$domain.PreSharedKey.1' : ''}'
      '&RequestFile=html/amp/wlanbasic/WlanBasic.asp';
}

class HuaweiHG8145V5Adapter extends RouterAdapter {
  HuaweiHG8145V5Adapter(this.profile, this._password) : _http = RouterHttp.forProfile(profile);

  static const modelId = 'huawei_hg8145v5';
  static const modelLabel = 'Huawei HG8145V5 (WE)';
  static const defaultUrl = 'https://192.168.100.1';

  @override
  final RouterProfile profile;
  final String _password;
  final RouterHttp _http;
  bool _loggedIn = false;
  Future<void>? _loginInFlight;

  Dio get _dio => _http.dio;
  Uri get _root => Uri.parse('${profile.baseUrl}/');

  @override
  Set<RouterCapability> get capabilities => RouterCapability.values.toSet();

  @override
  RouterCapabilities get routerCapabilities => const RouterCapabilities(supportsOptical: true);

  // ------------------------------------------------------------------ session

  @override
  Future<void> login() => _loginInFlight ??= _doLogin().whenComplete(() => _loginInFlight = null);

  Future<void> _doLogin() async {
    _loggedIn = false;
    await _http.cookies.deleteAll();
    // The login page sets this pre-auth cookie via JS; login.cgi rejects requests without it.
    await _http.cookies.saveFromResponse(_root, [Cookie('Cookie', 'body:Language:english:id=-1')..path = '/']);
    final token = await _randToken();
    final res = await _send('POST', HuaweiPaths.login, auth: false, form: {
      'UserName': profile.username,
      'PassWord': base64Encode(utf8.encode(_password)),
      'Language': 'english',
      'x.X_HW_Token': token,
    });
    final cookies = await _http.cookies.loadForRequest(_root);
    if (!cookies.any((c) => c.value.contains('sid='))) {
      final hint = HuaweiParser.loginFailureHint(res);
      throw RouterAuthException(hint ?? 'rejected');
    }
    _loggedIn = true;
  }

  Future<String> _randToken() async {
    final t = await _send('POST', HuaweiPaths.randCount, auth: false);
    if (t.isEmpty || t.contains('<') || t.length > 128) {
      throw const RouterException('GetRandCount.asp returned no token');
    }
    return t;
  }

  /// Page CSRF token, falling back to a fresh GetRandCount token.
  Future<String> _actionToken(String page) async =>
      HuaweiParser.extractPageToken(await _get(page)) ?? await _randToken();

  @override
  Future<void> logout() async {
    if (!_loggedIn) return;
    _loggedIn = false;
    try {
      final token = await _randToken();
      await _send('POST', HuaweiPaths.logout, auth: false, form: {'x.X_HW_Token': token});
    } on RouterException {
      // Best effort: the session expires on the router anyway.
    }
  }

  Future<String> _get(String path) => _send('GET', path);

  /// Sends a request and returns the cleaned body. When [auth] is true the
  /// session is (re)established transparently if the router answers with its
  /// login page.
  Future<String> _send(String method, String path, {Map<String, String>? form, bool auth = true}) async {
    if (auth && !_loggedIn) await login();
    var body = await _raw(method, path, form: form).then((r) => HuaweiParser.clean(r.data ?? ''));
    if (auth && HuaweiParser.looksLikeLoginPage(body)) {
      _loggedIn = false;
      await login();
      body = await _raw(method, path, form: form).then((r) => HuaweiParser.clean(r.data ?? ''));
      if (HuaweiParser.looksLikeLoginPage(body)) throw const RouterAuthException('session');
    }
    return body;
  }

  Future<Response<String>> _raw(String method, String path, {Map<String, String>? form}) async {
    try {
      final r = await _dio.request<String>(
        path,
        data: form,
        options: Options(
          method: method,
          contentType: form != null ? Headers.formUrlEncodedContentType : null,
          headers: {HttpHeaders.refererHeader: '${profile.baseUrl}/index.asp'},
        ),
      );
      if ((r.statusCode ?? 0) >= 400) throw RouterException('HTTP ${r.statusCode} $path');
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
  Future<DeviceInfo> getDeviceInfo() async => HuaweiParser.parseDeviceInfo(await _get(HuaweiPaths.deviceInfo));

  @override
  Future<OpticalInfo> getOpticalInfo() async => HuaweiParser.parseOptical(await _get(HuaweiPaths.optic));

  @override
  Future<List<ConnectedDevice>> getDevices() async {
    final lan = HuaweiParser.parseLanDevices(await _send('POST', HuaweiPaths.lanUsers, form: const {}));
    final wlanPage = await _get(HuaweiPaths.wlanInfo);
    var stations = HuaweiParser.parseWifiStations(wlanPage);
    if (stations.isEmpty) {
      try {
        stations = HuaweiParser.parseWifiStations(
          await _get(HuaweiPaths.wlanAssoc),
          extraDefs: HuaweiParser.parseFunctionDefs(wlanPage),
        );
      } on RouterException {
        // Older firmware has no separate association page; RSSI stays unknown.
      }
    }
    final byMac = {for (final s in stations) s.mac: s};
    return [
      for (final d in lan)
        if (byMac[d.mac] case final s?)
          // Port (SSIDn/LAN) and WifiWorkingModes RSSI from GetLanUserDevInfo win; wlaninfo only fills gaps.
          d.copyWith(
            kind: d.kind != ConnectionKind.unknown ? d.kind : s.kind,
            rssi: d.rssi ?? s.rssi,
            linkRateMbps: s.linkRateMbps,
          )
        else
          d,
    ];
  }

  @override
  Future<TrafficCounters> getTrafficCounters() async {
    final wan = HuaweiParser.parseByteCounters(await _get(HuaweiPaths.wanInfo));
    final c = wan ?? HuaweiParser.parseByteCounters(await _get(HuaweiPaths.ethInfo), lanSide: true);
    if (c == null) {
      throw const RouterUnsupportedException('No byte counters in waninfo.asp / ethinfo.asp');
    }
    return TrafficCounters(rxBytes: c.rx, txBytes: c.tx, at: DateTime.now());
  }

  @override
  Future<List<WlanConfig>> getWlanConfigs() async {
    final all = <String, WlanConfig>{};
    for (final band in const ['2G', '5G']) {
      for (final w in HuaweiParser.parseWlanConfigs(await _get('${HuaweiPaths.wlanBasic}?$band'))) {
        all.putIfAbsent(w.domain, () => w);
      }
    }
    return all.values.toList()..sort((a, b) => a.index.compareTo(b.index));
  }

  @override
  Future<void> updateWlan(WlanUpdate u) async {
    final err = u.validate();
    if (err != null) throw RouterException(err);
    final page = '${HuaweiPaths.wlanBasic}?${u.target.is5g ? '5G' : '2G'}';
    final token = await _actionToken(page);
    await _send('POST', HuaweiPaths.wlanSet(u.target.domain, withKey: u.password != null), form: {
      if (u.ssid != null) 'y.SSID': u.ssid!,
      if (u.hidden != null) 'y.SSIDAdvertisementEnabled': u.hidden! ? '0' : '1',
      if (u.password != null) 'k.PreSharedKey': u.password!,
      'x.X_HW_Token': token,
    });
    // Live verification: re-read instead of trusting the POST.
    final now = (await getWlanConfigs()).where((w) => w.domain == u.target.domain).toList();
    if (now.isEmpty ||
        (u.ssid != null && now.first.ssid != u.ssid) ||
        (u.hidden != null && now.first.hidden != u.hidden)) {
      throw const RouterException('err.not_applied');
    }
  }

  @override
  Future<MacFilterState> getMacFilter() async => HuaweiParser.parseMacFilter(await _get(HuaweiPaths.macFilter));

  @override
  Future<void> ensureBlacklistMode() async {
    final s = await getMacFilter();
    if (s.isBlacklist == false && s.enabled == true) throw const RouterException('err.whitelist_mode');
    if (s.enabled == true && s.isBlacklist == true) return;
    final token = await _actionToken(HuaweiPaths.macFilter);
    await _send('POST', HuaweiPaths.macFilterMode, form: {
      'x.MacFilterRight': '1',
      'x.MacFilterPolicy': '0',
      'x.X_HW_Token': token,
    });
    final after = await getMacFilter();
    if (after.enabled == false || after.isBlacklist == false) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> blockMac(String mac) async {
    final m = normalizeMac(mac);
    await ensureBlacklistMode();
    if ((await getMacFilter()).contains(m)) return;
    final token = await _actionToken(HuaweiPaths.macFilter);
    await _send('POST', HuaweiPaths.macFilterAdd, form: {'x.SourceMACAddress': m, 'x.X_HW_Token': token});
    if (!(await getMacFilter()).contains(m)) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> unblockMac(String mac) async {
    final m = normalizeMac(mac);
    final entries = (await getMacFilter()).entries.where((e) => e.mac == m).toList();
    if (entries.isEmpty) return;
    final token = await _actionToken(HuaweiPaths.macFilter);
    await _send('POST', HuaweiPaths.macFilterDel, form: {
      for (final e in entries) e.domain: '',
      'x.X_HW_Token': token,
    });
    if ((await getMacFilter()).contains(m)) throw const RouterException('err.not_applied');
  }

  @override
  Future<void> reboot() async {
    final token = await _actionToken(HuaweiPaths.reset);
    try {
      await _send('POST', HuaweiPaths.resetSet, form: {'x.X_HW_Token': token});
    } on RouterUnreachableException {
      // The router often drops the connection while going down: that is success.
    }
    _loggedIn = false;
  }

  @override
  Future<RawResponse> rawRequest(String path, {String method = 'GET', Map<String, String>? form}) async {
    if (!_loggedIn) await login();
    final sw = Stopwatch()..start();
    try {
      final r = await _dio.request<String>(
        path.startsWith('/') ? path : '/$path',
        data: form,
        options: Options(
          method: method,
          contentType: form != null ? Headers.formUrlEncodedContentType : null,
          headers: {HttpHeaders.refererHeader: '${profile.baseUrl}/index.asp'},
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
