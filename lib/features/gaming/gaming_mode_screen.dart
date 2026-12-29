import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/router/models.dart';
import '../../core/router/router_adapter.dart';
import '../../core/services/native_bridge.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import '../devices/devices_controller.dart';
import '../fiber_wifi/fiber_wifi_controller.dart';

class GamingProbeResult {
  const GamingProbeResult({
    required this.id,
    required this.label,
    required this.host,
    required this.samplesMs,
    required this.sent,
    required this.method,
  });

  final String id;
  final String label;
  final String host;
  final List<double> samplesMs;
  final int sent;
  final String method;

  int get received => samplesMs.length;
  double get lossPercent => sent == 0 ? 0 : ((sent - received) * 100.0) / sent;
  double? get avgMs => received == 0 ? null : samplesMs.reduce((a, b) => a + b) / received;
  double? get jitterMs {
    if (samplesMs.length < 2) return null;
    var sum = 0.0;
    for (var i = 1; i < samplesMs.length; i++) {
      sum += (samplesMs[i] - samplesMs[i - 1]).abs();
    }
    return sum / (samplesMs.length - 1);
  }
}

class DnsOption {
  const DnsOption({
    required this.name,
    required this.primary,
    required this.secondary,
    this.avgMs,
  });

  final String name;
  final String primary;
  final String secondary;
  final double? avgMs;
}

class _PortTemplate {
  const _PortTemplate({
    required this.title,
    required this.platform,
    required this.tcpPorts,
    required this.udpPorts,
    required this.primaryRulePort,
    required this.primaryProto,
  });

  final String title;
  final String platform;
  final String tcpPorts;
  final String udpPorts;
  final String primaryRulePort;
  final String primaryProto;
}

const _kPortTemplates = [
  _PortTemplate(
    title: 'PlayStation 5 / PSN',
    platform: 'PS5',
    tcpPorts: '1935, 3478-3480',
    udpPorts: '3074, 3478-3479',
    primaryRulePort: '3074',
    primaryProto: 'UDP',
  ),
  _PortTemplate(
    title: 'Xbox Live',
    platform: 'Xbox',
    tcpPorts: '3074',
    udpPorts: '88, 500, 3074, 3544, 4500',
    primaryRulePort: '3074',
    primaryProto: 'TCP/UDP',
  ),
  _PortTemplate(
    title: 'EA FC / FIFA',
    platform: 'PS5 / Xbox / PC',
    tcpPorts: '3659, 9988, 17502, 20000-20100',
    udpPorts: '3659, 9000-9999',
    primaryRulePort: '3659',
    primaryProto: 'TCP/UDP',
  ),
  _PortTemplate(
    title: 'Call of Duty: Warzone',
    platform: 'PS5 / Xbox / PC',
    tcpPorts: '3074, 27014-27050',
    udpPorts: '3074, 3478, 4379-4380, 27000-27031',
    primaryRulePort: '3074',
    primaryProto: 'TCP/UDP',
  ),
  _PortTemplate(
    title: 'Valorant',
    platform: 'PC',
    tcpPorts: '2099, 5222-5223, 8393-8400',
    udpPorts: '7000-8000, 8180-8181',
    primaryRulePort: '7000',
    primaryProto: 'UDP',
  ),
];

class GamingModeScreen extends ConsumerStatefulWidget {
  const GamingModeScreen({super.key});

  @override
  ConsumerState<GamingModeScreen> createState() => _GamingModeScreenState();
}

class _GamingModeScreenState extends ConsumerState<GamingModeScreen> {
  bool _benchmarking = false;
  bool _testingDns = false;
  bool _applyingFocus = false;
  bool _applyingRouter = false;

  List<GamingProbeResult> _benchmarks = const [];
  List<DnsOption> _dnsResults = const [
    DnsOption(name: 'Cloudflare', primary: '1.1.1.1', secondary: '1.0.0.1'),
    DnsOption(name: 'Google DNS', primary: '8.8.8.8', secondary: '8.8.4.4'),
    DnsOption(name: 'Quad9', primary: '9.9.9.9', secondary: '149.112.112.112'),
    DnsOption(name: 'OpenDNS', primary: '208.67.222.222', secondary: '208.67.220.220'),
  ];

  WifiSignalReading? _wifiSignal;
  String? _gamingDeviceMac;
  final Set<String> _selectedFocusMacs = {};
  int _focusHours = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_loadWifiSignal());
  }

  Future<void> _loadWifiSignal() async {
    try {
      final sig = await NativeBridge.getWifiSignal();
      if (mounted) setState(() => _wifiSignal = sig);
    } catch (_) {}
  }

  Future<({double ms, String method})?> _probeOnce(String host, int fallbackPort) async {
    try {
      final res = await Process.run('ping', ['-c', '1', '-W', '2', host]).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0) {
        final m = RegExp(r'time=([0-9.]+)\s*ms').firstMatch(res.stdout.toString());
        if (m != null) {
          final ms = double.tryParse(m.group(1)!);
          if (ms != null) return (ms: ms, method: 'ICMP');
        }
      }
    } catch (_) {}

    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(host, fallbackPort, timeout: const Duration(seconds: 2));
      sw.stop();
      sock.destroy();
      return (ms: sw.elapsedMicroseconds / 1000.0, method: 'TCP');
    } catch (_) {
      return null;
    }
  }

  Future<GamingProbeResult> _probeTarget({
    required String id,
    required String label,
    required String host,
    required int port,
    int count = 5,
  }) async {
    final samples = <double>[];
    var method = 'ICMP';
    for (var i = 0; i < count; i++) {
      final p = await _probeOnce(host, port);
      if (p != null) {
        samples.add(p.ms);
        method = p.method;
      }
    }
    return GamingProbeResult(
      id: id,
      label: label,
      host: host,
      samplesMs: samples,
      sent: count,
      method: method,
    );
  }

  Future<void> _runBenchmark() async {
    if (_benchmarking) return;
    final conn = ref.read(connectionProvider);
    final routerHost = conn.profile?.host ?? '192.168.1.1';
    final routerPort = conn.profile?.port ?? 80;

    setState(() {
      _benchmarking = true;
      _benchmarks = const [];
    });

    final targets = [
      (id: 'router', label: context.t('gaming.target_router'), host: routerHost, port: routerPort),
      (id: 'dns', label: 'Cloudflare (1.1.1.1)', host: '1.1.1.1', port: 443),
      (id: 'eu', label: context.t('gaming.target_eu'), host: 'dynamodb.eu-central-1.amazonaws.com', port: 443),
      (id: 'me', label: context.t('gaming.target_me'), host: 'dynamodb.me-south-1.amazonaws.com', port: 443),
    ];

    final results = await Future.wait([
      for (final t in targets) _probeTarget(id: t.id, label: t.label, host: t.host, port: t.port),
    ]);

    await _loadWifiSignal();
    if (!mounted) return;
    setState(() {
      _benchmarks = results;
      _benchmarking = false;
    });
  }

  Future<void> _runDnsTest() async {
    if (_testingDns) return;
    setState(() => _testingDns = true);

    const servers = [
      DnsOption(name: 'Cloudflare', primary: '1.1.1.1', secondary: '1.0.0.1'),
      DnsOption(name: 'Google DNS', primary: '8.8.8.8', secondary: '8.8.4.4'),
      DnsOption(name: 'Quad9', primary: '9.9.9.9', secondary: '149.112.112.112'),
      DnsOption(name: 'OpenDNS', primary: '208.67.222.222', secondary: '208.67.220.220'),
    ];

    final measured = await Future.wait([
      for (final s in servers)
        _probeTarget(id: s.primary, label: s.name, host: s.primary, port: 443, count: 4).then(
          (r) => DnsOption(name: s.name, primary: s.primary, secondary: s.secondary, avgMs: r.avgMs),
        ),
    ]);

    measured.sort((a, b) {
      if (a.avgMs == null && b.avgMs == null) return 0;
      if (a.avgMs == null) return 1;
      if (b.avgMs == null) return -1;
      return a.avgMs!.compareTo(b.avgMs!);
    });

    if (!mounted) return;
    setState(() {
      _dnsResults = measured;
      _testingDns = false;
    });
  }

  Future<void> _applyDns(DnsOption dns, bool supportsDns) async {
    if (supportsDns && ref.read(connectionProvider).isOnline) {
      setState(() => _applyingRouter = true);
      try {
        await ref.read(fiberWifiProvider.notifier).setDnsServers(dns.primary, secondary: dns.secondary);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.t('gaming.dns_applied', {'dns': dns.primary}))),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
        }
      } finally {
        if (mounted) setState(() => _applyingRouter = false);
      }
      return;
    }

    await Clipboard.setData(ClipboardData(text: '${dns.primary}, ${dns.secondary}'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.t('gaming.dns_copied', {'dns': dns.primary}))),
    );
  }

  Future<void> _startGamingFocus() async {
    if (_selectedFocusMacs.isEmpty || _applyingFocus) return;
    setState(() => _applyingFocus = true);
    final ctrl = ref.read(devicesProvider.notifier);
    final duration = Duration(hours: _focusHours);
    var count = 0;

    try {
      for (final mac in _selectedFocusMacs.toList()) {
        if (mac == _gamingDeviceMac) continue;
        await ctrl.startTimedBlock(mac, duration);
        count++;
      }
      if (mounted) {
        setState(() => _selectedFocusMacs.clear());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.t('gaming.focus_started', {'count': '$count', 'hours': '$_focusHours'})),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    } finally {
      if (mounted) setState(() => _applyingFocus = false);
    }
  }

  Future<void> _endAllTimedFocus(List<ManagedDevice> paused) async {
    if (paused.isEmpty || _applyingFocus) return;
    setState(() => _applyingFocus = true);
    final ctrl = ref.read(devicesProvider.notifier);
    try {
      for (final d in paused) {
        await ctrl.setBlocked(d.mac, block: false);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('gaming.focus_ended'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    } finally {
      if (mounted) setState(() => _applyingFocus = false);
    }
  }

  Future<void> _applyPortTemplate(_PortTemplate t, bool supportsPf) async {
    final text = '${t.title} (${t.platform})\nTCP: ${t.tcpPorts}\nUDP: ${t.udpPorts}';
    if (!supportsPf || !ref.read(connectionProvider).isOnline) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('gaming.ports_copied'))));
      }
      return;
    }

    final devices = ref.read(devicesProvider).devices;
    final gamingDev = _firstOrNull(devices.where((d) => d.mac == _gamingDeviceMac));
    final ipCtrl = TextEditingController(text: gamingDev?.ip ?? '192.168.1.');

    final ip = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('TCP: ${t.tcpPorts}\nUDP: ${t.udpPorts}', textDirection: TextDirection.ltr),
            const SizedBox(height: 12),
            TextField(
              controller: ipCtrl,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('net.pf_ip')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text(ctx.t('debug.copy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ipCtrl.text.trim()),
            child: Text(ctx.t('gaming.apply_router')),
          ),
        ],
      ),
    );
    ipCtrl.dispose();
    if (ip == null || ip.isEmpty || !mounted) return;

    setState(() => _applyingRouter = true);
    try {
      await ref.read(fiberWifiProvider.notifier).addPortForward(
            PortForwardRule(
              name: t.title,
              protocol: t.primaryProto,
              externalPort: t.primaryRulePort,
              internalPort: t.primaryRulePort,
              internalIp: ip,
            ),
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('fiber.wifi_saved'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.describeError(e))));
      }
    } finally {
      if (mounted) setState(() => _applyingRouter = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final caps = conn.adapter?.routerCapabilities ?? const RouterCapabilities();
    final devicesState = ref.watch(devicesProvider);
    final fiberState = ref.watch(fiberWifiProvider);

    final onlineDevices = devicesState.devices.where((d) => d.online && !d.blocked).toList();
    final activeTimed = devicesState.devices.where((d) => d.blocked && d.timedBlock != null).toList();

    final maxJitter = _benchmarks
        .map((b) => b.jitterMs ?? 0.0)
        .fold<double>(0.0, (m, v) => v > m ? v : m);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('gaming.title')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          _buildBenchmarkSection(context),
          const SizedBox(height: 18),
          _buildDnsSection(context, caps, conn.isOnline),
          const SizedBox(height: 18),
          _buildFocusSection(context, conn.isOnline, onlineDevices, activeTimed),
          const SizedBox(height: 18),
          _buildChecklistSection(context, conn.isOnline, caps, fiberState, maxJitter),
          const SizedBox(height: 18),
          _buildPortTemplatesSection(context, caps, conn.isOnline),
        ],
      ),
    );
  }

  Widget _buildBenchmarkSection(BuildContext context) {
    final theme = Theme.of(context);
    final overall = _computeOverallGrade();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sports_esports_rounded, color: AppColors.cyan),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(context.t('gaming.benchmark_title'), style: theme.textTheme.titleMedium),
                ),
                if (overall != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: overall.$1.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: overall.$1.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      overall.$2,
                      style: TextStyle(color: overall.$1, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              context.t('gaming.benchmark_sub'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _benchmarking ? null : _runBenchmark,
                icon: _benchmarking
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.speed_rounded),
                label: Text(context.t(_benchmarking ? 'gaming.benchmark_running' : 'gaming.benchmark_start')),
              ),
            ),
            if (_benchmarks.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final r in _benchmarks) _BenchmarkRow(result: r),
            ],
          ],
        ),
      ),
    );
  }

  (Color, String)? _computeOverallGrade() {
    if (_benchmarks.isEmpty) return null;
    final router = _firstOrNull(_benchmarks.where((b) => b.id == 'router'));
    final eu = _firstOrNull(_benchmarks.where((b) => b.id == 'eu'));
    final me = _firstOrNull(_benchmarks.where((b) => b.id == 'me'));
    final bestGameMs = [eu?.avgMs, me?.avgMs].whereType<double>().fold<double?>(
          null,
          (best, v) => best == null || v < best ? v : best,
        );
    final highLoss = _benchmarks.any((b) => b.lossPercent > 5);
    final highRouter = (router?.avgMs ?? 0) > 20;

    if (highLoss || highRouter || bestGameMs == null || bestGameMs > 120) {
      return (AppColors.red, context.t('gaming.grade_lag'));
    }
    if (bestGameMs <= 65 && (eu?.jitterMs ?? 0) < 12) {
      return (AppColors.green, context.t('gaming.grade_excellent'));
    }
    return (AppColors.amber, context.t('gaming.grade_good'));
  }

  Widget _buildDnsSection(BuildContext context, RouterCapabilities caps, bool isOnline) {
    final theme = Theme.of(context);
    final fastest = _firstOrNull(_dnsResults.where((d) => d.avgMs != null));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.dns_rounded, color: AppColors.green),
                const SizedBox(width: 8),
                Expanded(child: Text(context.t('gaming.dns_title'), style: theme.textTheme.titleMedium)),
                TextButton.icon(
                  onPressed: _testingDns ? null : _runDnsTest,
                  icon: _testingDns
                      ? const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.bolt_rounded, size: 18),
                  label: Text(context.t(_testingDns ? 'ping.running' : 'gaming.dns_test')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final d in _dnsResults)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Row(
                  children: [
                    Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (fastest != null && fastest.primary == d.primary) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.green.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          context.t('gaming.dns_fastest'),
                          style: const TextStyle(color: AppColors.green, fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text('${d.primary} / ${d.secondary}', textDirection: TextDirection.ltr),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (d.avgMs != null)
                      Text(
                        '${d.avgMs!.toStringAsFixed(0)} ms',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: AppColors.cyan, fontWeight: FontWeight.w700),
                      ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: _applyingRouter ? null : () => _applyDns(d, caps.supportsDnsConfig && isOnline),
                      child: Text(
                        context.t(caps.supportsDnsConfig && isOnline ? 'gaming.apply_router' : 'debug.copy'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFocusSection(
    BuildContext context,
    bool isOnline,
    List<ManagedDevice> onlineDevices,
    List<ManagedDevice> activeTimed,
  ) {
    final theme = Theme.of(context);
    final selectable = onlineDevices.where((d) => !d.isSelf && d.mac != _gamingDeviceMac).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.do_not_disturb_on_total_silence_rounded, color: AppColors.amber),
                const SizedBox(width: 8),
                Expanded(child: Text(context.t('gaming.focus_title'), style: theme.textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              context.t('gaming.focus_sub'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (onlineDevices.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                value: onlineDevices.any((d) => d.mac == _gamingDeviceMac) ? _gamingDeviceMac : null,
                decoration: InputDecoration(
                  labelText: context.t('gaming.focus_protect_device'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(context.t('gaming.focus_none'))),
                  for (final d in onlineDevices)
                    DropdownMenuItem<String?>(
                      value: d.mac,
                      child: Text('${d.displayName} (${d.ip ?? d.mac})', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _gamingDeviceMac = v;
                  if (v != null) _selectedFocusMacs.remove(v);
                }),
              ),
              const SizedBox(height: 12),
            ],
            SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 1, label: Text(context.t('gaming.hour_1'))),
                ButtonSegment(value: 2, label: Text(context.t('gaming.hour_2'))),
                ButtonSegment(value: 3, label: Text(context.t('gaming.hour_3'))),
              ],
              selected: {_focusHours},
              onSelectionChanged: (s) => setState(() => _focusHours = s.first),
            ),
            const SizedBox(height: 10),
            if (selectable.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  context.t('gaming.focus_no_devices'),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              )
            else
              for (final d in selectable)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _selectedFocusMacs.contains(d.mac),
                  title: Text(d.displayName),
                  subtitle: Text('${d.ip ?? '—'} · ${d.mac}', textDirection: TextDirection.ltr),
                  onChanged: isOnline
                      ? (v) => setState(() {
                            if (v == true) {
                              _selectedFocusMacs.add(d.mac);
                            } else {
                              _selectedFocusMacs.remove(d.mac);
                            }
                          })
                      : null,
                ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (!isOnline || _selectedFocusMacs.isEmpty || _applyingFocus) ? null : _startGamingFocus,
                icon: _applyingFocus
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.bolt_rounded),
                label: Text(context.t('gaming.focus_start', {'count': '${_selectedFocusMacs.length}'})),
              ),
            ),
            if (activeTimed.isNotEmpty) ...[
              const Divider(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.t('gaming.focus_active_count', {'count': '${activeTimed.length}'}),
                      style: theme.textTheme.titleSmall?.copyWith(color: AppColors.amber),
                    ),
                  ),
                  TextButton(
                    onPressed: (!isOnline || _applyingFocus) ? null : () => _endAllTimedFocus(activeTimed),
                    child: Text(context.t('gaming.focus_end_all')),
                  ),
                ],
              ),
              for (final d in activeTimed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.timer_outlined, size: 15, color: AppColors.amber),
                      const SizedBox(width: 6),
                      Expanded(child: Text(d.displayName, style: theme.textTheme.bodySmall)),
                      Text(
                        formatCountdown(d.timedBlock!.remainingAt(DateTime.now())),
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: AppColors.amber, fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChecklistSection(
    BuildContext context,
    bool isOnline,
    RouterCapabilities caps,
    FiberWifiState fiberState,
    double maxJitter,
  ) {
    final theme = Theme.of(context);
    final is5g = _wifiSignal?.is5Ghz;
    final upnpOn = fiberState.advancedNetwork?.upnpEnabled;
    final wpsOn = fiberState.wlanAdvanced?.wpsEnabled;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.checklist_rounded, color: AppColors.cyan),
                const SizedBox(width: 8),
                Text(context.t('gaming.checklist_title'), style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 10),
            _ChecklistTile(
              icon: Icons.wifi_rounded,
              color: is5g == null ? AppColors.muted : (is5g ? AppColors.green : AppColors.amber),
              title: context.t('gaming.check_band'),
              subtitle: is5g == null
                  ? context.t('gaming.check_band_unknown')
                  : context.t(is5g ? 'gaming.check_band_5g_ok' : 'gaming.check_band_24_warn'),
            ),
            const Divider(),
            _ChecklistTile(
              icon: Icons.hub_outlined,
              color: !caps.supportsUpnp
                  ? AppColors.muted
                  : (upnpOn == true ? AppColors.green : AppColors.amber),
              title: context.t('gaming.check_upnp'),
              subtitle: !caps.supportsUpnp
                  ? context.t('gaming.check_not_supported')
                  : context.t(upnpOn == true ? 'gaming.check_upnp_on' : 'gaming.check_upnp_off'),
              trailing: (caps.supportsUpnp && isOnline && upnpOn != true)
                  ? TextButton(
                      onPressed: _applyingRouter
                          ? null
                          : () async {
                              setState(() => _applyingRouter = true);
                              try {
                                await ref.read(fiberWifiProvider.notifier).setUpnpEnabled(true);
                              } finally {
                                if (mounted) setState(() => _applyingRouter = false);
                              }
                            },
                      child: Text(context.t('gaming.enable')),
                    )
                  : null,
            ),
            const Divider(),
            _ChecklistTile(
              icon: Icons.waves_rounded,
              color: _benchmarks.isEmpty
                  ? AppColors.muted
                  : (maxJitter > 15 ? AppColors.red : AppColors.green),
              title: context.t('gaming.check_jitter'),
              subtitle: _benchmarks.isEmpty
                  ? context.t('gaming.check_jitter_run')
                  : (maxJitter > 15
                      ? context.t('gaming.check_jitter_high', {'ms': maxJitter.toStringAsFixed(1)})
                      : context.t('gaming.check_jitter_ok', {'ms': maxJitter.toStringAsFixed(1)})),
            ),
            if (caps.supportsWps && wpsOn != null) ...[
              const Divider(),
              _ChecklistTile(
                icon: Icons.security_rounded,
                color: wpsOn ? AppColors.amber : AppColors.green,
                title: context.t('wifi.wps_title'),
                subtitle: context.t(wpsOn ? 'wifi.wps_warning' : 'wifi.wps_safe'),
                trailing: (isOnline && wpsOn)
                    ? TextButton(
                        onPressed: _applyingRouter
                            ? null
                            : () async {
                                setState(() => _applyingRouter = true);
                                try {
                                  await ref.read(fiberWifiProvider.notifier).setWpsEnabled(false);
                                } finally {
                                  if (mounted) setState(() => _applyingRouter = false);
                                }
                              },
                        child: Text(context.t('gaming.disable')),
                      )
                    : null,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPortTemplatesSection(BuildContext context, RouterCapabilities caps, bool isOnline) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.alt_route_rounded, color: AppColors.cyan),
                const SizedBox(width: 8),
                Expanded(child: Text(context.t('gaming.ports_title'), style: theme.textTheme.titleMedium)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              context.t(caps.supportsPortForwarding && isOnline ? 'gaming.ports_sub_auto' : 'gaming.ports_sub_copy'),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            for (final t in _kPortTemplates) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${t.title} · ${t.platform}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('TCP: ${t.tcpPorts}\nUDP: ${t.udpPorts}', textDirection: TextDirection.ltr),
                trailing: IconButton(
                  tooltip: context.t(caps.supportsPortForwarding && isOnline ? 'gaming.apply_router' : 'debug.copy'),
                  icon: Icon(
                    caps.supportsPortForwarding && isOnline ? Icons.send_rounded : Icons.copy_rounded,
                    color: AppColors.cyan,
                  ),
                  onPressed: () => _applyPortTemplate(t, caps.supportsPortForwarding),
                ),
              ),
              if (t != _kPortTemplates.last) const Divider(),
            ],
          ],
        ),
      ),
    );
  }
}

T? _firstOrNull<T>(Iterable<T> items) => items.isEmpty ? null : items.first;

class _BenchmarkRow extends StatelessWidget {
  const _BenchmarkRow({required this.result});
  final GamingProbeResult result;

  @override
  Widget build(BuildContext context) {
    final avg = result.avgMs;
    final color = avg == null
        ? AppColors.red
        : (avg < 45 && result.lossPercent == 0
            ? AppColors.green
            : (avg < 100 ? AppColors.amber : AppColors.red));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  '${context.t('ping.jitter')}: ${result.jitterMs == null ? '—' : '${result.jitterMs!.toStringAsFixed(1)} ms'} · '
                  '${context.t('ping.loss')}: ${result.lossPercent.toStringAsFixed(0)}%',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Text(
            avg == null ? context.t('ping.timeout') : '${avg.toStringAsFixed(0)} ms',
            textDirection: TextDirection.ltr,
            style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ],
      ),
    );
  }
}

class _ChecklistTile extends StatelessWidget {
  const _ChecklistTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      trailing: trailing,
    );
  }
}
