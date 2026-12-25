import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fixtures reconstruct old schemas on a live connection. Real migrations open
/// a new connection, where temporary capture triggers no longer exist.
Future<void> prepareLegacySchema(Database db) async {
  for (final row in await db.rawQuery(
    "SELECT name FROM sqlite_temp_master WHERE type = 'trigger' AND name LIKE 'undo_%'",
  )) {
    await db.execute('DROP TRIGGER "${row['name']}"');
  }
  await db.execute('DROP TABLE undo_actions');
}
