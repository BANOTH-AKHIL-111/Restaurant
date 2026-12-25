import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_database/shared_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'durable operations retain identity, conflicts and user isolation across restart',
    () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final directory = await Directory.systemTemp.createTemp(
        'restaurant_queue',
      );
      await databaseFactory.setDatabasesPath(directory.path);
      final first = LocalStore();
      await first.save('waiter-a', {'menu_items': []});
      await first.enqueue('waiter-a', 'op-1', 'pay', {
        'order_id': 'order',
        'cash': 30000,
        'online': 32000,
      });
      await first.enqueue('waiter-b', 'op-2', 'order', {'kind': 'takeaway'});
      await (await first.database).close();
      final restarted = LocalStore();
      expect((await restarted.queue('waiter-a')).single['op'], 'op-1');
      expect(await restarted.load('waiter-b'), isNull);
      await restarted.conflict('waiter-a', 'op-1', 'Order changed');
      expect(
        (await restarted.queue('waiter-a')).single['error'],
        'Order changed',
      );
      await restarted.acknowledge('waiter-b', 'op-1');
      expect((await restarted.queue('waiter-a')).length, 1);
      await restarted.acknowledge('waiter-a', 'op-1');
      expect(await restarted.queue('waiter-a'), isEmpty);
      expect((await restarted.queue('waiter-b')).length, 1);
      await (await restarted.database).close();
      await directory.delete(recursive: true);
    },
  );
}
