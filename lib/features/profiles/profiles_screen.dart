import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/connection/connection_controller.dart';
import '../../core/router/models.dart';
import '../../core/router/router_adapter.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import 'profile_edit_screen.dart';

class ProfilesScreen extends ConsumerWidget {
  const ProfilesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final conn = ref.watch(connectionProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('profiles.title')),
        actions: [
          TextButton(
            onPressed: () async {
              final next = context.isArabic ? 'en' : 'ar';
              ref.read(localeProvider.notifier).state = Locale(next);
              await ref.read(kvProvider).set(KvKeys.locale, next);
            },
            child: Text(context.t('lang.switch')),
          ),
        ],
      ),
      floatingActionButton: (profiles.valueOrNull?.isNotEmpty ?? false)
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(context, ref),
              icon: const Icon(Icons.add),
              label: Text(context.t('profiles.add')),
            )
          : null,
      body: profiles.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(context.describeError(e))),
        data: (list) => list.isEmpty
            ? _EmptyState(onAdd: () => _openEditor(context, ref))
            : RefreshIndicator(
                onRefresh: () => ref.read(connectionProvider.notifier).connect(),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    _StatusCard(conn: conn),
                    const SizedBox(height: 12),
                    _AutoSwitchTile(),
                    const SizedBox(height: 12),
                    for (final p in list) ...[
                      _ProfileTile(
                        profile: p,
                        active: conn.profile?.id == p.id,
                        status: conn.profile?.id == p.id ? conn.status : null,
                        onConnect: () => ref.read(connectionProvider.notifier).connect(onlyProfileId: p.id),
                        onEdit: () => _openEditor(context, ref, existing: p),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, WidgetRef ref, {RouterProfile? existing}) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileEditScreen(existing: existing)));
    ref.invalidate(profilesProvider);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.router_outlined, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(context.t('profiles.empty_title'), style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              context.t('profiles.empty_body'),
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(context.t('profiles.add'))),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.conn});
  final RouterConnection conn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final (color, label, icon) = switch (conn.status) {
      LinkStatus.online => (AppColors.green, context.t('status.online'), Icons.check_circle),
      LinkStatus.connecting => (theme.colorScheme.primary, context.t('status.connecting'), Icons.sync),
      LinkStatus.authFailed => (AppColors.red, context.t('status.auth_failed'), Icons.lock_outline),
      LinkStatus.offline => (AppColors.red, context.t('status.offline'), Icons.cloud_off),
      LinkStatus.noProfiles => (theme.colorScheme.onSurfaceVariant, context.t('status.no_profiles'), Icons.info_outline),
    };
    final info = conn.isOnline ? ref.watch(deviceInfoProvider) : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: theme.textTheme.titleMedium?.copyWith(color: color))),
              if (conn.status == LinkStatus.connecting)
                const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else if (!conn.isOnline)
                TextButton(
                  onPressed: () => ref.read(connectionProvider.notifier).connect(),
                  child: Text(context.t('action.retry')),
                ),
            ]),
            if (conn.profile != null) ...[
              const SizedBox(height: 4),
              Text('${conn.profile!.name} · ${conn.profile!.baseUrl}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
            if (conn.error != null && !conn.isOnline) ...[
              const SizedBox(height: 8),
              Text(context.describeError(_asError(conn)), style: theme.textTheme.bodySmall?.copyWith(color: AppColors.red)),
            ],
            if (info != null) ...[
              const Divider(height: 24),
              info.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(context.describeError(e), style: const TextStyle(color: AppColors.red)),
                data: (d) => d == null
                    ? const SizedBox.shrink()
                    : Column(children: [
                        _kv(context, context.t('profiles.router'), d.model),
                        _kv(context, context.t('profiles.firmware'), d.softwareVersion),
                        _kv(context, context.t('profiles.serial'), d.serial),
                      ]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Object _asError(RouterConnection c) {
    final msg = c.error ?? '';
    if (c.status == LinkStatus.authFailed) return RouterAuthException(msg);
    if (msg == 'err.unreachable') return const RouterUnreachableException('err.unreachable');
    return RouterException(msg);
  }

  Widget _kv(BuildContext context, String k, String? v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))),
          Text(v ?? '—', textDirection: TextDirection.ltr),
        ]),
      );
}

class _AutoSwitchTile extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(autoSwitchProvider).valueOrNull ?? true;
    return Card(
      child: SwitchListTile(
        value: on,
        title: Text(context.t('profiles.auto_switch')),
        subtitle: Text(context.t('profiles.auto_switch_hint')),
        onChanged: (v) async {
          await ref.read(connectionProvider.notifier).setAutoSwitch(v);
          ref.invalidate(autoSwitchProvider);
        },
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.profile,
    required this.active,
    required this.status,
    required this.onConnect,
    required this.onEdit,
  });

  final RouterProfile profile;
  final bool active;
  final LinkStatus? status;
  final VoidCallback onConnect;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        leading: Icon(profile.isVpn ? Icons.vpn_lock_outlined : Icons.lan_outlined,
            color: active ? theme.colorScheme.primary : null),
        title: Text(profile.name),
        subtitle: Text(profile.baseUrl, textDirection: TextDirection.ltr, textAlign: TextAlign.start),
        onTap: onConnect,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (active && status == LinkStatus.online)
            Chip(
              label: Text(context.t('profiles.active')),
              visualDensity: VisualDensity.compact,
              side: BorderSide.none,
              backgroundColor: AppColors.green.withValues(alpha: 0.15),
              labelStyle: const TextStyle(color: AppColors.green),
            ),
          IconButton(tooltip: context.t('action.edit'), icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
        ]),
      ),
    );
  }
}
