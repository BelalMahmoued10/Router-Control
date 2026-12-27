import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class PingStats {
  const PingStats({
    required this.host,
    required this.label,
    required this.samplesMs,
    required this.sent,
    required this.method,
  });

  final String host;
  final String label;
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

class PingScreen extends ConsumerStatefulWidget {
  const PingScreen({super.key});

  @override
  ConsumerState<PingScreen> createState() => _PingScreenState();
}

class _PingScreenState extends ConsumerState<PingScreen> {
  bool _running = false;
  final List<PingStats> _results = [];

  @override
  Widget build(BuildContext context) {
    final conn = ref.watch(connectionProvider);
    final routerHost = conn.profile?.host ?? '192.168.100.1';
    final routerPort = conn.profile?.port ?? 443;
    final verdict = _computeVerdict();

    return Scaffold(
      appBar: AppBar(title: Text(context.t('tools.ping'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          FilledButton.icon(
            onPressed: _running ? null : () => _runTest(routerHost, routerPort),
            icon: _running
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Icon(Icons.network_ping),
            label: Text(context.t(_running ? 'ping.running' : 'ping.start')),
          ),
          const SizedBox(height: 14),
          if (verdict != null) ...[
            _VerdictCard(color: verdict.$1, icon: verdict.$2, title: verdict.$3, body: verdict.$4),
            const SizedBox(height: 14),
          ],
          for (final r in _results) ...[
            _PingResultCard(stats: r),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Future<void> _runTest(String routerHost, int routerPort) async {
    setState(() {
      _running = true;
      _results.clear();
    });

    final targets = [
      (host: routerHost, port: routerPort, label: context.t('ping.target_router')),
      (host: '1.1.1.1', port: 443, label: 'Cloudflare (1.1.1.1)'),
      (host: '8.8.8.8', port: 443, label: 'Google DNS (8.8.8.8)'),
    ];

    for (final t in targets) {
      if (!mounted) return;
      final samples = <double>[];
      var method = 'ICMP';
      const count = 5;
      for (var i = 0; i < count; i++) {
        final probe = await _probeOnce(t.host, t.port);
        if (probe != null) {
          samples.add(probe.ms);
          method = probe.method;
        }
        if (!mounted) return;
      }
      setState(() {
        _results.add(PingStats(
          host: t.host,
          label: t.label,
          samplesMs: samples,
          sent: count,
          method: method,
        ));
      });
    }

    if (mounted) setState(() => _running = false);
  }

  Future<({double ms, String method})?> _probeOnce(String host, int fallbackPort) async {
    // Try native ICMP ping first.
    try {
      final res = await Process.run('ping', ['-c', '1', '-W', '2', host]).timeout(const Duration(seconds: 3));
      if (res.exitCode == 0) {
        final m = RegExp(r'time=([0-9.]+)\s*ms').firstMatch(res.stdout.toString());
        if (m != null) {
          final ms = double.tryParse(m.group(1)!);
          if (ms != null) return (ms: ms, method: 'ICMP');
        }
      }
    } catch (_) {
      // Fallback to TCP connect RTT if ICMP is blocked on this device/ROM.
    }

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

  (Color, IconData, String, String)? _computeVerdict() {
    if (_results.length < 3 || _running) return null;
    final router = _results[0];
    final ext1 = _results[1];
    final ext2 = _results[2];

    final routerBad = router.avgMs == null || router.avgMs! > 25 || router.lossPercent > 10;
    final extBad = (ext1.avgMs == null || ext1.avgMs! > 90 || ext1.lossPercent > 10) &&
        (ext2.avgMs == null || ext2.avgMs! > 90 || ext2.lossPercent > 10);

    if (routerBad) {
      return (AppColors.red, Icons.wifi_tethering_error, context.t('ping.verdict_wifi_title'),
          context.t('ping.verdict_wifi_body'));
    }
    if (extBad) {
      return (AppColors.amber, Icons.public_off_rounded, context.t('ping.verdict_isp_title'),
          context.t('ping.verdict_isp_body'));
    }
    return (AppColors.green, Icons.check_circle_outline, context.t('ping.verdict_ok_title'),
        context.t('ping.verdict_ok_body'));
  }
}

class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.color, required this.icon, required this.title, required this.body});
  final Color color;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(body, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PingResultCard extends StatelessWidget {
  const _PingResultCard({required this.stats});
  final PingStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avg = stats.avgMs;
    final color = avg == null
        ? AppColors.red
        : (avg < 35 && stats.lossPercent == 0
            ? AppColors.green
            : (avg < 90 ? AppColors.amber : AppColors.red));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(stats.label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                      Text(stats.host,
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                Text(
                  avg == null ? context.t('ping.timeout') : '${avg.toStringAsFixed(1)} ms',
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.titleMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${context.t('ping.jitter')}: ${stats.jitterMs == null ? '—' : '${stats.jitterMs!.toStringAsFixed(1)} ms'}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                Text(
                  '${context.t('ping.loss')}: ${stats.lossPercent.toStringAsFixed(0)}% · ${stats.method}',
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
