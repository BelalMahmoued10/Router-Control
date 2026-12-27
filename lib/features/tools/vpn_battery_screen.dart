import 'package:flutter/material.dart';

import '../../core/services/native_bridge.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';

class VpnBatteryScreen extends StatefulWidget {
  const VpnBatteryScreen({super.key});

  @override
  State<VpnBatteryScreen> createState() => _VpnBatteryScreenState();
}

class _VpnBatteryScreenState extends State<VpnBatteryScreen> with WidgetsBindingObserver {
  bool? _ignoringBattery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkBattery();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkBattery();
  }

  Future<void> _checkBattery() async {
    try {
      final ok = await NativeBridge.isIgnoringBatteryOptimizations();
      if (mounted) setState(() => _ignoringBattery = ok);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exempted = _ignoringBattery == true;

    return Scaffold(
      appBar: AppBar(title: Text(context.t('tools.vpn_guide'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          SectionHeader(title: context.t('vpn.battery_title')),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        exempted ? Icons.battery_charging_full_rounded : Icons.battery_alert_rounded,
                        color: exempted ? AppColors.green : AppColors.amber,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          context.t(exempted ? 'vpn.battery_ok' : 'vpn.battery_needed'),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: exempted ? AppColors.green : AppColors.amber,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.t('vpn.battery_body'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (!exempted)
                        Expanded(
                          child: FilledButton(
                            onPressed: NativeBridge.requestIgnoreBatteryOptimizations,
                            child: Text(context.t('vpn.battery_btn')),
                          ),
                        ),
                      if (!exempted) const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: NativeBridge.openAppSettings,
                        child: Text(context.t('vpn.app_settings')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(title: context.t('vpn.tailscale_title')),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Step(n: '1', text: context.t('vpn.step1')),
                  const SizedBox(height: 10),
                  _Step(n: '2', text: context.t('vpn.step2')),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                    ),
                    child: const SelectableText(
                      'tailscale up --advertise-routes=192.168.100.0/24',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.cyan),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _Step(n: '3', text: context.t('vpn.step3')),
                  const SizedBox(height: 10),
                  _Step(n: '4', text: context.t('vpn.step4')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.n, required this.text});
  final String n;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: AppColors.cyan.withValues(alpha: 0.16),
          child: Text(n, style: const TextStyle(color: AppColors.cyan, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}
