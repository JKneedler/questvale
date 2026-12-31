import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:sqflite/sqflite.dart';

// What one backup pass did.
class BackupResult {
  final List<String> uploaded;
  // Characters whose upload failed (offline, say); tried again next pass.
  final List<String> failed;
  // Characters another device now holds; this device stops uploading them.
  final List<String> holdLost;

  const BackupResult({
    this.uploaded = const [],
    this.failed = const [],
    this.holdLost = const [],
  });

  bool get ok => failed.isEmpty;
}

// Signed-in backups (vault: Cloud Sync, "Backups"): every real character
// this device holds is uploaded when its snapshot's hash differs from the
// last one that reached the account. Test characters and characters held
// elsewhere are never uploaded. Signed out, it does nothing.
class BackupService {
  // A slow or silent network counts as failed; the next pass retries.
  static const uploadTimeout = Duration(seconds: 30);

  final Database db;
  final CloudBackend backend;
  final DateTime Function() now;

  BackupService({
    required this.db,
    required this.backend,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  SyncRepository get _repo => SyncRepository(db: db);

  Future<List<String>> _realCharacterIds() async => [
        for (final row in await db.query('Characters',
            columns: ['id'], where: 'isTest = 0', orderBy: 'createdAt, rowid'))
          row['id'] as String,
      ];

  // Backs up every held real character that changed, and finishes any
  // cloud deletes left over from an offline delete.
  Future<BackupResult> backupChanged() async {
    final uid = await _repo.getAccountUid();
    if (uid == null) return const BackupResult();
    final deviceId = await _repo.getDeviceId();
    final uploaded = <String>[];
    final failed = <String>[];
    final holdLost = <String>[];

    await _retryCloudDeletes(uid);
    for (final id in await _realCharacterIds()) {
      final sync = await _repo.getCharacterSync(id);
      if (!sync.held) continue;
      final snapshot = await CharacterSnapshot.capture(db, id, now: now());
      if (snapshot.hash == sync.lastUploadedHash) continue;
      try {
        final record = await backend
            .upload(uid, snapshot, deviceId)
            .timeout(uploadTimeout);
        await _repo.saveCharacterSync(CharacterSync(
            characterId: id,
            lastUploadedHash: record.hash,
            lastUploadedAt: record.uploadedAt));
        uploaded.add(id);
      } on HoldLostException {
        await _repo.saveCharacterSync(CharacterSync(
            characterId: id,
            held: false,
            lastUploadedHash: sync.lastUploadedHash,
            lastUploadedAt: sync.lastUploadedAt));
        holdLost.add(id);
      } catch (_) {
        failed.add(id);
      }
    }
    return BackupResult(uploaded: uploaded, failed: failed, holdLost: holdLost);
  }

  // Held real characters with progress that hasn't reached the account:
  // what a sign-out would lose (vault: Accounts and Data Ownership,
  // "Signing out").
  Future<List<String>> unbackedCharacters() async {
    final unbacked = <String>[];
    for (final id in await _realCharacterIds()) {
      final sync = await _repo.getCharacterSync(id);
      if (!sync.held) continue;
      final hash = (await CharacterSnapshot.capture(db, id)).hash;
      if (hash != sync.lastUploadedHash) unbacked.add(id);
    }
    return unbacked;
  }

  // A real character was deleted while signed in: remove it from the
  // account too, so the next sign-in doesn't bring it back. If that fails
  // it's kept as pending and retried with every backup pass.
  Future<void> deleteFromAccount(String characterId) async {
    final uid = await _repo.getAccountUid();
    if (uid == null) return;
    try {
      await backend.deleteCharacter(uid, characterId);
    } catch (_) {
      final pending = await _repo.getPendingCloudDeletes();
      if (!pending.contains(characterId)) {
        await _repo.setPendingCloudDeletes([...pending, characterId]);
      }
    }
  }

  Future<void> _retryCloudDeletes(String uid) async {
    final pending = await _repo.getPendingCloudDeletes();
    if (pending.isEmpty) return;
    final left = <String>[];
    for (final id in pending) {
      try {
        await backend.deleteCharacter(uid, id);
      } catch (_) {
        left.add(id);
      }
    }
    await _repo.setPendingCloudDeletes(left);
  }
}
