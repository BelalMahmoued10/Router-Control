import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Single SQLite file shared by the UI isolate and background workers.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static Future<AppDatabase> open({bool singleInstance = true}) async {
    final path = p.join(await getDatabasesPath(), 'router_control.db');
    final db = await openDatabase(
      path,
      version: 1,
      singleInstance: singleInstance,
      onConfigure: (db) async {
        // WAL mode lets the UI isolate and background workers access SQLite safely together.
        await db.rawQuery('PRAGMA journal_mode=WAL');
        await db.rawQuery('PRAGMA busy_timeout=5000');
      },
      onCreate: (db, _) async {
        final batch = db.batch();
        for (final s in _schemaV1) {
          batch.execute(s);
        }
        await batch.commit(noResult: true);
      },
    );
    return AppDatabase._(db);
  }

  static const _schemaV1 = [
    '''CREATE TABLE profiles (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      base_url TEXT NOT NULL,
      username TEXT NOT NULL,
      model TEXT NOT NULL,
      priority INTEGER NOT NULL DEFAULT 0,
      is_vpn INTEGER NOT NULL DEFAULT 0
    )''',
    // Daily totals built from counter deltas, so router reboots never lose or double count.
    '''CREATE TABLE usage_daily (
      day TEXT PRIMARY KEY,
      rx_bytes INTEGER NOT NULL DEFAULT 0,
      tx_bytes INTEGER NOT NULL DEFAULT 0
    )''',
    '''CREATE TABLE devices (
      mac TEXT PRIMARY KEY,
      custom_name TEXT,
      type TEXT NOT NULL DEFAULT 'other',
      known INTEGER NOT NULL DEFAULT 0,
      first_seen INTEGER NOT NULL,
      last_seen INTEGER NOT NULL,
      last_ip TEXT,
      last_host TEXT
    )''',
    '''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ts INTEGER NOT NULL,
      type TEXT NOT NULL,
      message TEXT NOT NULL,
      mac TEXT
    )''',
    'CREATE INDEX idx_events_ts ON events(ts DESC)',
    // days: bitmask Mon=1 .. Sun=64. Minutes since midnight; end < start spans midnight.
    '''CREATE TABLE schedules (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      mac TEXT NOT NULL,
      days INTEGER NOT NULL,
      start_min INTEGER NOT NULL,
      end_min INTEGER NOT NULL,
      enabled INTEGER NOT NULL DEFAULT 1
    )''',
    '''CREATE TABLE timed_blocks (
      mac TEXT PRIMARY KEY,
      until_ts INTEGER NOT NULL
    )''',
    // Last live payloads per data kind, shown read-only when the router is unreachable.
    '''CREATE TABLE snapshots (
      key TEXT PRIMARY KEY,
      json TEXT NOT NULL,
      ts INTEGER NOT NULL
    )''',
    '''CREATE TABLE kv (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )''',
  ];
}
