import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:doctogp/core/database/db_helper.dart';
import '../../core/api/dio_client.dart';
import 'package:sqflite/sqflite.dart';

class SyncService {
  static final _uuid = const Uuid();

  /// Queue any operation for later replay.
  static Future<void> enqueue(String op, Map<String, dynamic> payload) async {
    final db = await DbHelper.db;
    await db.insert('sync_queue', {
      'id': _uuid.v4(), 'op': op, 'payload': jsonEncode(payload),
      'created_at': DateTime.now().toIso8601String(),
    });
    _trySync();
  }

  static Future<void> _trySync() async {
    final conn = await Connectivity().checkConnectivity();
    if (conn == ConnectivityResult.none) return;
    await flush();
  }

  static Future<void> flush() async {
    final db = await DbHelper.db;
    final rows = await db.query('sync_queue', where: "status = 'PENDING'", orderBy: 'created_at');
    for (final row in rows) {
      try {
        final payload = jsonDecode(row['payload'] as String);
        await DioClient.instance.post(row['op'] as String, data: payload);
        await db.delete('sync_queue', where: 'id = ?', whereArgs: [row['id']]);
      } catch (e) {
        await db.update('sync_queue', {'retries': (row['retries'] as int) + 1},
            where: 'id = ?', whereArgs: [row['id']]);
      }
    }
  }

  static Future<int> pendingCount() async {
    final db = await DbHelper.db;
    final r = await db.rawQuery("SELECT COUNT(*) c FROM sync_queue WHERE status='PENDING'");
    return Sqflite.firstIntValue(r) ?? 0;
  }
}