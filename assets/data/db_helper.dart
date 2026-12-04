import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DbHelper {
  static Database? _db;

  static Future<Database> get db async {
    if (_db != null) return _db!;
    final path = join(await getDatabasesPath(), 'stat_partner.db');
    _db = await openDatabase(path, version: 1, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE leads(
        id TEXT PRIMARY KEY, clinic_name TEXT, owner_name TEXT, phone TEXT,
        address TEXT, lat REAL, lng REAL, specialty TEXT, source TEXT,
        stage TEXT, days_in_stage INTEGER, value REAL, quote_status TEXT,
        next_action TEXT, next_action_due TEXT, notes TEXT)''');
      await db.execute('''CREATE TABLE sync_queue(
        id TEXT PRIMARY KEY, op TEXT, payload TEXT, created_at TEXT,
        retries INTEGER DEFAULT 0, status TEXT DEFAULT 'PENDING')''');
      await db.execute('''CREATE TABLE photos(
        id TEXT PRIMARY KEY, lead_id TEXT, path TEXT, lat REAL, lng REAL,
        captured_at TEXT, uploaded INTEGER DEFAULT 0)''');
    });
    return _db!;
  }
}