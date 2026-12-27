import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/native_bridge.dart';
import '../../l10n/strings.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/common.dart';

class _RoomPoint {
  const _RoomPoint({required this.room, required this.rssi, required this.band, required this.linkSpeed});
  final String room;
  final int rssi;
  final String band;
  final int linkSpeed;
}

class WalkTestScreen extends StatefulWidget {
  const WalkTestScreen({super.key});

  @override
  State<WalkTestScreen> createState() => _WalkTestScreenState();
}

class _WalkTestScreenState extends State<WalkTestScreen> {
  Timer? _timer;
  WifiSignalReading? _reading;
  bool _hasLocation = false;
  final List<_RoomPoint> _savedRooms = [];

  @override
  void initState() {
    super.initState();
    _initAndPoll();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _initAndPoll() async {
    var ok = await NativeBridge.hasLocationPermission();
    if (!ok) ok = await NativeBridge.requestLocationPermission();
    if (!mounted) return;
    setState(() => _hasLocation = ok);
    await _poll();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    try {
      final r = await NativeBridge.getWifiSignal();
      if (mounted) setState(() => _reading = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _reading;
    final grade = r == null ? null : _gradeRoom(context, r.rssi);

    return Scaffold(
      appBar: AppBar(title: Text(context.t('tools.walk_test'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (!_hasLocation) ...[
            Card(
              child: ListTile(
                leading: const Icon(Icons.location_on_outlined, color: AppColors.amber),
                title: Text(context.t('walk.location_needed')),
                trailing: TextButton(
                  onPressed: _initAndPoll,
                  child: Text(context.t('walk.grant')),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: r == null
                  ? Column(
                      children: [
                        Icon(Icons.wifi_off_rounded, size: 48, color: theme.colorScheme.onSurfaceVariant),
                        const SizedBox(height: 10),
                        Text(context.t('walk.no_wifi'), textAlign: TextAlign.center),
                      ],
                    )
                  : Column(
                      children: [
                        Text(
                          '${r.rssi} dBm',
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: grade!.$1,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: grade.$1.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(grade.$2, style: TextStyle(color: grade.$1, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(height: 16),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: ((r.rssi + 95) / 55).clamp(0.0, 1.0),
                            minHeight: 10,
                            color: grade.$1,
                            backgroundColor: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        const Divider(height: 28),
                        Row(
                          children: [
                            Expanded(child: _Stat(label: context.t('walk.band'), value: '${r.bandLabel} (${r.frequencyMhz} MHz)')),
                            Expanded(child: _Stat(label: context.t('walk.link_speed'), value: '${r.linkSpeedMbps} Mbps')),
                          ],
                        ),
                        if (r.ssid != null) ...[
                          const SizedBox(height: 10),
                          Text('SSID: ${r.ssid}',
                              textDirection: TextDirection.ltr,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            onPressed: () => _saveRoom(r),
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: Text(context.t('walk.save_room')),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (_savedRooms.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionHeader(title: context.t('walk.saved_rooms')),
            const SizedBox(height: 8),
            for (final p in _savedRooms) ...[
              Card(
                child: ListTile(
                  leading: Icon(Icons.room_outlined, color: _gradeRoom(context, p.rssi).$1),
                  title: Text(p.room),
                  subtitle: Text('${p.band} · ${p.linkSpeed} Mbps', textDirection: TextDirection.ltr),
                  trailing: Text(
                    '${p.rssi} dBm',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: _gradeRoom(context, p.rssi).$1, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
          ],
        ],
      ),
    );
  }

  (Color, String) _gradeRoom(BuildContext context, int rssi) {
    if (rssi >= -55) return (AppColors.green, context.t('walk.grade_excellent'));
    if (rssi >= -68) return (AppColors.amber, context.t('walk.grade_good'));
    return (AppColors.red, context.t('walk.grade_weak'));
  }

  Future<void> _saveRoom(WifiSignalReading r) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.t('walk.save_room')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: ctx.t('walk.room_hint')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('action.cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(ctx.t('action.save')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.isNotEmpty && mounted) {
      setState(() {
        _savedRooms.insert(
          0,
          _RoomPoint(room: name, rssi: r.rssi, band: r.bandLabel, linkSpeed: r.linkSpeedMbps),
        );
      });
    }
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text(value, textDirection: TextDirection.ltr, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }
}
