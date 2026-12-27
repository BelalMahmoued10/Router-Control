import 'dart:convert';

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import '../router/models.dart';
import 'database.dart';

class ProfileRepository {
  ProfileRepository(this._db);
  final AppDatabase _db;

  Future<List<RouterProfile>> all() async =>
      (await _db.db.query('profiles', orderBy: 'priority ASC, id ASC')).map(RouterProfile.fromMap).toList();

  Future<RouterProfile> save(RouterProfile p) async {
    if (p.id == null) return p.copyWith(id: await _db.db.insert('profiles', p.toMap()));
    await _db.db.update('profiles', p.toMap(), where: 'id = ?', whereArgs: [p.id]);
    return p;
  }

  Future<void> delete(int id) => _db.db.delete('profiles', where: 'id = ?', whereArgs: [id]);
}

class KvStore {
  KvStore(this._db);
  final AppDatabase _db;

  Future<String?> get(String key) async {
    final r = await _db.db.query('kv', where: 'key = ?', whereArgs: [key], limit: 1);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> set(String key, String value) =>
      _db.db.insert('kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> remove(String key) => _db.db.delete('kv', where: 'key = ?', whereArgs: [key]);

  Future<Map<String, String>> all() async =>
      {for (final r in await _db.db.query('kv')) r['key'] as String: r['value'] as String};
}

/// Last live payload per data kind (e.g. 'devices', 'optical'), for offline read-only mode.
class SnapshotRepository {
  SnapshotRepository(this._db);
  final AppDatabase _db;

  Future<void> save(String key, Object json) => _db.db.insert(
        'snapshots',
        {'key': key, 'json': jsonEncode(json), 'ts': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<({Object? data, DateTime at})?> load(String key) async {
    final r = await _db.db.query('snapshots', where: 'key = ?', whereArgs: [key], limit: 1);
    if (r.isEmpty) return null;
    return (
      data: jsonDecode(r.first['json'] as String),
      at: DateTime.fromMillisecondsSinceEpoch(r.first['ts'] as int),
    );
  }
}

enum EventType { block, unblock, timedBlock, schedule, newDevice, reboot, quotaAlert, wlanChange, connection, error }

class AppEvent {
  const AppEvent({required this.id, required this.at, required this.type, required this.message, this.mac});
  final int id;
  final DateTime at;
  final EventType type;
  final String message;
  final String? mac;
}

class EventRepository {
  EventRepository(this._db);
  final AppDatabase _db;

  Future<void> add(EventType type, String message, {String? mac}) => _db.db.insert('events', {
        'ts': DateTime.now().millisecondsSinceEpoch,
        'type': type.name,
        'message': message,
        'mac': mac,
      });

  Future<List<AppEvent>> recent({int limit = 200, EventType? type}) async {
    final rows = await _db.db.query(
      'events',
      where: type == null ? null : 'type = ?',
      whereArgs: type == null ? null : [type.name],
      orderBy: 'ts DESC',
      limit: limit,
    );
    return [
      for (final r in rows)
        AppEvent(
          id: r['id'] as int,
          at: DateTime.fromMillisecondsSinceEpoch(r['ts'] as int),
          type: EventType.values.asNameMap()[r['type']] ?? EventType.error,
          message: r['message'] as String,
          mac: r['mac'] as String?,
        ),
    ];
  }

  /// Keeps the log bounded.
  Future<void> prune({Duration keep = const Duration(days: 90)}) => _db.db.delete('events',
      where: 'ts < ?', whereArgs: [DateTime.now().subtract(keep).millisecondsSinceEpoch]);

  Future<void> clearAll() => _db.db.delete('events');
}

class DailyUsage {
  const DailyUsage(this.day, this.rxBytes, this.txBytes);
  final DateTime day;
  final int rxBytes;
  final int txBytes;
  int get total => rxBytes + txBytes;
}

/// Turns raw router byte counters into daily usage that survives reboots.
class UsageRepository {
  UsageRepository(this._db, this._kv);
  final AppDatabase _db;
  final KvStore _kv;

  static final _dayFmt = DateFormat('yyyy-MM-dd');
  static const _wrap32 = 0x100000000;

  /// Bytes transferred between two counter readings.
  ///
  /// - normal: cur - prev
  /// - 32-bit wraparound (prev near 4 GiB): cur + 2^32 - prev
  /// - reset (router reboot): cur, i.e. traffic since the reset
  /// Any result above line speed for [elapsed] is impossible and is clamped,
  /// so a bad reading can never inflate the month.
  static int counterDelta(int prev, int cur, Duration elapsed, {int maxBytesPerSec = 250000000}) {
    final cap = (elapsed.inSeconds < 1 ? 1 : elapsed.inSeconds) * maxBytesPerSec;
    int d;
    if (cur >= prev) {
      d = cur - prev;
    } else if (prev < _wrap32 && prev > _wrap32 * 3 ~/ 4 && cur < _wrap32 ~/ 4) {
      d = cur + _wrap32 - prev;
    } else {
      d = cur;
    }
    if (d > cap) return cur <= cap ? cur : 0;
    return d;
  }

  /// Records a live reading. Returns the bytes added (0 for the very first sample).
  Future<({int rx, int tx})> record(TrafficCounters c) async {
    final prevRx = int.tryParse(await _kv.get('usage.last_rx') ?? '');
    final prevTx = int.tryParse(await _kv.get('usage.last_tx') ?? '');
    final prevTs = int.tryParse(await _kv.get('usage.last_ts') ?? '');
    await _kv.set('usage.last_rx', '${c.rxBytes}');
    await _kv.set('usage.last_tx', '${c.txBytes}');
    await _kv.set('usage.last_ts', '${c.at.millisecondsSinceEpoch}');
    if (prevRx == null || prevTx == null || prevTs == null) return (rx: 0, tx: 0);

    final elapsed = c.at.difference(DateTime.fromMillisecondsSinceEpoch(prevTs));
    if (elapsed.isNegative) return (rx: 0, tx: 0);
    final rx = counterDelta(prevRx, c.rxBytes, elapsed);
    final tx = counterDelta(prevTx, c.txBytes, elapsed);
    if (rx == 0 && tx == 0) return (rx: 0, tx: 0);

    // No UPSERT: Android 8-10 ship SQLite < 3.24.
    final day = _dayFmt.format(c.at);
    await _db.db.transaction((t) async {
      final n = await t.rawUpdate(
          'UPDATE usage_daily SET rx_bytes = rx_bytes + ?, tx_bytes = tx_bytes + ? WHERE day = ?', [rx, tx, day]);
      if (n == 0) await t.insert('usage_daily', {'day': day, 'rx_bytes': rx, 'tx_bytes': tx});
    });
    return (rx: rx, tx: tx);
  }

  /// Oldest first, only days that have data.
  Future<List<DailyUsage>> since(DateTime from) async {
    final rows = await _db.db.query('usage_daily',
        where: 'day >= ?', whereArgs: [_dayFmt.format(from)], orderBy: 'day ASC');
    return [
      for (final r in rows)
        DailyUsage(DateTime.parse(r['day'] as String), r['rx_bytes'] as int, r['tx_bytes'] as int),
    ];
  }

  Future<int> totalSince(DateTime from) async =>
      (await since(from)).fold<int>(0, (sum, d) => sum + d.total);
}
