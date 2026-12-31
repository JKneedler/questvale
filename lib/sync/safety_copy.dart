import 'package:path/path.dart';
import 'package:questvale/sync/platform/sync_platform.dart';
import 'package:sqflite/sqflite.dart';

// A one-file copy of the whole DB, taken before any step that overwrites or
// removes characters: a restore, a take-over or a sign-out (vault: Cloud
// Sync, "Build calls"). One copy, replaced each time.
class SafetyCopy {
  static const fileName = 'questvaledb.safety';

  static Future<String> defaultPath() async =>
      join(await getDatabasesPath(), fileName);

  // VACUUM INTO writes a consistent copy even while the DB is open. It
  // can't run inside a transaction, and it won't overwrite a file.
  static Future<void> make(Database db, String path) async {
    await SyncPlatform.deleteFileIfExists(path);
    await db.execute('VACUUM INTO ?', [path]);
  }
}
