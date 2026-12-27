import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/router/huawei/hg8145v5_adapter.dart';
import '../../core/router/models.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class DebugInspectorScreen extends ConsumerStatefulWidget {
  const DebugInspectorScreen({super.key});

  @override
  ConsumerState<DebugInspectorScreen> createState() => _DebugInspectorScreenState();
}

class _DebugInspectorScreenState extends ConsumerState<DebugInspectorScreen> {
  final _path = TextEditingController(text: HuaweiPaths.optic);
  String _method = 'GET';
  bool _busy = false;
  RawResponse? _response;
  String? _error;

  static const _presets = [
    ('opticinfo.asp', HuaweiPaths.optic, 'GET'),
    ('deviceinfo.asp', HuaweiPaths.deviceInfo, 'GET'),
    ('GetLanUserDevInfo.asp', HuaweiPaths.lanUsers, 'POST'),
    ('wlaninfo.asp', HuaweiPaths.wlanInfo, 'GET'),
    ('WlanBasic (2G)', '${HuaweiPaths.wlanBasic}?2G', 'GET'),
    ('WlanBasic (5G)', '${HuaweiPaths.wlanBasic}?5G', 'GET'),
    ('waninfo.asp', HuaweiPaths.wanInfo, 'GET'),
    ('ethinfo.asp', HuaweiPaths.ethInfo, 'GET'),
    ('macfilter.asp', HuaweiPaths.macFilter, 'GET'),
    ('reset.asp', HuaweiPaths.reset, 'GET'),
  ];

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = ref.watch(connectionProvider.select((c) => c.isOnline));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('tools.debug_inspector')),
        actions: [
          if (_response != null)
            IconButton(
              tooltip: context.t('debug.copy'),
              icon: const Icon(Icons.copy_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _response!.body));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.t('debug.copied'))));
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _presets)
                ActionChip(
                  label: Text(p.$1, style: const TextStyle(fontSize: 11.5)),
                  onPressed: () => setState(() {
                    _path.text = p.$2;
                    _method = p.$3;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 96,
                child: DropdownButtonFormField<String>(
                  value: _method,
                  decoration: const InputDecoration(isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'GET', child: Text('GET')),
                    DropdownMenuItem(value: 'POST', child: Text('POST')),
                  ],
                  onChanged: (v) => setState(() => _method = v ?? 'GET'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _path,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: context.t('debug.endpoint'),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: (!isOnline || _busy) ? null : _send,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(context.t(isOnline ? 'debug.send' : 'offline.readonly')),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          ],
          if (_response != null) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'HTTP ${_response!.statusCode} · ${_response!.elapsed.inMilliseconds} ms · ${_response!.body.length} chars',
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.labelMedium?.copyWith(color: AppColors.cyan),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: SelectableText(
                _response!.body.isEmpty ? '<empty body>' : _response!.body,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _send() async {
    final adapter = ref.read(connectionProvider).adapter;
    if (adapter == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await adapter.rawRequest(
        _path.text.trim(),
        method: _method,
        form: _method == 'POST' ? const {} : null,
      );
      if (mounted) setState(() => _response = res);
    } catch (e) {
      if (mounted) setState(() => _error = context.describeError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
