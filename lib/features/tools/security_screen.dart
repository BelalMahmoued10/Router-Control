import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/security/app_lock.dart';
import '../../core/services/notification_service.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class SecurityScreen extends ConsumerWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cfg = ref.watch(appLockProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.t('tools.security'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint),
                  title: Text(context.t('sec.biometric_title')),
                  subtitle: Text(context.t('sec.biometric_hint')),
                  value: cfg.enabled,
                  onChanged: (v) => _toggleLock(context, ref, v),
                ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t('sec.grace_title'), style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: 4),
                      Text(
                        context.t('sec.grace_hint'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<int>(
                          segments: [
                            ButtonSegment(value: 0, label: Text(context.t('sec.grace_0'))),
                            ButtonSegment(value: 30, label: Text(context.t('sec.grace_30'))),
                            ButtonSegment(value: 60, label: Text(context.t('sec.grace_60'))),
                          ],
                          selected: {cfg.graceSeconds},
                          onSelectionChanged: cfg.enabled
                              ? (s) => ref.read(appLockProvider.notifier).setGraceSeconds(s.first)
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active_outlined, color: AppColors.cyan),
              title: Text(context.t('sec.notif_perm')),
              subtitle: Text(context.t('sec.notif_hint')),
              trailing: TextButton(
                onPressed: () async {
                  final ok = await NotificationService.requestPermission();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(context.t(ok ? 'sec.notif_ok' : 'sec.notif_denied'))),
                    );
                  }
                },
                child: Text(context.t('walk.grant')),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.enhanced_encryption_outlined, color: AppColors.green),
              title: Text(context.t('sec.keystore_title')),
              subtitle: Text(context.t('sec.keystore_body')),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleLock(BuildContext context, WidgetRef ref, bool enable) async {
    final ctrl = ref.read(appLockProvider.notifier);
    if (enable) {
      final supported = await ctrl.isDeviceSupported();
      if (!supported) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('sec.not_supported'))));
        }
        return;
      }
      if (!context.mounted) return;
      final ok = await ctrl.authenticate(context.t('lock.reason'));
      if (!ok) return;
    }
    await ctrl.setEnabled(enable);
  }
}
