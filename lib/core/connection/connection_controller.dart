import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../net/router_http.dart';
import '../router/adapter_registry.dart';
import '../router/models.dart';
import '../router/router_adapter.dart';

enum LinkStatus { connecting, online, offline, authFailed, noProfiles }

class RouterConnection {
  const RouterConnection({required this.status, this.profile, this.adapter, this.error});

  final LinkStatus status;
  final RouterProfile? profile;

  /// Non-null only while [status] is online.
  final RouterAdapter? adapter;
  final String? error;

  bool get isOnline => status == LinkStatus.online && adapter != null;
}

/// Owns the single live router session. Tries the active profile first, then
/// (when auto-switch is on) every other profile by priority, e.g. LAN -> Tailscale.
class ConnectionController extends Notifier<RouterConnection> {
  RouterAdapter? _adapter;
  int _generation = 0;

  @override
  RouterConnection build() {
    ref.onDispose(() => _drop(_adapter));
    Future.microtask(connect);
    return const RouterConnection(status: LinkStatus.connecting);
  }

  /// [onlyProfileId] forces a manual switch to one profile (no failover).
  Future<void> connect({int? onlyProfileId}) async {
    final gen = ++_generation;
    final kv = ref.read(kvProvider);
    final profiles = await ref.read(profileRepoProvider).all();
    if (gen != _generation) return;
    if (profiles.isEmpty) {
      _replaceAdapter(null);
      state = const RouterConnection(status: LinkStatus.noProfiles);
      return;
    }

    final activeId = int.tryParse(await kv.get(KvKeys.activeProfile) ?? '');
    final auto = await kv.get(KvKeys.autoSwitch) != '0';
    final List<RouterProfile> order;
    if (onlyProfileId != null) {
      order = profiles.where((p) => p.id == onlyProfileId).toList();
    } else {
      final ordered = [
        ...profiles.where((p) => p.id == activeId),
        ...profiles.where((p) => p.id != activeId),
      ];
      order = auto ? ordered : ordered.take(1).toList();
    }
    if (order.isEmpty) return;
    if (gen != _generation) return;
    state = RouterConnection(status: LinkStatus.connecting, profile: order.first);

    String? lastError;
    var authFailed = false;
    for (final p in order) {
      if (!await RouterHttp.probe(p)) {
        lastError = 'err.unreachable';
        continue;
      }
      final pwd = await ref.read(secureStoreProvider).readPassword(p.id!);
      if (pwd == null) {
        authFailed = true;
        lastError = 'err.no_password';
        continue;
      }
      final adapter = AdapterRegistry.create(p, pwd);
      try {
        await adapter.login();
      } on RouterAuthException catch (e) {
        authFailed = true;
        lastError = e.message;
        adapter.dispose();
        continue;
      } on RouterException catch (e) {
        lastError = e.message;
        adapter.dispose();
        continue;
      }
      if (gen != _generation) {
        _drop(adapter);
        return;
      }
      _replaceAdapter(adapter);
      await kv.set(KvKeys.activeProfile, '${p.id}');
      state = RouterConnection(status: LinkStatus.online, profile: p, adapter: adapter);
      return;
    }

    if (gen != _generation) return;
    _replaceAdapter(null);
    state = RouterConnection(
      status: authFailed ? LinkStatus.authFailed : LinkStatus.offline,
      profile: order.first,
      error: lastError,
    );
  }

  /// Logs out so another client (profile test, browser) can take the single admin session.
  Future<void> release() async {
    _generation++;
    final a = _adapter;
    _adapter = null;
    state = RouterConnection(status: LinkStatus.offline, profile: state.profile);
    if (a != null) {
      await a.logout();
      a.dispose();
    }
  }

  Future<void> setAutoSwitch(bool on) => ref.read(kvProvider).set(KvKeys.autoSwitch, on ? '1' : '0');

  void _replaceAdapter(RouterAdapter? next) {
    final old = _adapter;
    _adapter = next;
    if (!identical(old, next)) _drop(old);
  }

  void _drop(RouterAdapter? a) {
    if (a == null) return;
    unawaited(a.logout().whenComplete(a.dispose));
  }
}

/// Probes, logs in and reads device info with a throw-away session.
Future<DeviceInfo> testRouterProfile(RouterProfile profile, String password) async {
  if (!await RouterHttp.probe(profile)) throw const RouterUnreachableException('err.unreachable');
  final adapter = AdapterRegistry.create(profile, password);
  try {
    await adapter.login();
    return await adapter.getDeviceInfo();
  } finally {
    await adapter.logout();
    adapter.dispose();
  }
}
