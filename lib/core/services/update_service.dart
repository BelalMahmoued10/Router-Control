import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../config/app_info.dart';
import '../storage/repositories.dart';

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.notes,
    required this.downloadUrl,
    required this.releasePageUrl,
  });

  final String version;
  final String tagName;
  final String notes;
  final String downloadUrl;
  final String releasePageUrl;

  factory ReleaseInfo.fromGitHubJson(Map<String, dynamic> j) {
    final tag = (j['tag_name'] as String? ?? '').trim();
    final version = UpdateService.stripPrefix(tag);
    final htmlUrl = (j['html_url'] as String? ?? AppInfo.releasesUrl).trim();
    String? apkUrl;
    final assets = j['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is Map) {
          final name = (a['name'] as String? ?? '').toLowerCase();
          final url = a['browser_download_url'] as String?;
          if (name.endsWith('.apk') && url != null && url.isNotEmpty) {
            apkUrl = url;
            break;
          }
        }
      }
    }
    return ReleaseInfo(
      version: version,
      tagName: tag.isEmpty ? 'v$version' : tag,
      notes: (j['body'] as String? ?? '').trim(),
      downloadUrl: apkUrl ?? htmlUrl,
      releasePageUrl: htmlUrl,
    );
  }
}

class UpdateService {
  UpdateService._();

  static const _kvLastCheck = 'update.last_check_ts';
  static const _checkInterval = Duration(hours: 24);

  /// Removes leading `v`/`V` and any `+build` suffix.
  static String stripPrefix(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plus = s.indexOf('+');
    if (plus != -1) s = s.substring(0, plus);
    final dash = s.indexOf('-');
    if (dash != -1) s = s.substring(0, dash);
    return s.trim();
  }

  /// Returns > 0 if [latest] is newer than [current], 0 if equal, < 0 if older.
  static int compareVersions(String latest, String current) {
    final a = stripPrefix(latest).split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final b = stripPrefix(current).split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }
    return 0;
  }

  /// Checks GitHub Releases API for a newer version.
  /// When [force] is false, skips if already checked within the last 24 hours.
  /// Returns [ReleaseInfo] if a newer release exists, or null when up-to-date.
  static Future<ReleaseInfo?> checkForUpdate({bool force = false, KvStore? kv}) async {
    final now = DateTime.now();
    if (!force && kv != null) {
      final lastTs = int.tryParse(await kv.get(_kvLastCheck) ?? '');
      if (lastTs != null && now.difference(DateTime.fromMillisecondsSinceEpoch(lastTs)) < _checkInterval) {
        return null;
      }
    }

    final pkg = await PackageInfo.fromPlatform();
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
      headers: const {'Accept': 'application/vnd.github+json', 'User-Agent': 'RouterControl-App'},
      validateStatus: (s) => s != null && s < 500,
    ));

    try {
      final res = await dio.get<Map<String, dynamic>>(AppInfo.latestReleaseApi);
      if (kv != null) await kv.set(_kvLastCheck, '${now.millisecondsSinceEpoch}');
      if (res.statusCode == 404 || res.data == null) return null;
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final info = ReleaseInfo.fromGitHubJson(res.data!);
      if (info.version.isEmpty) return null;
      return compareVersions(info.version, pkg.version) > 0 ? info : null;
    } finally {
      dio.close();
    }
  }
}

Future<bool> openExternalUrl(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

Future<void> showUpdateDialog(BuildContext context, ReleaseInfo info) {
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.system_update_rounded, color: AppColors.cyan),
          const SizedBox(width: 10),
          Expanded(child: Text(ctx.t('update.available_title'))),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.cyan.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                info.tagName,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: AppColors.cyan, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              info.notes.isEmpty ? ctx.t('update.no_notes') : info.notes,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('update.later'))),
        FilledButton.icon(
          icon: const Icon(Icons.download_rounded),
          label: Text(ctx.t('update.download')),
          onPressed: () async {
            Navigator.pop(ctx);
            await openExternalUrl(info.downloadUrl);
          },
        ),
      ],
    ),
  );
}
