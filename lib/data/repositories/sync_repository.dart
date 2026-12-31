import 'package:questvale/data/models/app_setting.dart';
import 'package:questvale/data/models/character_sync.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

// This device's sync bookkeeping (vault: Cloud Sync): the device-wide ids
// and flags in AppSettings, and the per-character CharacterSync rows. All
// of it is device only and never goes into a snapshot.
class SyncRepository {
  final DatabaseExecutor db;

  SyncRepository({required this.db});

  Future<String> getProfileId() => _getOrCreateId(AppSetting.profileIdKey);

  Future<String> getDeviceId() => _getOrCreateId(AppSetting.deviceIdKey);

  Future<String?> getAccountUid() => _getSetting(AppSetting.accountUidKey);

  Future<void> setAccountUid(String? uid) => uid == null
      ? db.delete(AppSetting.tableName,
          where: '${AppSetting.keyColumnName} = ?',
          whereArgs: [AppSetting.accountUidKey])
      : _setSetting(AppSetting.accountUidKey, uid);

  Future<bool> getBackupNudgeShown() async =>
      await _getSetting(AppSetting.backupNudgeShownKey) == '1';

  Future<void> setBackupNudgeShown() =>
      _setSetting(AppSetting.backupNudgeShownKey, '1');

  Future<List<String>> getPendingCloudDeletes() async {
    final value = await _getSetting(AppSetting.pendingCloudDeletesKey);
    return value == null || value.isEmpty ? [] : value.split(',');
  }

  Future<void> setPendingCloudDeletes(List<String> ids) =>
      _setSetting(AppSetting.pendingCloudDeletesKey, ids.join(','));

  // Every CharacterSync row, by character id.
  Future<Map<String, CharacterSync>> getAllCharacterSync() async => {
        for (final row in await db.query(CharacterSync.tableName))
          row[CharacterSync.characterIdColumnName] as String:
              CharacterSync.fromMap(row),
      };

  // No row means never backed up from here, and held (a signed-out device
  // holds every character).
  Future<CharacterSync> getCharacterSync(String characterId) async {
    final rows = await db.query(CharacterSync.tableName,
        where: '${CharacterSync.characterIdColumnName} = ?',
        whereArgs: [characterId],
        limit: 1);
    return rows.isEmpty
        ? CharacterSync(characterId: characterId)
        : CharacterSync.fromMap(rows.first);
  }

  Future<void> saveCharacterSync(CharacterSync sync) =>
      db.insert(CharacterSync.tableName, sync.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> deleteCharacterSync(String characterId) =>
      db.delete(CharacterSync.tableName,
          where: '${CharacterSync.characterIdColumnName} = ?',
          whereArgs: [characterId]);

  Future<String> _getOrCreateId(String key) async {
    final existing = await _getSetting(key);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _setSetting(key, id);
    return id;
  }

  Future<String?> _getSetting(String key) async {
    final rows = await db.query(AppSetting.tableName,
        where: '${AppSetting.keyColumnName} = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty
        ? null
        : rows.first[AppSetting.valueColumnName] as String?;
  }

  Future<void> _setSetting(String key, String value) => db.insert(
        AppSetting.tableName,
        {AppSetting.keyColumnName: key, AppSetting.valueColumnName: value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
}
