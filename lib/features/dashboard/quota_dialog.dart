import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/storage/device_repository.dart';
import '../../l10n/strings.dart';

Future<bool> showQuotaSettingsDialog(BuildContext context, WidgetRef ref, QuotaConfig current) async {
  final gb = TextEditingController(text: '${current.limitGb}');
  final day = TextEditingController(text: '${current.renewDay}');
  final warn = TextEditingController(text: '${current.warnPercent}');
  final crit = TextEditingController(text: '${current.critPercent}');

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(ctx.t('dash.quota_settings')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: gb,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('dash.quota_gb')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: day,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('dash.quota_renew_day')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: warn,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('dash.quota_warn')),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: crit,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: ctx.t('dash.quota_crit')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('action.cancel'))),
        FilledButton(
          onPressed: () async {
            final next = QuotaConfig(
              limitGb: (int.tryParse(gb.text.trim()) ?? current.limitGb).clamp(1, 100000),
              renewDay: (int.tryParse(day.text.trim()) ?? current.renewDay).clamp(1, 28),
              warnPercent: (int.tryParse(warn.text.trim()) ?? current.warnPercent).clamp(10, 99),
              critPercent: (int.tryParse(crit.text.trim()) ?? current.critPercent).clamp(10, 100),
            );
            await next.save(ref.read(kvProvider));
            ref.invalidate(quotaConfigProvider);
            if (ctx.mounted) Navigator.pop(ctx, true);
          },
          child: Text(ctx.t('action.save')),
        ),
      ],
    ),
  );
  gb.dispose();
  day.dispose();
  warn.dispose();
  crit.dispose();
  return saved == true;
}
