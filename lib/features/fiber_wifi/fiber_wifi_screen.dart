import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import 'fiber_wifi_controller.dart';

class FiberWifiScreen extends ConsumerWidget {
  const FiberWifiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fiberWifiProvider);
    final isOnline = ref.watch(connectionProvider.select((c) => c.isOnline));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('fiber.title')),
        actions: [
          IconButton(
            tooltip: context.t('action.refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(fiberWifiProvider.notifier).refresh(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(fiberWifiProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _OpticalCard(optical: state.optical),
            const SizedBox(height: 12),
            _SystemCard(info: state.deviceInfo),
            const SizedBox(height: 18),
            SectionHeader(title: context.t('fiber.wifi_title')),
            const SizedBox(height: 8),
            if (state.wlans.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    context.t('fiber.wifi_empty'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              for (final w in state.wlans) ...[
                _WlanCard(
                  wlan: w,
                  isOnline: isOnline,
                  saving: state.saving,
                  onEdit: () => _showEditWlanDialog(context, ref, w),
                  onQr: () => _showQrDialog(context, w),
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }

  Future<void> _showEditWlanDialog(BuildContext context, WidgetRef ref, WlanConfig w) async {
    final ssid = TextEditingController(text: w.ssid);
    final pwd = TextEditingController();
    var hidden = w.hidden;
    var obscure = true;
    String? error;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${ctx.t('fiber.edit_wifi')} (${w.is5g ? '5 GHz' : '2.4 GHz'})'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ssid,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: ctx.t('fiber.ssid')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pwd,
                  textDirection: TextDirection.ltr,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: ctx.t('fiber.wifi_password'),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setLocal(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: hidden,
                  title: Text(ctx.t('fiber.hide_ssid')),
                  onChanged: (v) => setLocal(() => hidden = v),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
            FilledButton(
              onPressed: () async {
                final update = WlanUpdate(
                  target: w,
                  ssid: ssid.text.trim(),
                  password: pwd.text.isEmpty ? null : pwd.text,
                  hidden: hidden,
                );
                final validation = update.validate();
                if (validation != null) {
                  setLocal(() => error = ctx.t(validation));
                  return;
                }
                try {
                  await ref.read(fiberWifiProvider.notifier).updateWlan(update);
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('fiber.wifi_saved'))));
                  }
                } catch (e) {
                  setLocal(() => error = ctx.describeError(e));
                }
              },
              child: Text(ctx.t('action.save')),
            ),
          ],
        ),
      ),
    );
    ssid.dispose();
    pwd.dispose();
  }

  Future<void> _showQrDialog(BuildContext context, WlanConfig w) async {
    var password = w.password;
    if (password == null) {
      final ctrl = TextEditingController();
      password = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.t('fiber.qr_title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(ctx.t('fiber.qr_password_prompt'), style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                textDirection: TextDirection.ltr,
                obscureText: true,
                decoration: InputDecoration(labelText: ctx.t('profile.password')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(ctx.t('fiber.qr_generate')),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (password == null || !context.mounted) return;
    }

    final payload = buildWifiQrPayload(ssid: w.ssid, password: password, hidden: w.hidden);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(w.ssid, textDirection: TextDirection.ltr, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: payload, version: QrVersions.auto, size: 220),
            ),
            const SizedBox(height: 12),
            Text(
              ctx.t('fiber.qr_scan_hint', {'ssid': w.ssid}),
              textAlign: TextAlign.center,
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.ok'))),
        ],
      ),
    );
  }
}

class _OpticalCard extends StatelessWidget {
  const _OpticalCard({required this.optical});
  final OpticalInfo? optical;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grade = optical?.rxGrade ?? SignalGrade.unknown;
    final (rxColor, _) = gradeStyle(context, grade);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sensors_rounded, color: rxColor),
                const SizedBox(width: 8),
                Expanded(child: Text(context.t('fiber.optical_title'), style: theme.textTheme.titleMedium)),
                GradeBadge(grade: grade),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _OpticStat(
                    label: context.t('fiber.rx'),
                    value: optical?.rxDbm == null ? '—' : '${optical!.rxDbm!.toStringAsFixed(2)} dBm',
                    color: rxColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _OpticStat(
                    label: context.t('fiber.tx'),
                    value: optical?.txDbm == null ? '—' : '${optical!.txDbm!.toStringAsFixed(2)} dBm',
                    color: AppColors.cyan,
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: _MiniStat(
                    label: context.t('fiber.temp'),
                    value: optical?.temperatureC == null ? '—' : '${optical!.temperatureC!.toStringAsFixed(1)} °C',
                  ),
                ),
                Expanded(
                  child: _MiniStat(
                    label: context.t('fiber.volt'),
                    value: optical?.voltageV == null ? '—' : '${optical!.voltageV!.toStringAsFixed(2)} V',
                  ),
                ),
                Expanded(
                  child: _MiniStat(
                    label: context.t('fiber.bias'),
                    value: optical?.biasMa == null ? '—' : '${optical!.biasMa!.toStringAsFixed(1)} mA',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OpticStat extends StatelessWidget {
  const _OpticStat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(value, textDirection: TextDirection.ltr, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _SystemCard extends StatelessWidget {
  const _SystemCard({required this.info});
  final DeviceInfo? info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.memory_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(context.t('fiber.system_title'), style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            if (info?.cpuPercent != null) ...[
              _PercentBar(label: context.t('fiber.cpu'), percent: info!.cpuPercent!),
              const SizedBox(height: 10),
            ],
            if (info?.memPercent != null) ...[
              _PercentBar(label: context.t('fiber.ram'), percent: info!.memPercent!),
              const SizedBox(height: 10),
            ],
            _kv(context, context.t('fiber.uptime'), formatUptime(info?.uptime, isArabic: context.isArabic)),
            _kv(context, context.t('profiles.router'), info?.model ?? '—'),
            _kv(context, context.t('profiles.firmware'), info?.softwareVersion ?? '—'),
            _kv(context, context.t('profiles.serial'), info?.serial ?? '—'),
          ],
        ),
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(k, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
            Text(v, textDirection: TextDirection.ltr),
          ],
        ),
      );
}

class _PercentBar extends StatelessWidget {
  const _PercentBar({required this.label, required this.percent});
  final String label;
  final double percent;

  @override
  Widget build(BuildContext context) {
    final p = percent.clamp(0.0, 100.0);
    final color = p >= 85 ? AppColors.red : (p >= 65 ? AppColors.amber : AppColors.cyan);
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('${p.toStringAsFixed(0)}%', style: TextStyle(color: color, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: p / 100,
            minHeight: 7,
            backgroundColor: Theme.of(context).colorScheme.outlineVariant,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _WlanCard extends StatelessWidget {
  const _WlanCard({
    required this.wlan,
    required this.isOnline,
    required this.saving,
    required this.onEdit,
    required this.onQr,
  });

  final WlanConfig wlan;
  final bool isOnline;
  final bool saving;
  final VoidCallback onEdit;
  final VoidCallback onQr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bandColor = wlan.is5g ? AppColors.cyan : AppColors.green;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: bandColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                wlan.is5g ? '5G' : '2.4G',
                style: TextStyle(color: bandColor, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wlan.ssid,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    context.t(wlan.hidden ? 'fiber.hidden' : 'fiber.visible'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.t('fiber.qr_title'),
              icon: const Icon(Icons.qr_code_2_rounded),
              onPressed: onQr,
            ),
            IconButton(
              tooltip: context.t('fiber.edit_wifi'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: (isOnline && !saving) ? onEdit : null,
            ),
          ],
        ),
      ),
    );
  }
}
