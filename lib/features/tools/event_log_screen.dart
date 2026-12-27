import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../app/providers.dart';
import '../../core/storage/repositories.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class EventLogScreen extends ConsumerStatefulWidget {
  const EventLogScreen({super.key});

  @override
  ConsumerState<EventLogScreen> createState() => _EventLogScreenState();
}

class _EventLogScreenState extends ConsumerState<EventLogScreen> {
  EventType? _filter;
  late Future<List<AppEvent>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<AppEvent>> _load() => ref.read(eventRepoProvider).recent(type: _filter);

  void _reload() => setState(() => _future = _load());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('tools.event_log')),
        actions: [
          IconButton(
            tooltip: context.t('events.clear'),
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _confirmClear,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Row(
              children: [
                FilterChip(
                  showCheckmark: false,
                  selected: _filter == null,
                  label: Text(context.t('dev.filter_all')),
                  onSelected: (_) {
                    _filter = null;
                    _reload();
                  },
                ),
                for (final t in const [
                  EventType.block,
                  EventType.unblock,
                  EventType.timedBlock,
                  EventType.schedule,
                  EventType.newDevice,
                  EventType.reboot,
                  EventType.quotaAlert,
                  EventType.wlanChange,
                ]) ...[
                  const SizedBox(width: 6),
                  FilterChip(
                    showCheckmark: false,
                    selected: _filter == t,
                    label: Text(t.name),
                    onSelected: (_) {
                      _filter = t;
                      _reload();
                    },
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<AppEvent>>(
              future: _future,
              builder: (ctx, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final items = snap.data!;
                if (items.isEmpty) {
                  return Center(
                    child: Text(
                      context.t('events.empty'),
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => _reload(),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final e = items[i];
                      final (icon, color) = _style(e.type);
                      return Card(
                        child: ListTile(
                          leading: Icon(icon, color: color),
                          title: Text(e.message, style: theme.textTheme.bodyMedium),
                          subtitle: Text(
                            DateFormat('yyyy-MM-dd HH:mm:ss').format(e.at),
                            textDirection: TextDirection.ltr,
                            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('events.clear')),
        content: Text(ctx.t('events.clear_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.t('action.delete')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(eventRepoProvider).clearAll();
      _reload();
    }
  }

  (IconData, Color) _style(EventType t) => switch (t) {
        EventType.block => (Icons.block_rounded, AppColors.red),
        EventType.unblock => (Icons.check_circle_outline, AppColors.green),
        EventType.timedBlock => (Icons.timer_outlined, AppColors.amber),
        EventType.schedule => (Icons.schedule_rounded, AppColors.cyan),
        EventType.newDevice => (Icons.devices_outlined, AppColors.amber),
        EventType.reboot => (Icons.power_settings_new_rounded, AppColors.red),
        EventType.quotaAlert => (Icons.data_usage_rounded, AppColors.amber),
        EventType.wlanChange => (Icons.wifi_protected_setup, AppColors.cyan),
        EventType.connection => (Icons.router_outlined, AppColors.cyan),
        EventType.error => (Icons.error_outline, AppColors.red),
      };
}
