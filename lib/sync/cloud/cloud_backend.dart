import 'package:questvale/sync/character_snapshot.dart';

// What the account knows about one character without downloading it: the
// Firestore record at users/{uid}/characters/{characterId} (vault: Cloud
// Sync). Name, class and level are copied from the snapshot so a character
// list can show them.
class CloudCharacter {
  final String id;
  final String name;
  final int characterClass;
  final int level;
  final int dbVersion;
  final String hash;
  final DateTime uploadedAt;
  // The device that holds the character; null if none does.
  final String? holderDeviceId;
  // Set by the holder when it has progress not yet uploaded (vault: Cloud
  // Sync, "Take-over").
  final DateTime? unsavedSince;

  const CloudCharacter({
    required this.id,
    required this.name,
    required this.characterClass,
    required this.level,
    required this.dbVersion,
    required this.hash,
    required this.uploadedAt,
    this.holderDeviceId,
    this.unsavedSince,
  });

  CloudCharacter copyWith({
    String? Function()? holderDeviceId,
    DateTime? Function()? unsavedSince,
  }) =>
      CloudCharacter(
        id: id,
        name: name,
        characterClass: characterClass,
        level: level,
        dbVersion: dbVersion,
        hash: hash,
        uploadedAt: uploadedAt,
        holderDeviceId:
            holderDeviceId == null ? this.holderDeviceId : holderDeviceId(),
        unsavedSince: unsavedSince == null ? this.unsavedSince : unsavedSince(),
      );

  // The record an upload of [snapshot] writes.
  factory CloudCharacter.fromSnapshot(CharacterSnapshot snapshot,
      {required String holderDeviceId, required DateTime uploadedAt}) {
    final row = snapshot.rows['Characters']!.single;
    return CloudCharacter(
      id: snapshot.characterId,
      name: row['name'] as String,
      characterClass: row['characterClass'] as int,
      level: row['level'] as int,
      dbVersion: snapshot.dbVersion,
      hash: snapshot.hash,
      uploadedAt: uploadedAt,
      holderDeviceId: holderDeviceId,
    );
  }
}

// Another device holds the character, so this one may not upload it.
class HoldLostException implements Exception {
  final String characterId;
  final String? holderDeviceId;
  const HoldLostException(this.characterId, this.holderDeviceId);

  @override
  String toString() =>
      'HoldLostException: $characterId is held by $holderDeviceId';
}

// The account's latest snapshot changed while a take-over was downloading
// it; the take-over starts again.
class HoldChangedException implements Exception {
  final String characterId;
  const HoldChangedException(this.characterId);

  @override
  String toString() => 'HoldChangedException: $characterId changed';
}

// The account's storage, behind an interface so sync logic is tested with
// an in-memory fake and Firebase stays in one class.
abstract class CloudBackend {
  Future<List<CloudCharacter>> listCharacters(String uid);

  // The latest snapshot of a character.
  Future<CharacterSnapshot> download(String uid, String characterId);

  // Uploads [snapshot] as the character's latest, keeping the one before
  // it, and records [deviceId] as the holder. Throws [HoldLostException]
  // if another device holds the character.
  Future<CloudCharacter> upload(
      String uid, CharacterSnapshot snapshot, String deviceId);

  // One character's record, or null if the account doesn't have it.
  Future<CloudCharacter?> getCharacter(String uid, String characterId);

  // Makes [deviceId] the character's holder and clears the "unsaved since"
  // stamp, which was about the old holder's progress (vault: Cloud Sync,
  // "Take-over"). With [expectHash], throws [HoldChangedException] if the
  // latest snapshot is no longer that one, so a take-over never claims a
  // character whose newer state it didn't download.
  Future<CloudCharacter> claimHold(
      String uid, String characterId, String deviceId,
      {String? expectHash});

  // The holder has progress not yet uploaded: stamps the record with
  // [since], unless it's already stamped. Throws [HoldLostException] if
  // another device holds the character.
  Future<void> markUnsaved(
      String uid, String characterId, String deviceId, DateTime since);

  // Removes a character and both its snapshots from the account (the
  // player deleted it). Deleting one that isn't there is fine.
  Future<void> deleteCharacter(String uid, String characterId);
}
