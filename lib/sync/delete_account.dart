import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

// Delete my account (vault: Cloud Sync, "Delete my account"): the account's
// backups go, this device's characters stay, playable, as if it had never
// signed in.
class AccountDeleter {
  final Database db;
  final CloudBackend backend;
  final SnapshotRestorer restorer;
  final String? safetyCopyPath;

  AccountDeleter({
    required this.db,
    required this.backend,
    SnapshotRestorer? restorer,
    this.safetyCopyPath,
  }) : restorer = restorer ?? SnapshotRestorer();

  SyncRepository get _repo => SyncRepository(db: db);

  // Unlocks this device's copies of characters held elsewhere, first
  // bringing each up to the account's latest backup (best effort), then
  // deletes every character in the account. Throws if the account can't
  // be emptied; the caller keeps the sign-in so it can be tried again.
  // Returns the characters unlocked here.
  Future<List<String>> deleteCloud(String uid) async {
    final unlocked = <String>[];
    var safetyCopyTaken = false;
    for (final row in await db.query('Characters',
        columns: ['id'], where: 'isTest = 0', orderBy: 'createdAt, rowid')) {
      final id = row['id'] as String;
      if ((await _repo.getCharacterSync(id)).held) continue;
      try {
        final snapshot = await backend.download(uid, id);
        await restorer.restore(db, snapshot,
            safetyCopyPath: safetyCopyTaken ? null : safetyCopyPath);
        safetyCopyTaken = true;
      } catch (_) {
        // Offline or from a newer app: the copy here is kept as it is.
      }
      await _repo.saveCharacterSync(CharacterSync(characterId: id));
      unlocked.add(id);
    }
    for (final record in await backend.listCharacters(uid)) {
      await backend.deleteCharacter(uid, record.id);
    }
    return unlocked;
  }

  // The device forgets the account: every character held here, nothing
  // backed up, no link (vault: Cloud Sync, "Delete my account"). Also what
  // a device does when it finds its account gone.
  static Future<List<String>> forgetAccount(Database db) async {
    final repo = SyncRepository(db: db);
    final unlocked = [
      for (final e in (await repo.getAllCharacterSync()).entries)
        if (!e.value.held) e.key,
    ];
    await db.delete(CharacterSync.tableName);
    await repo.setAccountUid(null);
    await repo.setPendingCloudDeletes(const []);
    return unlocked;
  }
}
