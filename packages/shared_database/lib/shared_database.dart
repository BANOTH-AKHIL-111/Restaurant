import 'dart:convert';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class LocalStore {
  late final Future<Database> database = _open();
  Future<Database> _open() async => openDatabase(
    join(await getDatabasesPath(), 'restaurant.db'),
    version: 1,
    onCreate: (db, _) async {
      await db.execute(
        'create table cache(user text primary key, body text not null)',
      );
      await db.execute(
        'create table queue(seq integer primary key autoincrement, user text not null, op text unique not null, action text not null, payload text not null, error text)',
      );
    },
  );
  Future<void> save(String user, Map data) async => (await database).insert(
    'cache',
    {'user': user, 'body': jsonEncode(data)},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
  Future<Map<String, dynamic>?> load(String user) async {
    final rows = await (await database).query(
      'cache',
      where: 'user=?',
      whereArgs: [user],
    );
    return rows.isEmpty ? null : jsonDecode(rows.first['body'] as String);
  }

  Future<void> forget(String user) async {
    await (await database).delete('cache', where: 'user=?', whereArgs: [user]);
  }

  Future<void> enqueue(String user, String op, String action, Map data) async {
    await (await database).insert('queue', {
      'user': user,
      'op': op,
      'action': action,
      'payload': jsonEncode(data),
    });
  }

  Future<List<Map<String, Object?>>> queue(String user) async =>
      (await database).query(
        'queue',
        where: 'user=?',
        whereArgs: [user],
        orderBy: 'seq',
      );
  Future<void> acknowledge(String user, String op) async {
    await (await database).delete(
      'queue',
      where: 'user=? and op=?',
      whereArgs: [user, op],
    );
  }

  Future<void> conflict(String user, String op, String reason) async {
    await (await database).update(
      'queue',
      {'error': reason},
      where: 'user=? and op=?',
      whereArgs: [user, op],
    );
  }
}
