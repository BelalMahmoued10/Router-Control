import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../app/providers.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class AppLockConfig {
  const AppLockConfig({this.enabled = false, this.graceSeconds = 30});
  final bool enabled;
  final int graceSeconds;

  AppLockConfig copyWith({bool? enabled, int? graceSeconds}) =>
      AppLockConfig(enabled: enabled ?? this.enabled, graceSeconds: graceSeconds ?? this.graceSeconds);
}

final appLockProvider = StateNotifierProvider<AppLockController, AppLockConfig>((ref) => AppLockController(ref));

class AppLockController extends StateNotifier<AppLockConfig> {
  AppLockController(this._ref) : super(const AppLockConfig()) {
    _load();
  }

  final Ref _ref;
  static final _auth = LocalAuthentication();

  Future<void> _load() async {
    final kv = _ref.read(kvProvider);
    final enabled = await kv.get('lock.enabled') == '1';
    final grace = int.tryParse(await kv.get('lock.grace_sec') ?? '') ?? 30;
    state = AppLockConfig(enabled: enabled, graceSeconds: grace);
  }

  Future<bool> isDeviceSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool on) async {
    await _ref.read(kvProvider).set('lock.enabled', on ? '1' : '0');
    state = state.copyWith(enabled: on);
  }

  Future<void> setGraceSeconds(int seconds) async {
    await _ref.read(kvProvider).set('lock.grace_sec', '$seconds');
    state = state.copyWith(graceSeconds: seconds);
  }
}

/// Wraps the app root and locks it when returning from background past the grace period.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child, required this.initialLocked});
  final Widget child;
  final bool initialLocked;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  late bool _locked;
  bool _authenticating = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    _locked = widget.initialLocked;
    WidgetsBinding.instance.addObserver(this);
    if (_locked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _promptUnlock());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final cfg = ref.read(appLockProvider);
    if (!cfg.enabled) {
      _pausedAt = null;
      if (_locked) setState(() => _locked = false);
      return;
    }
    if (state == AppLifecycleState.paused) {
      if (!_authenticating) _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _pausedAt != null) {
      final away = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      if (away.inSeconds >= cfg.graceSeconds && !_locked) {
        setState(() => _locked = true);
        _promptUnlock();
      }
    }
  }

  Future<void> _promptUnlock() async {
    if (_authenticating || !mounted) return;
    _authenticating = true;
    try {
      final ok = await ref.read(appLockProvider.notifier).authenticate(context.t('lock.reason'));
      if (ok && mounted) setState(() => _locked = false);
    } finally {
      _authenticating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(appLockProvider);
    if (!cfg.enabled || !_locked) return widget.child;

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: Material(
            color: AppColors.bg,
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.fingerprint, size: 56, color: AppColors.cyan),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        context.t('lock.title'),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: AppColors.text),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        context.t('lock.subtitle'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.muted),
                      ),
                      const SizedBox(height: 28),
                      FilledButton.icon(
                        onPressed: _promptUnlock,
                        icon: const Icon(Icons.lock_open_rounded),
                        label: Text(context.t('lock.unlock')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
