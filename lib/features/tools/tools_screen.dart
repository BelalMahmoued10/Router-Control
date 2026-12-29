import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/storage/device_repository.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';
import '../dashboard/quota_dialog.dart';
import '../gaming/gaming_mode_screen.dart';
import '../profiles/profiles_screen.dart';
import 'about_screen.dart';
import 'debug_inspector_screen.dart';
import 'event_log_screen.dart';
import 'ping_screen.dart';
import 'security_screen.dart';
import 'vpn_battery_screen.dart';
import 'walk_test_screen.dart';

class ToolsScreen extends ConsumerWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final conn = ref.watch(connectionProvider);
    final quota = ref.watch(quotaConfigProvider).valueOrNull ?? const QuotaConfig();

    return Scaffold(
      appBar: AppBar(title: Text(context.t('tools.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Card(
            color: AppColors.cyan.withValues(alpha: 0.1),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: AppColors.cyan.withValues(alpha: 0.45)),
            ),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.sports_esports_rounded, color: AppColors.cyan),
              ),
              title: Text(
                context.t('gaming.title'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(context.t('gaming.card_subtitle')),
              trailing: const Icon(Icons.chevron_right, color: AppColors.cyan),
              onTap: () => _push(context, const GamingModeScreen()),
            ),
          ),
          const SizedBox(height: 18),
          SectionHeader(title: context.t('tools.network_section')),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                _ToolTile(
                  icon: Icons.network_ping,
                  title: context.t('tools.ping'),
                  onTap: () => _push(context, const PingScreen()),
                ),
                const Divider(),
                _ToolTile(
                  icon: Icons.radar_outlined,
                  title: context.t('tools.walk_test'),
                  onTap: () => _push(context, const WalkTestScreen()),
                ),
                const Divider(),
                _ToolTile(
                  icon: Icons.history_outlined,
                  title: context.t('tools.event_log'),
                  onTap: () => _push(context, const EventLogScreen()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(title: context.t('tools.router_section')),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.router_outlined),
                  title: Text(context.t('profiles.title')),
                  subtitle: Text(conn.profile?.name ?? context.t('status.no_profiles')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _push(context, const ProfilesScreen()),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.data_usage_outlined),
                  title: Text(context.t('dash.quota_settings')),
                  subtitle: Text('${quota.limitGb} GB · ${context.t('dash.quota_renew_day')}: ${quota.renewDay}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showQuotaSettingsDialog(context, ref, quota),
                ),
                const Divider(),
                _ToolTile(
                  icon: Icons.fingerprint,
                  title: context.t('tools.security'),
                  onTap: () => _push(context, const SecurityScreen()),
                ),
                const Divider(),
                _ToolTile(
                  icon: Icons.vpn_key_outlined,
                  title: context.t('tools.vpn_guide'),
                  onTap: () => _push(context, const VpnBatteryScreen()),
                ),
                const Divider(),
                _ToolTile(
                  icon: Icons.bug_report_outlined,
                  title: context.t('tools.debug_inspector'),
                  onTap: () => _push(context, const DebugInspectorScreen()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionHeader(title: context.t('tools.appearance')),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(context.t('tools.theme'), style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          segments: [
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: const Icon(Icons.dark_mode_outlined, size: 18),
                              label: Text(context.t('tools.theme_dark')),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: const Icon(Icons.light_mode_outlined, size: 18),
                              label: Text(context.t('tools.theme_light')),
                            ),
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: const Icon(Icons.brightness_auto_outlined, size: 18),
                              label: Text(context.t('tools.theme_system')),
                            ),
                          ],
                          selected: {themeMode},
                          onSelectionChanged: (s) async {
                            final next = s.first;
                            ref.read(themeModeProvider.notifier).state = next;
                            await ref.read(kvProvider).set(KvKeys.themeMode, next.name);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.translate_outlined),
                  title: Text(context.t('tools.language')),
                  trailing: TextButton(
                    onPressed: () async {
                      final next = context.isArabic ? 'en' : 'ar';
                      ref.read(localeProvider.notifier).state = Locale(next);
                      await ref.read(kvProvider).set(KvKeys.locale, next);
                    },
                    child: Text(context.t('lang.switch')),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: _ToolTile(
              icon: Icons.info_outline_rounded,
              title: context.t('about.title'),
              onTap: () => _push(context, const AboutScreen()),
            ),
          ),
        ],
      ),
    );
  }

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
