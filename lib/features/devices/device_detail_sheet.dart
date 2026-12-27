import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/storage/device_repository.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import 'devices_controller.dart';
import 'devices_screen.dart';

class DeviceDetailSheet extends ConsumerStatefulWidget {
  const DeviceDetailSheet({super.key, required this.mac});
  final String mac;

  @override
  ConsumerState<DeviceDetailSheet> createState() => _DeviceDetailSheetState();
}

class _DeviceDetailSheetState extends ConsumerState<DeviceDetailSheet> {
  late final TextEditingController _name;
  late DeviceType _type;
  int _hours = 1;
  int _minutes = 0;

  @override
  void initState() {
    super.initState();
    final matches = ref.read(devicesProvider).devices.where((x) => x.mac == widget.mac).toList();
    final d = matches.isEmpty ? null : matches.first;
    _name = TextEditingController(text: d?.customName ?? '');
    _type = d?.type ?? DeviceType.other;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(devicesProvider);
    final matches = state.devices.where((x) => x.mac == widget.mac).toList();
    if (matches.isEmpty) return const SizedBox.shrink();
    final device = matches.first;
    final isOnline = ref.watch(connectionProvider.select((c) => c.isOnline));
    final theme = Theme.of(context);
    final rem = device.timedBlock?.remainingAt(DateTime.now());

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(ctx).viewInsets.bottom + 24),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(deviceTypeIcon(device.type), color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(device.displayName, style: theme.textTheme.titleMedium),
                    Text(
                      '${device.ip ?? '—'} · ${device.mac}',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: InputDecoration(
              labelText: context.t('dev.custom_name'),
              hintText: context.t('dev.custom_name_hint'),
              prefixIcon: const Icon(Icons.edit_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Text(context.t('dev.device_type'),
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in DeviceType.values)
                ChoiceChip(
                  selected: _type == t,
                  avatar: Icon(deviceTypeIcon(t), size: 16),
                  label: Text(context.t('dev.type_${t.name}')),
                  onSelected: (_) => setState(() => _type = t),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () async {
              await ref.read(devicesProvider.notifier).saveDeviceDetails(
                    device.mac,
                    customName: _name.text,
                    type: _type,
                  );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('dev.saved_ok'))));
              }
            },
            child: Text(context.t('action.save')),
          ),
          const Divider(height: 28),
          if (device.isSelf)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.green.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.green.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined, color: AppColors.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(context.t('dev.protected_msg'), style: const TextStyle(color: AppColors.green)),
                  ),
                ],
              ),
            )
          else ...[
            // Timed block
            SectionHeader(title: context.t('dev.timed_block')),
            const SizedBox(height: 8),
            if (rem != null && rem > Duration.zero)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.timer_outlined, color: AppColors.amber),
                  title: Text(context.t('dev.timed_active', {'rem': formatCountdown(rem)})),
                  trailing: TextButton(
                    onPressed: isOnline ? () => _unblock(device.mac) : null,
                    child: Text(context.t('dev.cancel_timed')),
                  ),
                ),
              )
            else
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              value: _hours,
                              decoration: InputDecoration(labelText: context.t('dev.hours'), isDense: true),
                              items: [for (var h = 0; h <= 12; h++) DropdownMenuItem(value: h, child: Text('$h'))],
                              onChanged: (v) => setState(() => _hours = v ?? 1),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              value: _minutes,
                              decoration: InputDecoration(labelText: context.t('dev.minutes'), isDense: true),
                              items: [for (final m in const [0, 15, 30, 45]) DropdownMenuItem(value: m, child: Text('$m'))],
                              onChanged: (v) => setState(() => _minutes = v ?? 0),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.pause_circle_outline),
                          label: Text(context.t('dev.start_timed')),
                          onPressed: (!isOnline || (_hours == 0 && _minutes == 0))
                              ? null
                              : () => _startTimed(device.mac, Duration(hours: _hours, minutes: _minutes)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            // Daily schedules
            SectionHeader(
              title: context.t('dev.schedules'),
              trailing: TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: Text(context.t('dev.schedule_add')),
                onPressed: () => _addScheduleDialog(device.mac),
              ),
            ),
            const SizedBox(height: 6),
            if (device.schedules.isEmpty)
              Text(
                context.t('dev.schedule_empty'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else
              for (final s in device.schedules) ...[
                Card(
                  child: ListTile(
                    title: Text('${formatMinutes(s.startMin)} → ${formatMinutes(s.endMin)}',
                        textDirection: TextDirection.ltr),
                    subtitle: Text(_daysSummary(context, s.days)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: s.enabled,
                          onChanged: (v) => ref.read(devicesProvider.notifier).saveSchedule(
                                BlockSchedule(
                                  id: s.id,
                                  mac: s.mac,
                                  days: s.days,
                                  startMin: s.startMin,
                                  endMin: s.endMin,
                                  enabled: v,
                                ),
                              ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: AppColors.red),
                          onPressed: () => ref.read(devicesProvider.notifier).deleteSchedule(s.id!, s.mac),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
          ],
        ],
      ),
    );
  }

  Future<void> _unblock(String mac) async {
    try {
      await ref.read(devicesProvider.notifier).setBlocked(mac, block: false);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
    }
  }

  Future<void> _startTimed(String mac, Duration d) async {
    try {
      await ref.read(devicesProvider.notifier).startTimedBlock(mac, d);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('dev.blocked_ok'))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
    }
  }

  Future<void> _addScheduleDialog(String mac) async {
    var start = const TimeOfDay(hour: 23, minute: 0);
    var end = const TimeOfDay(hour: 7, minute: 0);
    var daysMask = 0x7F; // Every day

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ctx.t('dev.schedule_add')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showTimePicker(context: ctx, initialTime: start);
                        if (picked != null) setLocal(() => start = picked);
                      },
                      child: Text('${ctx.t('dev.schedule_from')}: ${formatMinutes(start.hour * 60 + start.minute)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final picked = await showTimePicker(context: ctx, initialTime: end);
                        if (picked != null) setLocal(() => end = picked);
                      },
                      child: Text('${ctx.t('dev.schedule_to')}: ${formatMinutes(end.hour * 60 + end.minute)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(ctx.t('dev.schedule_days'), style: Theme.of(ctx).textTheme.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < 7; i++)
                    FilterChip(
                      showCheckmark: false,
                      selected: (daysMask & (1 << i)) != 0,
                      label: Text(ctx.t(_dayKeys[i])),
                      onSelected: (sel) => setLocal(() {
                        daysMask = sel ? (daysMask | (1 << i)) : (daysMask & ~(1 << i));
                      }),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
            FilledButton(
              onPressed: daysMask == 0
                  ? null
                  : () async {
                      await ref.read(devicesProvider.notifier).saveSchedule(BlockSchedule(
                            mac: mac,
                            days: daysMask,
                            startMin: start.hour * 60 + start.minute,
                            endMin: end.hour * 60 + end.minute,
                          ));
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
              child: Text(ctx.t('action.save')),
            ),
          ],
        ),
      ),
    );
  }

  static const _dayKeys = [
    'dev.day_mon',
    'dev.day_tue',
    'dev.day_wed',
    'dev.day_thu',
    'dev.day_fri',
    'dev.day_sat',
    'dev.day_sun',
  ];

  String _daysSummary(BuildContext context, int mask) =>
      [for (var i = 0; i < 7; i++) if ((mask & (1 << i)) != 0) context.t(_dayKeys[i])].join(' · ');
}
