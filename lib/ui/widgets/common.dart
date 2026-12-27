import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/connection/connection_controller.dart';
import '../../core/router/models.dart';
import '../../l10n/strings.dart';
import '../theme.dart';

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return '${value.toStringAsFixed(value >= 100 ? 0 : (value >= 10 ? 1 : 2))} ${units[i]}';
}

String formatMbps(double mbps) {
  if (mbps < 0.01) return '0.00';
  if (mbps < 10) return mbps.toStringAsFixed(2);
  if (mbps < 100) return mbps.toStringAsFixed(1);
  return mbps.toStringAsFixed(0);
}

String formatUptime(Duration? d, {required bool isArabic}) {
  if (d == null) return '—';
  final days = d.inDays;
  final hours = d.inHours % 24;
  final mins = d.inMinutes % 60;
  if (isArabic) {
    if (days > 0) return '$days يوم · $hours س $mins د';
    if (hours > 0) return '$hours س $mins د';
    return '$mins د';
  }
  if (days > 0) return '${days}d ${hours}h ${mins}m';
  if (hours > 0) return '${hours}h ${mins}m';
  return '${mins}m';
}

String formatMinutes(int minutes) {
  final h = (minutes ~/ 60) % 24;
  final m = minutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

String formatCountdown(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

(Color, String) gradeStyle(BuildContext context, SignalGrade grade) => switch (grade) {
      SignalGrade.excellent => (AppColors.green, context.t('grade.excellent')),
      SignalGrade.acceptable => (AppColors.amber, context.t('grade.acceptable')),
      SignalGrade.weak => (AppColors.red, context.t('grade.weak')),
      SignalGrade.unknown => (Theme.of(context).colorScheme.onSurfaceVariant, context.t('grade.unknown')),
    };

/// Top banner displayed across all tabs whenever the router is unreachable.
class OfflineBanner extends ConsumerWidget {
  const OfflineBanner({super.key, this.onManageProfiles});
  final VoidCallback? onManageProfiles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    if (conn.isOnline) return const SizedBox.shrink();

    final isConnecting = conn.status == LinkStatus.connecting;
    final color = isConnecting ? AppColors.cyan : AppColors.amber;
    final text = switch (conn.status) {
      LinkStatus.connecting => context.t('status.connecting'),
      LinkStatus.noProfiles => context.t('offline.no_profile_banner'),
      LinkStatus.authFailed => '${context.t('status.auth_failed')} — ${context.t('offline.readonly')}',
      LinkStatus.offline => context.t('offline.banner'),
      LinkStatus.online => '',
    };

    return Material(
      color: color.withValues(alpha: 0.14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.35)))),
        child: Row(
          children: [
            if (isConnecting)
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(Icons.cloud_off_rounded, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!isConnecting && conn.status != LinkStatus.noProfiles)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: color,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: () => ref.read(connectionProvider.notifier).connect(),
                child: Text(context.t('action.retry')),
              ),
            if (onManageProfiles != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: color,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: onManageProfiles,
                child: Text(context.t('profiles.short')),
              ),
          ],
        ),
      ),
    );
  }
}

class GradeBadge extends StatelessWidget {
  const GradeBadge({super.key, required this.grade});
  final SignalGrade grade;

  @override
  Widget build(BuildContext context) {
    final (color, label) = gradeStyle(context, grade);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
