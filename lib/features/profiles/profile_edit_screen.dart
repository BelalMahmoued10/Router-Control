import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/connection/connection_controller.dart';
import '../../core/router/adapter_registry.dart';
import '../../core/router/huawei/hg8145v5_adapter.dart';
import '../../core/router/models.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';

class ProfileEditScreen extends ConsumerStatefulWidget {
  const ProfileEditScreen({super.key, this.existing});
  final RouterProfile? existing;

  @override
  ConsumerState<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends ConsumerState<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _username;
  late final TextEditingController _password;
  late final TextEditingController _priority;

  late String _model;
  late bool _isVpn;
  bool _obscure = true;
  bool _busy = false;
  String? _testError;
  String? _testSuccess;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _url = TextEditingController(text: e?.baseUrl ?? 'https://192.168.100.1');
    _username = TextEditingController(text: e?.username ?? 'admin');
    _password = TextEditingController();
    _priority = TextEditingController(text: '${e?.priority ?? 0}');
    _model = e?.model ?? HuaweiHG8145V5Adapter.modelId;
    _isVpn = e?.isVpn ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _priority.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(_isEdit ? 'profiles.edit' : 'profiles.add')),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: context.t('action.delete'),
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: _busy ? null : _confirmDelete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: context.t('profile.name'),
                hintText: context.t('profile.name_hint'),
                prefixIcon: const Icon(Icons.label_outline),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? context.t('err.required') : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _url,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: context.t('profile.url'),
                hintText: context.t('profile.url_hint'),
                helperText: context.t('profile.ssl_note'),
                prefixIcon: const Icon(Icons.link),
              ),
              validator: (v) =>
                  RouterProfile.normalizeBaseUrl(v ?? '') == null ? context.t('err.url_invalid') : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: AdapterRegistry.models.containsKey(_model) ? _model : HuaweiHG8145V5Adapter.modelId,
              decoration: InputDecoration(
                labelText: context.t('profile.model'),
                prefixIcon: const Icon(Icons.router_outlined),
              ),
              items: [
                for (final e in AdapterRegistry.models.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value.label)),
              ],
              onChanged: _busy
                  ? null
                  : (v) {
                      if (v == null || v == _model) return;
                      final knownDefaults = AdapterRegistry.models.values.map((m) => m.defaultUrl).toSet();
                      setState(() {
                        _model = v;
                        if (!_isEdit && (knownDefaults.contains(_url.text.trim()) || _url.text.trim().isEmpty)) {
                          _url.text = AdapterRegistry.models[v]!.defaultUrl;
                        }
                      });
                    },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _username,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: context.t('profile.username'),
                prefixIcon: const Icon(Icons.person_outline),
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? context.t('err.required') : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              textDirection: TextDirection.ltr,
              obscureText: _obscure,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: context.t('profile.password'),
                hintText: _isEdit ? context.t('profile.password_keep') : null,
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              validator: (v) => (!_isEdit && (v == null || v.isEmpty)) ? context.t('err.required') : null,
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    value: _isVpn,
                    title: Text(context.t('profile.vpn')),
                    subtitle: Text(context.t('profile.vpn_hint')),
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              _isVpn = v;
                              if (!_isEdit && _priority.text == (v ? '0' : '10')) {
                                _priority.text = v ? '10' : '0';
                              }
                            }),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: TextFormField(
                      controller: _priority,
                      textDirection: TextDirection.ltr,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.t('profile.priority'),
                        prefixIcon: const Icon(Icons.sort),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_testSuccess != null) ...[
              const SizedBox(height: 12),
              _Banner(color: AppColors.green, icon: Icons.check_circle_outline, text: _testSuccess!),
            ],
            if (_testError != null) ...[
              const SizedBox(height: 12),
              _Banner(color: AppColors.red, icon: Icons.error_outline, text: _testError!),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : () => _submit(testFirst: true),
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : const Icon(Icons.bolt),
              label: Text(context.t(_busy ? 'profile.testing' : 'profile.test_save')),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: _busy ? null : () => _submit(testFirst: false),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(context.t('profile.save_anyway')),
            ),
            const SizedBox(height: 6),
            Text(
              context.t('profile.save_anyway_hint'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _resolvePassword() async {
    if (_password.text.isNotEmpty) return _password.text;
    if (_isEdit) return ref.read(secureStoreProvider).readPassword(widget.existing!.id!);
    return null;
  }

  RouterProfile _buildProfile() {
    final normalized = RouterProfile.normalizeBaseUrl(_url.text)!;
    return RouterProfile(
      id: widget.existing?.id,
      name: _name.text.trim(),
      baseUrl: normalized,
      username: _username.text.trim(),
      model: _model,
      priority: int.tryParse(_priority.text.trim()) ?? (_isVpn ? 10 : 0),
      isVpn: _isVpn,
    );
  }

  Future<void> _submit({required bool testFirst}) async {
    if (!_formKey.currentState!.validate()) return;
    final pwd = await _resolvePassword();
    if (pwd == null || pwd.isEmpty) {
      if (!mounted) return;
      setState(() => _testError = context.t('err.no_password'));
      return;
    }

    final profile = _buildProfile();
    setState(() {
      _busy = true;
      _testError = null;
      _testSuccess = null;
    });

    try {
      if (testFirst) {
        // Release any active single-session lock before probing.
        await ref.read(connectionProvider.notifier).release();
        final info = await testRouterProfile(profile, pwd);
        if (!mounted) return;
        setState(() {
          _testSuccess = context.t('profile.test_ok', {
            'model': info.model ?? profile.model,
            'sw': info.softwareVersion ?? '—',
          });
        });
      }

      final saved = await ref.read(profileRepoProvider).save(profile);
      await ref.read(secureStoreProvider).savePassword(saved.id!, pwd);
      await ref.read(connectionProvider.notifier).connect(onlyProfileId: testFirst ? saved.id : null);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _testError = '${context.t('profile.test_failed')}: ${context.describeError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmDelete() async {
    final p = widget.existing!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('action.delete')),
        content: Text(ctx.t('profiles.delete_confirm', {'name': p.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.t('action.delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    await ref.read(connectionProvider.notifier).release();
    await ref.read(secureStoreProvider).deletePassword(p.id!);
    await ref.read(profileRepoProvider).delete(p.id!);
    await ref.read(connectionProvider.notifier).connect();
    if (mounted) Navigator.of(context).pop(true);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.icon, required this.text});
  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color))),
        ],
      ),
    );
  }
}
