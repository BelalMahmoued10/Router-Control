import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/storage/device_repository.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import 'device_detail_sheet.dart';
import 'devices_controller.dart';

enum _DeviceFilter { all, online, blocked, unknown }

class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});

  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  final _search = TextEditingController();
  _DeviceFilter _filter = _DeviceFilter.all;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // 1-second UI tick so active timed-block countdowns stay live.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final hasTimed = ref.read(devicesProvider).devices.any((d) => d.timedBlock != null);
      if (hasTimed && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(devicesProvider);
    final isOnline = ref.watch(connectionProvider.select((c) => c.isOnline));
    final q = _search.text.trim().toLowerCase();

    final filtered = state.devices.where((d) {
      final matchFilter = switch (_filter) {
        _DeviceFilter.all => true,
        _DeviceFilter.online => d.online,
        _DeviceFilter.blocked => d.blocked,
        _DeviceFilter.unknown => !d.known,
      };
      if (!matchFilter) return false;
      if (q.isEmpty) return true;
      return d.displayName.toLowerCase().contains(q) ||
          (d.ip?.toLowerCase().contains(q) ?? false) ||
          d.mac.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('${context.t('dev.title')} (${state.devices.where((d) => d.online).length})'),
        actions: [
          IconButton(
            tooltip: context.t('action.refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(devicesProvider.notifier).refresh(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: context.t('dev.search'),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _chip(_DeviceFilter.all, context.t('dev.filter_all'), state.devices.length),
                const SizedBox(width: 8),
                _chip(_DeviceFilter.online, context.t('dev.filter_online'),
                    state.devices.where((d) => d.online).length),
                const SizedBox(width: 8),
                _chip(_DeviceFilter.blocked, context.t('dev.filter_blocked'),
                    state.devices.where((d) => d.blocked).length),
                const SizedBox(width: 8),
                _chip(_DeviceFilter.unknown, context.t('dev.filter_unknown'),
                    state.devices.where((d) => !d.known).length),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => ref.read(devicesProvider.notifier).refresh(),
              child: state.loading && state.devices.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            Center(
                              child: Text(
                                context.t('dev.empty'),
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (ctx, i) => _DeviceCard(
                            device: filtered[i],
                            isRouterOnline: isOnline,
                            busy: state.busyMacs.contains(filtered[i].mac),
                            onToggleBlock: () => _toggleBlock(filtered[i]),
                            onOpenDetails: () => showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (_) => DeviceDetailSheet(mac: filtered[i].mac),
                            ),
                          ),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(_DeviceFilter f, String label, int count) {
    final selected = _filter == f;
    return FilterChip(
      selected: selected,
      label: Text('$label ($count)'),
      onSelected: (_) => setState(() => _filter = f),
      showCheckmark: false,
    );
  }

  Future<void> _toggleBlock(ManagedDevice d) async {
    if (d.isSelf) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('dev.protected_msg'))));
      return;
    }
    try {
      await ref.read(devicesProvider.notifier).setBlocked(d.mac, block: !d.blocked);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t(d.blocked ? 'dev.unblocked_ok' : 'dev.blocked_ok'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    }
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.isRouterOnline,
    required this.busy,
    required this.onToggleBlock,
    required this.onOpenDetails,
  });

  final ManagedDevice device;
  final bool isRouterOnline;
  final bool busy;
  final VoidCallback onToggleBlock;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rem = device.timedBlock?.remainingAt(DateTime.now());

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpenDetails,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Stack(
                    children: [
                      CircleAvatar(
                        backgroundColor: (device.blocked
                                ? AppColors.red
                                : (device.online ? AppColors.cyan : theme.colorScheme.onSurfaceVariant))
                            .withValues(alpha: 0.14),
                        child: Icon(
                          deviceTypeIcon(device.type),
                          color: device.blocked
                              ? AppColors.red
                              : (device.online ? AppColors.cyan : theme.colorScheme.onSurfaceVariant),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: device.online ? AppColors.green : theme.colorScheme.onSurfaceVariant,
                            shape: BoxShape.circle,
                            border: Border.all(color: theme.cardColor, width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                device.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (device.isSelf) ...[
                              const SizedBox(width: 6),
                              _Pill(text: context.t('dev.this_phone'), color: AppColors.green),
                            ] else if (!device.known) ...[
                              const SizedBox(width: 6),
                              _Pill(text: context.t('dev.new_badge'), color: AppColors.amber),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${device.ip ?? '—'} · ${device.mac}',
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (device.isSelf)
                    const Icon(Icons.verified_user_outlined, color: AppColors.green)
                  else if (busy)
                    const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  else
                    FilledButton.tonal(
                      onPressed: isRouterOnline ? onToggleBlock : null,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        backgroundColor: device.blocked
                            ? AppColors.green.withValues(alpha: 0.16)
                            : AppColors.red.withValues(alpha: 0.16),
                        foregroundColor: device.blocked ? AppColors.green : AppColors.red,
                      ),
                      child: Text(context.t(device.blocked ? 'dev.unblock' : 'dev.block'),
                          style: const TextStyle(fontSize: 12.5)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _MetaChip(icon: _kindIcon(device.kind), label: _kindLabel(device.kind)),
                  if (device.rssi != null)
                    _MetaChip(
                      icon: Icons.signal_cellular_alt_rounded,
                      label: '${device.rssi} dBm',
                      color: device.rssi! >= -60
                          ? AppColors.green
                          : (device.rssi! >= -72 ? AppColors.amber : AppColors.red),
                    ),
                  if (device.linkRateMbps != null)
                    _MetaChip(icon: Icons.speed_rounded, label: '${device.linkRateMbps} Mbps'),
                  if (rem != null && rem > Duration.zero)
                    _MetaChip(
                      icon: Icons.timer_outlined,
                      label: context.t('dev.timed_active', {'rem': formatCountdown(rem)}),
                      color: AppColors.amber,
                    ),
                  if (device.schedules.any((s) => s.enabled))
                    _MetaChip(
                      icon: Icons.schedule_rounded,
                      label: '${device.schedules.where((s) => s.enabled).length}',
                      color: AppColors.cyan,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _kindIcon(ConnectionKind k) => switch (k) {
        ConnectionKind.wifi24 || ConnectionKind.wifi5 => Icons.wifi_rounded,
        ConnectionKind.lan => Icons.settings_ethernet_rounded,
        ConnectionKind.unknown => Icons.device_hub_rounded,
      };

  static String _kindLabel(ConnectionKind k) => switch (k) {
        ConnectionKind.wifi24 => '2.4 GHz',
        ConnectionKind.wifi5 => '5 GHz',
        ConnectionKind.lan => 'LAN',
        ConnectionKind.unknown => '—',
      };
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w600)),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label, this.color});
  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: c),
        const SizedBox(width: 4),
        Text(label, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, color: c)),
      ],
    );
  }
}

IconData deviceTypeIcon(DeviceType t) => switch (t) {
      DeviceType.phone => Icons.smartphone_rounded,
      DeviceType.laptop => Icons.laptop_mac_rounded,
      DeviceType.tv => Icons.tv_rounded,
      DeviceType.console => Icons.sports_esports_rounded,
      DeviceType.tablet => Icons.tablet_android_rounded,
      DeviceType.other => Icons.devices_other_rounded,
    };
