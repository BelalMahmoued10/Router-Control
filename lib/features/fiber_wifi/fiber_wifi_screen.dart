import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/providers.dart';
import '../../core/router/huawei/dg8045_adapter.dart';
import '../../core/router/models.dart';
import '../../core/router/router_adapter.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import 'fiber_wifi_controller.dart';

class FiberWifiScreen extends ConsumerWidget {
  const FiberWifiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fiberWifiProvider);
    final conn = ref.watch(connectionProvider);
    final isOnline = conn.isOnline;
    final isDg8045 = conn.profile?.model == HuaweiDG8045Adapter.modelId;
    final caps = conn.adapter?.routerCapabilities ??
        (isDg8045 ? const RouterCapabilities(supportsDsl: true) : state.capabilities);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(caps.supportsDsl && !caps.supportsOptical ? 'dsl.screen_title' : 'fiber.title')),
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
            if (caps.supportsOptical)
              _OpticalCard(optical: state.optical)
            else if (caps.supportsDsl)
              _DslCard(dsl: state.dsl)
            else
              _AccessPointCard(),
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
                  onEdit: () => _showEditWlanDialog(context, ref, w, caps),
                  onQr: () => _showQrDialog(context, w),
                ),
                const SizedBox(height: 8),
              ],
            if ((caps.supportsWps || caps.supportsGuestWifi) && state.wlanAdvanced != null) ...[
              const SizedBox(height: 12),
              SectionHeader(title: context.t('wifi.advanced_title')),
              const SizedBox(height: 8),
              _WlanAdvancedCard(
                adv: state.wlanAdvanced!,
                caps: caps,
                isOnline: isOnline,
                saving: state.saving,
                onToggleWps: (v) => _runAction(context, () => ref.read(fiberWifiProvider.notifier).setWpsEnabled(v)),
                onToggleGuest: (v) => _runAction(
                  context,
                  () => ref.read(fiberWifiProvider.notifier).setGuestWifi(
                        enabled: v,
                        ssid: state.wlanAdvanced!.guestSsid,
                      ),
                ),
                onEditGuest: () => _showGuestWifiDialog(context, ref, state.wlanAdvanced!),
              ),
            ],
            if ((caps.supportsUpnp ||
                    caps.supportsDnsConfig ||
                    caps.supportsStaticDhcp ||
                    caps.supportsPortForwarding) &&
                state.advancedNetwork != null &&
                state.advancedNetwork!.hasAny) ...[
              const SizedBox(height: 18),
              SectionHeader(title: context.t('net.advanced_title')),
              const SizedBox(height: 8),
              _AdvancedNetworkCard(
                net: state.advancedNetwork!,
                caps: caps,
                isOnline: isOnline,
                saving: state.saving,
                onToggleUpnp: (v) => _runAction(context, () => ref.read(fiberWifiProvider.notifier).setUpnpEnabled(v)),
                onEditDns: () => _showDnsDialog(context, ref, state.advancedNetwork!),
                onAddDhcp: () => _showAddDhcpDialog(context, ref),
                onAddPortForward: () => _showAddPortForwardDialog(context, ref),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _runAction(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('fiber.wifi_saved'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    }
  }

  Future<void> _showEditWlanDialog(
    BuildContext context,
    WidgetRef ref,
    WlanConfig w,
    RouterCapabilities caps,
  ) async {
    final ssid = TextEditingController(text: w.ssid);
    final pwd = TextEditingController();
    var hidden = w.hidden;
    var obscure = true;
    String? channel = w.channel ?? 'Auto';
    String? bandwidth = w.bandwidth ?? (w.is5g ? '80MHz' : '20/40MHz');
    String? error;

    final channels = w.is5g
        ? const ['Auto', '36', '40', '44', '48', '149', '153', '157', '161']
        : const ['Auto', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13'];
    final bandwidths = w.is5g ? const ['20MHz', '40MHz', '80MHz'] : const ['20MHz', '40MHz', '20/40MHz'];
    if (!channels.contains(channel)) channel = 'Auto';
    if (!bandwidths.contains(bandwidth)) bandwidth = bandwidths.last;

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
                if (caps.supportsChannelEdit) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: channel,
                    decoration: InputDecoration(labelText: ctx.t('wifi.channel')),
                    items: [for (final c in channels) DropdownMenuItem(value: c, child: Text(c))],
                    onChanged: (v) => setLocal(() => channel = v),
                  ),
                ],
                if (caps.supportsBandwidth) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: bandwidth,
                    decoration: InputDecoration(labelText: ctx.t('wifi.bandwidth')),
                    items: [for (final b in bandwidths) DropdownMenuItem(value: b, child: Text(b))],
                    onChanged: (v) => setLocal(() => bandwidth = v),
                  ),
                ],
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
                  channel: caps.supportsChannelEdit ? channel : null,
                  bandwidth: caps.supportsBandwidth ? bandwidth : null,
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

  Future<void> _showGuestWifiDialog(BuildContext context, WidgetRef ref, WlanAdvancedInfo adv) async {
    final ssid = TextEditingController(text: adv.guestSsid ?? 'WE-Guest');
    final pwd = TextEditingController();
    var enabled = adv.guestWifiEnabled ?? false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ctx.t('wifi.guest_title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: enabled,
                title: Text(ctx.t('wifi.guest_enable')),
                onChanged: (v) => setLocal(() => enabled = v),
              ),
              TextField(
                controller: ssid,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: ctx.t('fiber.ssid')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pwd,
                textDirection: TextDirection.ltr,
                obscureText: true,
                decoration: InputDecoration(labelText: ctx.t('fiber.wifi_password')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await _runAction(
                  context,
                  () => ref.read(fiberWifiProvider.notifier).setGuestWifi(
                        enabled: enabled,
                        ssid: ssid.text.trim(),
                        password: pwd.text.isEmpty ? null : pwd.text,
                      ),
                );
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

  Future<void> _showDnsDialog(BuildContext context, WidgetRef ref, AdvancedNetworkInfo net) async {
    final pCtrl = TextEditingController(text: net.primaryDns ?? '1.1.1.1');
    final sCtrl = TextEditingController(text: net.secondaryDns ?? '1.0.0.1');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('net.dns_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pCtrl,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('net.dns_primary')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: sCtrl,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('net.dns_secondary')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            onPressed: () async {
              final p = pCtrl.text.trim();
              if (p.isEmpty) return;
              Navigator.pop(ctx);
              await _runAction(
                context,
                () => ref.read(fiberWifiProvider.notifier).setDnsServers(
                      p,
                      secondary: sCtrl.text.trim().isEmpty ? null : sCtrl.text.trim(),
                    ),
              );
            },
            child: Text(ctx.t('action.save')),
          ),
        ],
      ),
    );
    pCtrl.dispose();
    sCtrl.dispose();
  }

  Future<void> _showAddDhcpDialog(BuildContext context, WidgetRef ref) async {
    final mac = TextEditingController();
    final ip = TextEditingController(text: '192.168.1.');
    final host = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('net.dhcp_add')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: mac,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'MAC (AA:BB:CC:DD:EE:FF)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ip,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(labelText: 'Static IP'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: host,
              decoration: InputDecoration(labelText: ctx.t('dev.custom_name')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            onPressed: () async {
              if (mac.text.trim().isEmpty || ip.text.trim().isEmpty) return;
              Navigator.pop(ctx);
              await _runAction(
                context,
                () => ref.read(fiberWifiProvider.notifier).addStaticDhcp(
                      mac: mac.text.trim(),
                      ip: ip.text.trim(),
                      hostName: host.text.trim(),
                    ),
              );
            },
            child: Text(ctx.t('action.save')),
          ),
        ],
      ),
    );
    mac.dispose();
    ip.dispose();
    host.dispose();
  }

  Future<void> _showAddPortForwardDialog(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final ext = TextEditingController();
    final internal = TextEditingController();
    final ip = TextEditingController(text: '192.168.1.');
    var proto = 'TCP/UDP';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(ctx.t('net.pf_add')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: InputDecoration(labelText: ctx.t('profile.name'))),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: proto,
                  decoration: const InputDecoration(labelText: 'Protocol'),
                  items: const [
                    DropdownMenuItem(value: 'TCP/UDP', child: Text('TCP/UDP')),
                    DropdownMenuItem(value: 'TCP', child: Text('TCP')),
                    DropdownMenuItem(value: 'UDP', child: Text('UDP')),
                  ],
                  onChanged: (v) => setLocal(() => proto = v ?? 'TCP/UDP'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ext,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: ctx.t('net.pf_ext_port')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: internal,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: ctx.t('net.pf_int_port')),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: ip,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(labelText: ctx.t('net.pf_ip')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
            FilledButton(
              onPressed: () async {
                if (ext.text.trim().isEmpty || ip.text.trim().isEmpty) return;
                Navigator.pop(ctx);
                await _runAction(
                  context,
                  () => ref.read(fiberWifiProvider.notifier).addPortForward(
                        PortForwardRule(
                          name: name.text.trim().isEmpty ? 'Rule' : name.text.trim(),
                          protocol: proto,
                          externalPort: ext.text.trim(),
                          internalPort: internal.text.trim().isEmpty ? ext.text.trim() : internal.text.trim(),
                          internalIp: ip.text.trim(),
                        ),
                      ),
                );
              },
              child: Text(ctx.t('action.save')),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    ext.dispose();
    internal.dispose();
    ip.dispose();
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

class _AccessPointCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.cyan.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.router_rounded, color: AppColors.cyan),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.t('dsl.ap_badge'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    context.t('dsl.ap_hint'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DslCard extends StatelessWidget {
  const _DslCard({required this.dsl});
  final DslInfo? dsl;

  @override
  Widget build(BuildContext context) {
    final d = dsl;
    if (d == null || !d.connected) {
      return _AccessPointCard();
    }

    final theme = Theme.of(context);
    final grade = d.lineGrade;
    final (color, label) = switch (grade) {
      SignalGrade.excellent => (AppColors.green, context.t('dsl.grade_excellent')),
      SignalGrade.acceptable => (AppColors.amber, context.t('dsl.grade_medium')),
      SignalGrade.weak => (AppColors.red, context.t('dsl.grade_check_wire')),
      SignalGrade.unknown => (theme.colorScheme.onSurfaceVariant, context.t('grade.unknown')),
    };

    String fmtRate(int? kbps) => kbps == null ? '—' : '${(kbps / 1000).toStringAsFixed(1)} Mbps';
    String fmtDb(double? db) => db == null ? '—' : '${db.toStringAsFixed(1)} dB';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cable_rounded, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    d.modulation == null ? context.t('dsl.title') : '${context.t('dsl.title')} (${d.modulation})',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _OpticStat(
                    label: context.t('dsl.sync_down'),
                    value: fmtRate(d.currentDownKbps),
                    color: AppColors.cyan,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _OpticStat(
                    label: context.t('dsl.sync_up'),
                    value: fmtRate(d.currentUpKbps),
                    color: AppColors.green,
                  ),
                ),
              ],
            ),
            const Divider(height: 22),
            Row(
              children: [
                Expanded(child: _MiniStat(label: context.t('dsl.snr'), value: '${fmtDb(d.snrDownDb)} / ${fmtDb(d.snrUpDb)}')),
                Expanded(child: _MiniStat(label: context.t('dsl.attenuation'), value: '${fmtDb(d.attenuationDownDb)} / ${fmtDb(d.attenuationUpDb)}')),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _MiniStat(label: context.t('dsl.max_rate'), value: '${fmtRate(d.maxDownKbps)} / ${fmtRate(d.maxUpKbps)}')),
                Expanded(child: _MiniStat(label: context.t('dsl.errors'), value: 'CRC ${d.crcErrors ?? 0} · FEC ${d.fecErrors ?? 0}')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WlanAdvancedCard extends StatelessWidget {
  const _WlanAdvancedCard({
    required this.adv,
    required this.caps,
    required this.isOnline,
    required this.saving,
    required this.onToggleWps,
    required this.onToggleGuest,
    required this.onEditGuest,
  });

  final WlanAdvancedInfo adv;
  final RouterCapabilities caps;
  final bool isOnline;
  final bool saving;
  final ValueChanged<bool> onToggleWps;
  final ValueChanged<bool> onToggleGuest;
  final VoidCallback onEditGuest;

  @override
  Widget build(BuildContext context) {
    final wpsOn = adv.wpsEnabled == true;
    return Card(
      child: Column(
        children: [
          if (caps.supportsWps && adv.wpsEnabled != null) ...[
            SwitchListTile(
              secondary: Icon(Icons.security_rounded, color: wpsOn ? AppColors.amber : AppColors.green),
              value: wpsOn,
              title: Text(context.t('wifi.wps_title')),
              subtitle: Text(
                context.t(wpsOn ? 'wifi.wps_warning' : 'wifi.wps_safe'),
                style: TextStyle(color: wpsOn ? AppColors.amber : Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              onChanged: (isOnline && !saving) ? onToggleWps : null,
            ),
          ],
          if (caps.supportsGuestWifi && adv.guestWifiEnabled != null) ...[
            if (caps.supportsWps && adv.wpsEnabled != null) const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.people_outline_rounded),
              value: adv.guestWifiEnabled!,
              title: Text(context.t('wifi.guest_title')),
              subtitle: Text(adv.guestSsid ?? context.t('wifi.guest_hint')),
              onChanged: (isOnline && !saving) ? onToggleGuest : null,
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.tune_rounded, size: 20),
              title: Text(context.t('wifi.guest_edit')),
              trailing: const Icon(Icons.chevron_right),
              onTap: (isOnline && !saving) ? onEditGuest : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _AdvancedNetworkCard extends StatelessWidget {
  const _AdvancedNetworkCard({
    required this.net,
    required this.caps,
    required this.isOnline,
    required this.saving,
    required this.onToggleUpnp,
    required this.onEditDns,
    required this.onAddDhcp,
    required this.onAddPortForward,
  });

  final AdvancedNetworkInfo net;
  final RouterCapabilities caps;
  final bool isOnline;
  final bool saving;
  final ValueChanged<bool> onToggleUpnp;
  final VoidCallback onEditDns;
  final VoidCallback onAddDhcp;
  final VoidCallback onAddPortForward;

  @override
  Widget build(BuildContext context) {
    final dnsText = [
      if (net.primaryDns != null && net.primaryDns!.isNotEmpty) net.primaryDns!,
      if (net.secondaryDns != null && net.secondaryDns!.isNotEmpty) net.secondaryDns!,
    ].join(' · ');

    return Card(
      child: Column(
        children: [
          if (caps.supportsUpnp && net.upnpEnabled != null) ...[
            SwitchListTile(
              secondary: const Icon(Icons.hub_outlined),
              value: net.upnpEnabled!,
              title: Text(context.t('net.upnp_title')),
              subtitle: Text(context.t('net.upnp_hint')),
              onChanged: (isOnline && !saving) ? onToggleUpnp : null,
            ),
            const Divider(),
          ],
          if (caps.supportsDnsConfig) ...[
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(context.t('net.dns_title')),
              subtitle: Text(dnsText.isEmpty ? 'Auto (ISP)' : dnsText, textDirection: TextDirection.ltr),
              trailing: const Icon(Icons.edit_outlined),
              onTap: (isOnline && !saving) ? onEditDns : null,
            ),
            const Divider(),
          ],
          if (net.firewallLevel != null) ...[
            ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: Text(context.t('net.firewall')),
              trailing: Text(net.firewallLevel!, style: const TextStyle(color: AppColors.cyan, fontWeight: FontWeight.w600)),
            ),
            const Divider(),
          ],
          if (caps.supportsStaticDhcp) ...[
            ListTile(
              leading: const Icon(Icons.pin_drop_outlined),
              title: Text(context.t('net.dhcp_title')),
              subtitle: Text('${net.staticDhcp.length}'),
              trailing: IconButton(
                tooltip: context.t('net.dhcp_add'),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: (isOnline && !saving) ? onAddDhcp : null,
              ),
            ),
            const Divider(),
          ],
          if (caps.supportsPortForwarding)
            ListTile(
              leading: const Icon(Icons.alt_route_rounded),
              title: Text(context.t('net.pf_title')),
              subtitle: Text('${net.portForwards.length}'),
              trailing: IconButton(
                tooltip: context.t('net.pf_add'),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: (isOnline && !saving) ? onAddPortForward : null,
              ),
            ),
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
    final metaParts = <String>[
      context.t(wlan.hidden ? 'fiber.hidden' : 'fiber.visible'),
      if (wlan.channel != null && wlan.channel!.isNotEmpty) 'Ch ${wlan.channel}',
      if (wlan.bandwidth != null && wlan.bandwidth!.isNotEmpty) wlan.bandwidth!,
    ];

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
                    metaParts.join(' · '),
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
