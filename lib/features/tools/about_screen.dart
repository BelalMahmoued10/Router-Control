import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/providers.dart';
import '../../core/config/app_info.dart';
import '../../core/services/update_service.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';

class AboutScreen extends ConsumerStatefulWidget {
  const AboutScreen({super.key});

  @override
  ConsumerState<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends ConsumerState<AboutScreen> {
  String _version = '—';
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = 'v${info.version}');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final devName = context.isArabic ? AppInfo.developerNameAr : AppInfo.developerNameEn;
    final socials = [
      (label: 'GitHub', icon: Icons.code_rounded, url: AppInfo.githubUrl),
      (label: 'Facebook', icon: Icons.facebook_rounded, url: AppInfo.facebookUrl),
      (label: 'LinkedIn', icon: Icons.work_outline_rounded, url: AppInfo.linkedinUrl),
      (label: 'Telegram', icon: Icons.send_rounded, url: AppInfo.telegramUrl),
    ].where((s) => s.url.isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(title: Text(context.t('about.title'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(Icons.router_rounded, size: 44, color: AppColors.cyan),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    AppInfo.appName,
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _version,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: theme.colorScheme.primary, fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    context.t('about.description'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SectionHeader(title: context.t('about.developer_section')),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.cyan.withValues(alpha: 0.14),
                        child: const Icon(Icons.person_outline_rounded, color: AppColors.cyan),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(devName, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                            Text(
                              context.t('about.developer_role'),
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (socials.isNotEmpty) ...[
                    const Divider(height: 24),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final s in socials)
                          OutlinedButton.icon(
                            onPressed: () => openExternalUrl(s.url),
                            icon: Icon(s.icon, size: 18),
                            label: Text(s.label),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: _checking
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.system_update_outlined, color: AppColors.cyan),
                  title: Text(context.t('update.check_now')),
                  subtitle: Text(context.t('update.check_hint')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _checking ? null : _checkUpdate,
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.bug_report_outlined),
                  title: Text(context.t('about.report_issue')),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => openExternalUrl(AppInfo.issuesUrl),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: Text(context.t('about.share_app')),
                  subtitle: Text(AppInfo.releasesUrl, textDirection: TextDirection.ltr),
                  trailing: const Icon(Icons.copy_rounded, size: 18),
                  onTap: () async {
                    await Clipboard.setData(const ClipboardData(text: AppInfo.releasesUrl));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(context.t('about.link_copied'))),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _checkUpdate() async {
    setState(() => _checking = true);
    try {
      final info = await UpdateService.checkForUpdate(force: true, kv: ref.read(kvProvider));
      if (!mounted) return;
      if (info != null) {
        await showUpdateDialog(context, info);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t('update.up_to_date'))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.t('update.check_failed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }
}
