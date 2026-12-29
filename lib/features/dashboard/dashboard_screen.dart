import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../app/home_shell.dart';
import '../../app/providers.dart';
import '../../core/connection/connection_controller.dart';
import '../../core/router/adapter_registry.dart';
import '../../core/router/huawei/dg8045_adapter.dart';
import '../../core/router/models.dart';
import '../../core/storage/device_repository.dart';
import '../../core/storage/repositories.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import '../gaming/gaming_mode_screen.dart';
import '../profiles/profiles_screen.dart';
import 'dashboard_controller.dart';
import 'quota_dialog.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _historyDays = 7;

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final dash = ref.watch(dashboardProvider);
    final quota = ref.watch(quotaConfigProvider).valueOrNull ?? const QuotaConfig();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: _ProfileChip(conn: conn),
        actions: [
          IconButton(
            tooltip: context.t('action.refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(dashboardProvider.notifier).refresh(),
          ),
          IconButton(
            tooltip: context.t('dash.reboot'),
            icon: const Icon(Icons.power_settings_new_rounded),
            color: conn.isOnline ? AppColors.red : null,
            onPressed: conn.isOnline ? () => _confirmReboot(context) : null,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(dashboardProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _LiveSpeedCard(dash: dash, isOnline: conn.isOnline),
            const SizedBox(height: 12),
            _QuotaCard(
              todayBytes: dash.todayBytes,
              cycleBytes: dash.cycleBytes,
              quota: quota,
              onEdit: () => showQuotaSettingsDialog(context, ref, quota),
            ),
            const SizedBox(height: 12),
            _SummaryRow(dash: dash, conn: conn),
            const SizedBox(height: 12),
            _GamingShortcutCard(),
            const SizedBox(height: 12),
            _UsageHistoryCard(
              dailyUsage: dash.dailyUsage,
              days: _historyDays,
              onDaysChanged: (d) => setState(() => _historyDays = d),
            ),
            if (dash.lastSync != null) ...[
              const SizedBox(height: 12),
              Text(
                context.t('offline.last_sync', {'time': DateFormat('HH:mm:ss').format(dash.lastSync!)}),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _confirmReboot(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('dash.reboot')),
        content: Text(ctx.t('dash.reboot_confirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.t('action.confirm')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(dashboardProvider.notifier).rebootRouter();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('dash.reboot_sent'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    }
  }
}

class _ProfileChip extends ConsumerWidget {
  const _ProfileChip({required this.conn});
  final RouterConnection conn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dotColor = switch (conn.status) {
      LinkStatus.online => AppColors.green,
      LinkStatus.connecting => AppColors.cyan,
      LinkStatus.offline || LinkStatus.authFailed => AppColors.red,
      LinkStatus.noProfiles => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openQuickSwitcher(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                conn.profile?.name ?? context.t('app.title'),
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickSwitcher(BuildContext context, WidgetRef ref) async {
    final profiles = await ref.read(profileRepoProvider).all();
    if (!context.mounted) return;
    if (profiles.length <= 1) {
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilesScreen()));
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      ctx.t('profiles.switch_title'),
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilesScreen()));
                    },
                    child: Text(ctx.t('profiles.manage')),
                  ),
                ],
              ),
            ),
            for (final p in profiles)
              ListTile(
                leading: Icon(
                  p.isVpn ? Icons.vpn_lock_outlined : Icons.router_outlined,
                  color: conn.profile?.id == p.id ? AppColors.cyan : null,
                ),
                title: Text(p.name),
                subtitle: Text(
                  '${AdapterRegistry.models[p.model]?.label ?? p.model} · ${p.baseUrl}',
                  textDirection: TextDirection.ltr,
                ),
                trailing: conn.profile?.id == p.id ? const Icon(Icons.check_circle, color: AppColors.green) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(connectionProvider.notifier).connect(onlyProfileId: p.id);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _GamingShortcutCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.cyan.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.cyan.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GamingModeScreen())),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.sports_esports_rounded, color: AppColors.cyan),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.t('gaming.title'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      context.t('gaming.card_subtitle'),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.cyan),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveSpeedCard extends StatelessWidget {
  const _LiveSpeedCard({required this.dash, required this.isOnline});
  final DashboardState dash;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final latest = dash.latestSpeed;
    final unit = context.t('dash.mbps');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.speed_rounded, color: theme.colorScheme.primary, size: 20),
                const SizedBox(width: 8),
                Text(context.t('dash.live_speed'), style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 12),
            if (latest == null)
              Text(
                isOnline ? context.t('dash.waiting_sample') : context.t('offline.readonly'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: _SpeedMetric(
                      icon: Icons.south_rounded,
                      color: AppColors.cyan,
                      label: context.t('dash.download'),
                      value: formatMbps(latest.rxMbps),
                      unit: unit,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SpeedMetric(
                      icon: Icons.north_rounded,
                      color: AppColors.green,
                      label: context.t('dash.upload'),
                      value: formatMbps(latest.txMbps),
                      unit: unit,
                    ),
                  ),
                ],
              ),
            if (dash.speedHistory.length >= 2) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 76,
                child: _SpeedSparkline(samples: dash.speedHistory),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SpeedMetric extends StatelessWidget {
  const _SpeedMetric({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.unit,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 4),
            Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: color),
            ),
            const SizedBox(width: 4),
            Text(unit, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ],
    );
  }
}

class _SpeedSparkline extends StatelessWidget {
  const _SpeedSparkline({required this.samples});
  final List<SpeedSample> samples;

  @override
  Widget build(BuildContext context) {
    final maxY = samples.fold<double>(1.0, (m, s) => math.max(m, math.max(s.rxMbps, s.txMbps))) * 1.15;
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY,
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: [for (var i = 0; i < samples.length; i++) FlSpot(i.toDouble(), samples[i].rxMbps)],
            isCurved: true,
            color: AppColors.cyan,
            barWidth: 2.2,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: AppColors.cyan.withValues(alpha: 0.12)),
          ),
          LineChartBarData(
            spots: [for (var i = 0; i < samples.length; i++) FlSpot(i.toDouble(), samples[i].txMbps)],
            isCurved: true,
            color: AppColors.green,
            barWidth: 1.8,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}

class _QuotaCard extends StatelessWidget {
  const _QuotaCard({
    required this.todayBytes,
    required this.cycleBytes,
    required this.quota,
    required this.onEdit,
  });

  final int todayBytes;
  final int cycleBytes;
  final QuotaConfig quota;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = quota.limitBytes > 0 ? (cycleBytes / quota.limitBytes).clamp(0.0, 1.0) : 0.0;
    final pct = (ratio * 100).round();
    final remaining = math.max(0, quota.limitBytes - cycleBytes);
    final barColor = pct >= quota.critPercent
        ? AppColors.red
        : (pct >= quota.warnPercent ? AppColors.amber : AppColors.cyan);
    final renewStr = DateFormat('d MMM').format(quota.nextRenewal(DateTime.now()));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t('dash.today_usage'),
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                      const SizedBox(height: 2),
                      Text(
                        formatBytes(todayBytes),
                        textDirection: TextDirection.ltr,
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: context.t('dash.quota_settings'),
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: onEdit,
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(child: Text(context.t('dash.quota_title'), style: theme.textTheme.titleSmall)),
                Text('$pct%', style: theme.textTheme.titleSmall?.copyWith(color: barColor, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 10,
                backgroundColor: theme.colorScheme.outlineVariant,
                color: barColor,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.t('dash.quota_used', {'used': formatBytes(cycleBytes), 'total': '${quota.limitGb}'}),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                Text(
                  context.t('dash.quota_remaining', {'rem': formatBytes(remaining)}),
                  style: theme.textTheme.bodySmall?.copyWith(color: barColor, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.t('dash.quota_renew', {'date': renewStr}),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryRow extends ConsumerWidget {
  const _SummaryRow({required this.dash, required this.conn});
  final DashboardState dash;
  final RouterConnection conn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDg = conn.profile?.model == HuaweiDG8045Adapter.modelId ||
        (conn.adapter != null && !conn.adapter!.routerCapabilities.supportsOptical);

    final IconData lineIcon;
    final Color lineColor;
    final String lineLabel;
    final String lineValue;
    final String? lineSub;

    if (isDg) {
      final dsl = dash.dsl;
      lineIcon = Icons.cable_rounded;
      lineLabel = context.t('dsl.summary_line');
      if (dsl != null && dsl.connected) {
        final (c, lbl) = gradeStyle(context, dsl.lineGrade);
        lineColor = c;
        lineValue = dsl.currentDownKbps == null ? lbl : '${(dsl.currentDownKbps! / 1000).toStringAsFixed(0)} Mbps';
        lineSub = lbl;
      } else {
        lineColor = AppColors.cyan;
        lineValue = 'AP Mode';
        lineSub = null;
      }
    } else {
      final rx = dash.optical?.rxDbm;
      final grade = dash.optical?.rxGrade ?? SignalGrade.unknown;
      final (gradeColor, gradeLabel) = gradeStyle(context, grade);
      lineIcon = Icons.sensors_rounded;
      lineColor = gradeColor;
      lineLabel = context.t('dash.summary_fiber');
      lineValue = rx == null ? gradeLabel : '${rx.toStringAsFixed(1)} dBm';
      lineSub = rx == null ? null : gradeLabel;
    }

    return Row(
      children: [
        Expanded(
          child: _SummaryTile(
            icon: lineIcon,
            color: lineColor,
            label: lineLabel,
            value: lineValue,
            sub: lineSub,
            onTap: () => ref.read(currentTabProvider.notifier).state = 2,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SummaryTile(
            icon: Icons.devices_rounded,
            color: AppColors.cyan,
            label: context.t('dash.summary_online'),
            value: dash.onlineDevices?.toString() ?? '—',
            onTap: () => ref.read(currentTabProvider.notifier).state = 1,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SummaryTile(
            icon: Icons.block_rounded,
            color: (dash.blockedDevices ?? 0) > 0 ? AppColors.red : Theme.of(context).colorScheme.onSurfaceVariant,
            label: context.t('dash.summary_blocked'),
            value: dash.blockedDevices?.toString() ?? '—',
            onTap: () => ref.read(currentTabProvider.notifier).state = 1,
          ),
        ),
      ],
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.sub,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 8),
              Text(
                value,
                textDirection: TextDirection.ltr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: color),
              ),
              if (sub != null)
                Text(sub!, style: theme.textTheme.labelSmall?.copyWith(color: color), maxLines: 1),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UsageHistoryCard extends StatelessWidget {
  const _UsageHistoryCard({
    required this.dailyUsage,
    required this.days,
    required this.onDaysChanged,
  });

  final List<DailyUsage> dailyUsage;
  final int days;
  final ValueChanged<int> onDaysChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final byDay = {for (final d in dailyUsage) DateFormat('yyyy-MM-dd').format(d.day): d.total};
    final series = [
      for (var i = days - 1; i >= 0; i--)
        (
          day: today.subtract(Duration(days: i)),
          bytes: byDay[DateFormat('yyyy-MM-dd').format(today.subtract(Duration(days: i)))] ?? 0,
        ),
    ];
    final hasAny = series.any((e) => e.bytes > 0);
    final maxGb = series.fold<double>(0.1, (m, e) => math.max(m, e.bytes / (1024 * 1024 * 1024))) * 1.2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(context.t('dash.history_title'), style: theme.textTheme.titleSmall)),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 11.5),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  segments: [
                    ButtonSegment(value: 7, label: Text(context.t('dash.days_7'))),
                    ButtonSegment(value: 30, label: Text(context.t('dash.days_30'))),
                    ButtonSegment(value: 60, label: Text(context.t('dash.days_60'))),
                  ],
                  selected: {days},
                  onSelectionChanged: (s) => onDaysChanged(s.first),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!hasAny)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  context.t('dash.no_usage_yet'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              )
            else
              SizedBox(
                height: 170,
                child: BarChart(
                  BarChartData(
                    maxY: maxGb,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) =>
                          FlLine(color: theme.colorScheme.outlineVariant, strokeWidth: 0.8),
                    ),
                    borderData: FlBorderData(show: false),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, _, rod, __) {
                          final item = series[group.x.toInt()];
                          return BarTooltipItem(
                            '${DateFormat('d MMM').format(item.day)}\n${formatBytes(item.bytes)}',
                            const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          );
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 38,
                          getTitlesWidget: (v, _) => Text(
                            v >= 1 ? '${v.toStringAsFixed(0)}G' : '${(v * 1024).toStringAsFixed(0)}M',
                            style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 22,
                          getTitlesWidget: (v, _) {
                            final i = v.toInt();
                            if (i < 0 || i >= series.length) return const SizedBox.shrink();
                            final step = days == 7 ? 1 : (days == 30 ? 6 : 12);
                            if (i % step != 0 && i != series.length - 1) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                DateFormat('d/M').format(series[i].day),
                                style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < series.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: series[i].bytes / (1024 * 1024 * 1024),
                              color: AppColors.cyan,
                              width: days == 7 ? 16 : (days == 30 ? 6 : 3.2),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
