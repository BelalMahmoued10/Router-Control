import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../router/models.dart';

/// HTTP session bound to a single router profile.
class RouterHttp {
  RouterHttp._(this.dio, this.cookies);

  final Dio dio;
  final CookieJar cookies;

  factory RouterHttp.forProfile(RouterProfile profile) {
    final trustedHost = profile.host.toLowerCase();
    final dio = Dio(BaseOptions(
      baseUrl: profile.baseUrl,
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 10),
      responseType: ResponseType.plain,
      followRedirects: false,
      validateStatus: (s) => s != null && s < 500,
      headers: {
        HttpHeaders.userAgentHeader:
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
        HttpHeaders.acceptHeader: 'text/html,application/xhtml+xml,*/*;q=0.8',
      },
    ));
    dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () {
      final client = HttpClient()..idleTimeout = const Duration(seconds: 15);
      // Self-signed certs are accepted ONLY for the host saved in this profile.
      client.badCertificateCallback = (cert, host, port) => host.toLowerCase() == trustedHost;
      return client;
    });
    final jar = CookieJar();
    dio.interceptors.add(CookieManager(jar));
    return RouterHttp._(dio, jar);
  }

  /// Fast TCP reachability check, used for profile failover before logging in.
  static Future<bool> probe(RouterProfile profile, {Duration timeout = const Duration(seconds: 3)}) async {
    try {
      final s = await Socket.connect(profile.host, profile.port, timeout: timeout);
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}
