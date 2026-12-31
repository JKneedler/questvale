import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

// What a first sign-in did, for the summary toast.
class FirstSignInResult {
  final List<String> uploaded;
  final List<String> downloaded;
  // Characters already the same on both sides.
  final List<String> alreadyInSync;
  // Account characters from a newer app, left in the account.
  final List<String> needsUpdate;

  const FirstSignInResult({
    this.uploaded = const [],
    this.downloaded = const [],
    this.alreadyInSync = const [],
    this.needsUpdate = const [],
  });
}

// Joins this device's real characters with the account's (vault: Accounts
// and Data Ownership, "First sign-in"): every character ends up on both
// sides and nothing is deleted. Test characters never leave the device.
//
// The same id on both sides can only happen if a sign-out didn't finish
// clearing the device. Same data: nothing to do. Different data: the
// holder wins (vault: Cloud Sync, "Build calls"); if this device holds it
// or nobody does, this device's copy is uploaded, otherwise the account's
// copy replaces it, after the safety copy.
class FirstSignIn {
  final Database db;
  final CloudBackend backend;
  final SnapshotRestorer restorer;
  final String? safetyCopyPath;
  final DateTime Function() now;

  FirstSignIn({
    required this.db,
    required this.backend,
    SnapshotRestorer? restorer,
    this.safetyCopyPath,
    DateTime Function()? now,
  })  : restorer = restorer ?? SnapshotRestorer(),
        now = now ?? DateTime.now;

  Future<FirstSignInResult> run(String uid) async {
    final repo = SyncRepository(db: db);
    final deviceId = await repo.getDeviceId();
    final cloud = {
      for (final c in await backend.listCharacters(uid)) c.id: c,
    };
    final local = [
      for (final row in await db.query('Characters',
          columns: ['id'], where: 'isTest = 0', orderBy: 'createdAt, rowid'))
        row['id'] as String,
    ];

    final uploaded = <String>[];
    final downloaded = <String>[];
    final inSync = <String>[];
    final needsUpdate = <String>[];
    var safetyCopyTaken = false;

    Future<void> upload(String id) async {
      final snapshot = await CharacterSnapshot.capture(db, id, now: now());
      final record = await backend.upload(uid, snapshot, deviceId);
      await repo.saveCharacterSync(CharacterSync(
          characterId: id,
          held: true,
          lastUploadedHash: record.hash,
          lastUploadedAt: record.uploadedAt));
      uploaded.add(id);
    }

    Future<void> download(CloudCharacter record) async {
      if (record.dbVersion > restorer.appVersion) {
        needsUpdate.add(record.id);
        return;
      }
      final snapshot = await backend.download(uid, record.id);
      await restorer.restore(db, snapshot,
          safetyCopyPath: safetyCopyTaken ? null : safetyCopyPath);
      safetyCopyTaken = true;
      await repo.saveCharacterSync(CharacterSync(
          characterId: record.id,
          held: record.holderDeviceId == null ||
              record.holderDeviceId == deviceId,
          lastUploadedHash: record.hash,
          lastUploadedAt: record.uploadedAt));
      downloaded.add(record.id);
    }

    for (final id in local) {
      final record = cloud[id];
      if (record == null) {
        await upload(id);
        continue;
      }
      final mine = await CharacterSnapshot.capture(db, id, now: now());
      if (mine.hash == record.hash) {
        await repo.saveCharacterSync(CharacterSync(
            characterId: id,
            held: record.holderDeviceId == null ||
                record.holderDeviceId == deviceId,
            lastUploadedHash: record.hash,
            lastUploadedAt: record.uploadedAt));
        inSync.add(id);
      } else if (record.holderDeviceId == null ||
          record.holderDeviceId == deviceId) {
        await upload(id);
      } else {
        await download(record);
      }
    }
    for (final record in cloud.values) {
      if (!local.contains(record.id)) await download(record);
    }

    await repo.setAccountUid(uid);
    return FirstSignInResult(
      uploaded: uploaded,
      downloaded: downloaded,
      alreadyInSync: inSync,
      needsUpdate: needsUpdate,
    );
  }
}
