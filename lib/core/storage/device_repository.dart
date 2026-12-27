import 'package:sqflite/sqflite.dart';

import '../router/models.dart';
import 'database.dart';
import 'repositories.dart';

enum DeviceType { phone, laptop, tv, console, tablet, other }

class DeviceMeta {
  const DeviceMeta({
    required this.mac,
    this.customName,
    this.type = DeviceType.other,
    this.known = false,
    required this.firstSeen,
    required this.lastSeen,
    this.lastIp,
    this.lastHost,
  });

  final String mac;
  final String? customName;
  final DeviceType type;
  final bool known;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final String? lastIp;
  final String? lastHost;

  factory DeviceMeta.fromMap(Map<String, Object?> m) => DeviceMeta(
        mac: m['mac'] as String,
        customName: m['custom_name'] as String?,
        type: DeviceType.values.asNameMap()[m['type']] ?? DeviceType.other,
        known: (m['known'] as int?) == 1,
        firstSeen: DateTime.fromMillisecondsSinceEpoch(m['first_seen'] as int),
        lastSeen: DateTime.fromMillisecondsSinceEpoch(m['last_seen'] as int),
        lastIp: m['last_ip'] as String?,
        lastHost: m['last_host'] as String?,
      );
}

class BlockSchedule {
  const BlockSchedule({
    this.id,
    required this.mac,
    required this.days,
    required this.startMin,
    required this.endMin,
    this.enabled = true,
  });

  final int? id;
  final String mac;

  /// Bitmask: Mon=1 (bit 0) .. Sun=64 (bit 6), matching DateTime.weekday - 1.
  final int days;

  /// Minutes since midnight [0..1439]. When endMin < startMin, spans midnight.
  final int startMin;
  final int endMin;
  final bool enabled;

  bool hasDay(int weekday) => (days & (1 << (weekday - 1))) != 0;

  /// True when [now] falls inside this schedule window.
  bool isActiveAt(DateTime now) {
    if (!enabled || days == 0) return false;
    final mins = now.hour * 60 + now.minute;
    if (startMin == endMin) return hasDay(now.weekday);
    if (startMin < endMin) {
      return hasDay(now.weekday) && mins >= startMin && mins < endMin;
    }
    // Overnight window: [startMin..1440) on start day, [0..endMin) on next day.
    if (mins >= startMin && hasDay(now.weekday)) return true;
    final prevDay = now.weekday == DateTime.monday ? DateTime.sunday : now.weekday - 1;
    return mins < endMin && hasDay(prevDay);
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'mac': normalizeMac(mac),
        'days': days,
        'start_min': startMin,
        'end_min': endMin,
        'enabled': enabled ? 1 : 0,
      };

  factory BlockSchedule.fromMap(Map<String, Object?> m) => BlockSchedule(
        id: m['id'] as int?,
        mac: m['mac'] as String,
        days: m['days'] as int,
        startMin: m['start_min'] as int,
        endMin: m['end_min'] as int,
        enabled: (m['enabled'] as int?) == 1,
      );
}

class TimedBlock {
  const TimedBlock({required this.mac, required this.until});
  final String mac;
  final DateTime until;

  bool isExpiredAt(DateTime now) => !until.isAfter(now);
  Duration remainingAt(DateTime now) {
    final d = until.difference(now);
    return d.isNegative ? Duration.zero : d;
  }
}

class DeviceRepository {
  DeviceRepository(this._db);
  final AppDatabase _db;

  Future<Map<String, DeviceMeta>> allMeta() async {
    final rows = await _db.db.query('devices');
    return {for (final r in rows) r['mac'] as String: DeviceMeta.fromMap(r)};
  }

  /// Syncs live router devices into SQLite. Returns newly seen MACs (first time ever).
  Future<List<ConnectedDevice>> recordSeen(List<ConnectedDevice> live) async {
    final existing = await allMeta();
    final now = DateTime.now().millisecondsSinceEpoch;
    final newlyDiscovered = <ConnectedDevice>[];

    await _db.db.transaction((t) async {
      for (final d in live) {
        final mac = normalizeMac(d.mac);
        if (!existing.containsKey(mac)) {
          newlyDiscovered.add(d);
          await t.insert(
            'devices',
            {
              'mac': mac,
              'custom_name': null,
              'type': DeviceType.other.name,
              'known': 0,
              'first_seen': now,
              'last_seen': now,
              'last_ip': d.ip,
              'last_host': d.hostName,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        } else {
          await t.update(
            'devices',
            {'last_seen': now, if (d.ip != null) 'last_ip': d.ip, if (d.hostName != null) 'last_host': d.hostName},
            where: 'mac = ?',
            whereArgs: [mac],
          );
        }
      }
    });
    return newlyDiscovered;
  }

  Future<void> saveDetails(String mac, {String? customName, required DeviceType type, bool known = true}) async {
    final m = normalizeMac(mac);
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanName = customName?.trim();
    final n = await _db.db.update(
      'devices',
      {'custom_name': (cleanName == null || cleanName.isEmpty) ? null : cleanName, 'type': type.name, 'known': known ? 1 : 0},
      where: 'mac = ?',
      whereArgs: [m],
    );
    if (n == 0) {
      await _db.db.insert('devices', {
        'mac': m,
        'custom_name': (cleanName == null || cleanName.isEmpty) ? null : cleanName,
        'type': type.name,
        'known': known ? 1 : 0,
        'first_seen': now,
        'last_seen': now,
      });
    }
  }

  // -------------------------------------------------------------- timed blocks

  Future<Map<String, TimedBlock>> allTimedBlocks() async {
    final rows = await _db.db.query('timed_blocks');
    return {
      for (final r in rows)
        r['mac'] as String: TimedBlock(
          mac: r['mac'] as String,
          until: DateTime.fromMillisecondsSinceEpoch(r['until_ts'] as int),
        ),
    };
  }

  Future<void> setTimedBlock(String mac, DateTime until) => _db.db.insert(
        'timed_blocks',
        {'mac': normalizeMac(mac), 'until_ts': until.millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> clearTimedBlock(String mac) =>
      _db.db.delete('timed_blocks', where: 'mac = ?', whereArgs: [normalizeMac(mac)]);

  // ----------------------------------------------------------------- schedules

  Future<List<BlockSchedule>> allSchedules() async =>
      (await _db.db.query('schedules', orderBy: 'id ASC')).map(BlockSchedule.fromMap).toList();

  Future<List<BlockSchedule>> schedulesFor(String mac) async => (await _db.db
          .query('schedules', where: 'mac = ?', whereArgs: [normalizeMac(mac)], orderBy: 'id ASC'))
      .map(BlockSchedule.fromMap)
      .toList();

  Future<BlockSchedule> saveSchedule(BlockSchedule s) async {
    if (s.id == null) {
      final id = await _db.db.insert('schedules', s.toMap());
      return BlockSchedule(
        id: id,
        mac: normalizeMac(s.mac),
        days: s.days,
        startMin: s.startMin,
        endMin: s.endMin,
        enabled: s.enabled,
      );
    }
    await _db.db.update('schedules', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
    return s;
  }

  Future<void> deleteSchedule(int id) => _db.db.delete('schedules', where: 'id = ?', whereArgs: [id]);
}

/// WE monthly quota settings stored in `kv`.
class QuotaConfig {
  const QuotaConfig({
    this.limitGb = 250,
    this.renewDay = 1,
    this.warnPercent = 80,
    this.critPercent = 90,
  });

  final int limitGb;
  final int renewDay;
  final int warnPercent;
  final int critPercent;

  int get limitBytes => limitGb * 1024 * 1024 * 1024;

  /// Start date (local midnight) of the active billing cycle containing [now].
  DateTime cycleStart(DateTime now) {
    final day = renewDay.clamp(1, 28);
    if (now.day >= day) return DateTime(now.year, now.month, day);
    final prevMonth = now.month == 1 ? DateTime(now.year - 1, 12, day) : DateTime(now.year, now.month - 1, day);
    return prevMonth;
  }

  /// Next renewal date after [now].
  DateTime nextRenewal(DateTime now) {
    final s = cycleStart(now);
    return s.month == 12 ? DateTime(s.year + 1, 1, s.day) : DateTime(s.year, s.month + 1, s.day);
  }

  static Future<QuotaConfig> load(KvStore kv) async {
    final m = await kv.all();
    return QuotaConfig(
      limitGb: int.tryParse(m['quota.gb'] ?? '') ?? 250,
      renewDay: (int.tryParse(m['quota.renew_day'] ?? '') ?? 1).clamp(1, 28),
      warnPercent: (int.tryParse(m['quota.warn_pct'] ?? '') ?? 80).clamp(10, 99),
      critPercent: (int.tryParse(m['quota.crit_pct'] ?? '') ?? 90).clamp(10, 100),
    );
  }

  Future<void> save(KvStore kv) async {
    await kv.set('quota.gb', '$limitGb');
    await kv.set('quota.renew_day', '$renewDay');
    await kv.set('quota.warn_pct', '$warnPercent');
    await kv.set('quota.crit_pct', '$critPercent');
  }
}
