import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';

// An account in memory. Snapshots are kept as the encoded file, so the
// gzip/JSON path runs as it would against Storage.
class FakeCloudBackend implements CloudBackend {
  final records = <String, Map<String, CloudCharacter>>{};
  final latest = <String, List<int>>{};
  final previous = <String, List<int>>{};
  DateTime clock = DateTime(2026, 12, 31, 12);

  String _key(String uid, String id) => '$uid/$id';

  @override
  Future<List<CloudCharacter>> listCharacters(String uid) async {
    if (offline) throw Exception('offline');
    return (records[uid] ?? const {}).values.toList();
  }

  @override
  Future<CharacterSnapshot> download(String uid, String characterId) async {
    if (offline) throw Exception('offline');
    return CharacterSnapshot.decode(latest[_key(uid, characterId)]!);
  }

  @override
  Future<CloudCharacter> upload(
      String uid, CharacterSnapshot snapshot, String deviceId) async {
    if (offline) throw Exception('offline');
    final existing = records[uid]?[snapshot.characterId];
    if (existing?.holderDeviceId != null &&
        existing!.holderDeviceId != deviceId) {
      throw HoldLostException(snapshot.characterId, existing.holderDeviceId);
    }
    final key = _key(uid, snapshot.characterId);
    if (latest[key] != null) previous[key] = latest[key]!;
    latest[key] = snapshot.encode();
    final record = CloudCharacter.fromSnapshot(snapshot,
        holderDeviceId: deviceId, uploadedAt: clock);
    (records[uid] ??= {})[snapshot.characterId] = record;
    return record;
  }

  // Set to make every call fail, as if offline.
  bool offline = false;

  @override
  Future<void> deleteCharacter(String uid, String characterId) async {
    if (offline) throw Exception('offline');
    records[uid]?.remove(characterId);
    latest.remove(_key(uid, characterId));
    previous.remove(_key(uid, characterId));
  }

  @override
  Future<CloudCharacter?> getCharacter(String uid, String characterId) async {
    if (offline) throw Exception('offline');
    return records[uid]?[characterId];
  }

  @override
  Future<CloudCharacter> claimHold(
      String uid, String characterId, String deviceId,
      {String? expectHash}) async {
    if (offline) throw Exception('offline');
    final record = records[uid]?[characterId];
    if (record == null) {
      throw SnapshotException('No backup of $characterId');
    }
    if (expectHash != null && record.hash != expectHash) {
      throw HoldChangedException(characterId);
    }
    final claimed = record.copyWith(
        holderDeviceId: () => deviceId, unsavedSince: () => null);
    records[uid]![characterId] = claimed;
    return claimed;
  }

  @override
  Future<void> markUnsaved(
      String uid, String characterId, String deviceId, DateTime since) async {
    if (offline) throw Exception('offline');
    final record = records[uid]?[characterId];
    if (record == null) return;
    if (record.holderDeviceId != null && record.holderDeviceId != deviceId) {
      throw HoldLostException(characterId, record.holderDeviceId);
    }
    if (record.unsavedSince != null) return;
    records[uid]![characterId] = record.copyWith(unsavedSince: () => since);
  }

  // Puts a snapshot in the account as if [deviceId] had uploaded it.
  void seed(String uid, CharacterSnapshot snapshot, {String? holder}) {
    latest[_key(uid, snapshot.characterId)] = snapshot.encode();
    final record = CloudCharacter.fromSnapshot(snapshot,
        holderDeviceId: holder ?? 'other-device', uploadedAt: clock);
    (records[uid] ??= {})[snapshot.characterId] = CloudCharacter(
      id: record.id,
      name: record.name,
      characterClass: record.characterClass,
      level: record.level,
      dbVersion: record.dbVersion,
      hash: record.hash,
      uploadedAt: record.uploadedAt,
      holderDeviceId: holder,
    );
  }
}
