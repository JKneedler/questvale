import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

// A character another device took over while this one held it.
class LostHold {
  final String characterId;
  final String name;
  // This device had progress the account never got: it's replaced. The
  // time is its last backup (null if it never had one).
  final bool hadUnsavedProgress;
  final DateTime? lastBackupAt;
  // Its notifications on this device, to cancel.
  final CharacterDeletion notifications;

  const LostHold({
    required this.characterId,
    required this.name,
    required this.hadUnsavedProgress,
    required this.lastBackupAt,
    required this.notifications,
  });
}

// What one hold refresh changed on this device.
class HoldRefresh {
  final List<LostHold> lost;
  // Characters deleted on their holding device; their copy here is gone.
  final List<CharacterDeletion> removed;
  // Characters made on another device, now here as copies.
  final List<String> added;
  // Account characters from a newer app, which this one can't open.
  final List<CloudCharacter> needsUpdate;

  const HoldRefresh({
    this.lost = const [],
    this.removed = const [],
    this.added = const [],
    this.needsUpdate = const [],
  });

  bool get changedCharacters =>
      lost.isNotEmpty || removed.isNotEmpty || added.isNotEmpty;
}

// The other device holds the character and may have progress since
// [unsavedSince] that hasn't reached the account; the take-over sheet
// warns about it (vault: Cloud Sync, "Take-over").
class TakeOverInfo {
  final CloudCharacter record;
  final bool needsUpdate;

  const TakeOverInfo({required this.record, required this.needsUpdate});

  DateTime? get unsavedSince => record.unsavedSince;
}

// One device holds a character at a time (vault: Accounts and Data
// Ownership, "Two devices"; Cloud Sync, "Take-over"):
// - [refresh] reads the account's records and brings this device in line:
//   characters taken over elsewhere become copies here, characters made
//   elsewhere arrive as copies, characters deleted by their holder go.
// - [takeOver] makes this device the holder and restores the latest
//   snapshot, which the game then reconciles as if the player had been
//   away since it was uploaded.
// - [stampUnsaved] tells the account this device has progress it hasn't
//   uploaded yet, so a take-over elsewhere can warn first.
class HoldService {
  final Database db;
  final CloudBackend backend;
  final SnapshotRestorer restorer;
  final String? safetyCopyPath;
  final DateTime Function() now;

  HoldService({
    required this.db,
    required this.backend,
    SnapshotRestorer? restorer,
    this.safetyCopyPath,
    DateTime Function()? now,
  })  : restorer = restorer ?? SnapshotRestorer(),
        now = now ?? DateTime.now;

  SyncRepository get _repo => SyncRepository(db: db);

  Future<Map<String, String>> _realCharacters() async => {
        for (final row in await db.query('Characters',
            columns: ['id', 'name'],
            where: 'isTest = 0',
            orderBy: 'createdAt, rowid'))
          row['id'] as String: row['name'] as String,
      };

  Future<HoldRefresh> refresh() async {
    final uid = await _repo.getAccountUid();
    if (uid == null) return const HoldRefresh();
    final deviceId = await _repo.getDeviceId();
    final cloud = {
      for (final c in await backend.listCharacters(uid)) c.id: c,
    };
    final pendingDeletes = (await _repo.getPendingCloudDeletes()).toSet();
    final local = await _realCharacters();
    final characters = CharacterRepository(db: db);

    final lost = <LostHold>[];
    final removed = <CharacterDeletion>[];
    final added = <String>[];
    final needsUpdate = <CloudCharacter>[];
    var safetyCopyTaken = false;

    for (final entry in local.entries) {
      final id = entry.key;
      final sync = await _repo.getCharacterSync(id);
      final record = cloud[id];
      if (record == null) {
        // Not in the account: a copy here means its holder deleted it. A
        // held one just hasn't been uploaded yet, and the next backup will.
        if (!sync.held) removed.add(await characters.deleteCharacter(id));
        continue;
      }
      final holder = record.holderDeviceId;
      if (sync.held && holder != null && holder != deviceId) {
        final hash = (await CharacterSnapshot.capture(db, id)).hash;
        await _repo.saveCharacterSync(CharacterSync(
            characterId: id,
            held: false,
            lastUploadedHash: sync.lastUploadedHash,
            lastUploadedAt: sync.lastUploadedAt));
        lost.add(LostHold(
          characterId: id,
          name: entry.value,
          hadUnsavedProgress: hash != sync.lastUploadedHash,
          lastBackupAt: sync.lastUploadedAt,
          notifications: await characters.notificationIds(id),
        ));
      } else if (sync.held && holder == null) {
        // Nobody holds it (it was only ever restored): claim it, so a
        // second device asks before playing it too.
        try {
          await backend.claimHold(uid, id, deviceId);
        } catch (_) {}
      }
    }

    for (final record in cloud.values) {
      if (local.containsKey(record.id) || pendingDeletes.contains(record.id)) {
        continue;
      }
      if (record.dbVersion > restorer.appVersion) {
        needsUpdate.add(record);
        continue;
      }
      final snapshot = await backend.download(uid, record.id);
      await restorer.restore(db, snapshot,
          safetyCopyPath: safetyCopyTaken ? null : safetyCopyPath);
      safetyCopyTaken = true;
      final mine =
          record.holderDeviceId == null || record.holderDeviceId == deviceId;
      await _repo.saveCharacterSync(CharacterSync(
          characterId: record.id,
          held: mine,
          lastUploadedHash: record.hash,
          lastUploadedAt: record.uploadedAt));
      if (mine && record.holderDeviceId == null) {
        try {
          await backend.claimHold(uid, record.id, deviceId);
        } catch (_) {}
      }
      added.add(record.id);
    }

    return HoldRefresh(
        lost: lost, removed: removed, added: added, needsUpdate: needsUpdate);
  }

  // What the take-over sheet needs: the account's record of the character.
  Future<TakeOverInfo> takeOverInfo(String characterId) async {
    final uid = await _requireUid();
    final record = await backend.getCharacter(uid, characterId);
    if (record == null) {
      throw SnapshotException('No backup of $characterId in the account');
    }
    return TakeOverInfo(
        record: record, needsUpdate: record.dbVersion > restorer.appVersion);
  }

  // Makes this device the character's holder and restores its latest
  // snapshot, after the safety copy. The snapshot is downloaded first and
  // the hold claimed only if it's still the latest; if the other device
  // uploaded in between, it starts again. If anything fails, this device
  // still doesn't hold the character, so trying again is safe.
  Future<void> takeOver(String characterId) async {
    final uid = await _requireUid();
    final deviceId = await _repo.getDeviceId();
    for (var attempt = 0;; attempt++) {
      final record = await backend.getCharacter(uid, characterId);
      if (record == null) {
        throw SnapshotException('No backup of $characterId in the account');
      }
      if (record.dbVersion > restorer.appVersion) {
        throw SnapshotTooNewException(record.dbVersion);
      }
      final snapshot = await backend.download(uid, characterId);
      try {
        await backend.claimHold(uid, characterId, deviceId,
            expectHash: snapshot.hash);
      } on HoldChangedException {
        if (attempt >= 2) rethrow;
        continue;
      }
      await restorer.restore(db, snapshot, safetyCopyPath: safetyCopyPath);
      await _repo.saveCharacterSync(CharacterSync(
          characterId: characterId,
          held: true,
          lastUploadedHash: snapshot.hash,
          lastUploadedAt: record.uploadedAt));
      return;
    }
  }

  // Held real characters with progress the account doesn't have yet get
  // the "unsaved since" stamp, once per stretch of changes ([stamped]
  // remembers which; the caller clears an id once it's uploaded). Returns
  // the characters it found held by another device.
  Future<List<String>> stampUnsaved(Set<String> stamped) async {
    final uid = await _repo.getAccountUid();
    if (uid == null) return const [];
    final deviceId = await _repo.getDeviceId();
    final holdLost = <String>[];
    for (final id in (await _realCharacters()).keys) {
      if (stamped.contains(id)) continue;
      final sync = await _repo.getCharacterSync(id);
      if (!sync.held || sync.lastUploadedHash == null) continue;
      final hash = (await CharacterSnapshot.capture(db, id)).hash;
      if (hash == sync.lastUploadedHash) continue;
      try {
        await backend.markUnsaved(uid, id, deviceId, now());
        stamped.add(id);
      } on HoldLostException {
        holdLost.add(id);
      } catch (_) {
        // Offline: try again on the next tick.
      }
    }
    return holdLost;
  }

  Future<String> _requireUid() async {
    final uid = await _repo.getAccountUid();
    if (uid == null) throw StateError('Not signed in');
    return uid;
  }
}
