import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';

// The account in Firebase (vault: Cloud Sync, "Backend"):
// - Firestore users/{uid}/characters/{characterId}: the CloudCharacter
//   record, plus which of the two snapshot slots is the latest.
// - Storage users/{uid}/characters/{characterId}/{a|b}.json.gz: the latest
//   snapshot and the one before it. An upload writes the slot that isn't
//   the latest, then flips the record in a transaction, so a failed upload
//   never touches the latest copy.
// Security rules (firebase/) let only the signed-in owner read or write.
class FirebaseCloudBackend implements CloudBackend {
  final FirebaseFirestore firestore;
  final FirebaseStorage storage;

  FirebaseCloudBackend({FirebaseFirestore? firestore, FirebaseStorage? storage})
      : firestore = firestore ?? FirebaseFirestore.instance,
        storage = storage ?? FirebaseStorage.instance {
    // Offline must fail fast, not retry for the SDK's default 10 minutes:
    // a backup pass, the sign-out check and sign-in wait on these.
    this.storage
      ..setMaxUploadRetryTime(retryTime)
      ..setMaxDownloadRetryTime(retryTime)
      ..setMaxOperationRetryTime(retryTime);
  }

  static const retryTime = Duration(seconds: 15);

  // Reads go to the server, never Firestore's offline cache, so an offline
  // device can't mistake a stale record for the account's current one.
  static const _server = GetOptions(source: Source.server);

  static const _slotField = 'slot';
  // Snapshots are tens of KB; this only guards against a runaway file.
  static const _maxDownloadBytes = 20 * 1024 * 1024;

  CollectionReference<Map<String, dynamic>> _characters(String uid) =>
      firestore.collection('users').doc(uid).collection('characters');

  Reference _file(String uid, String characterId, String slot) =>
      storage.ref('users/$uid/characters/$characterId/$slot.json.gz');

  @override
  Future<List<CloudCharacter>> listCharacters(String uid) async {
    final docs = await _characters(uid).get(_server);
    return [for (final doc in docs.docs) _fromDoc(doc.id, doc.data())];
  }

  @override
  Future<CharacterSnapshot> download(String uid, String characterId) async {
    final doc = await _characters(uid).doc(characterId).get(_server);
    final slot = doc.data()?[_slotField] as String?;
    if (slot == null) {
      throw SnapshotException('No backup of $characterId in the account');
    }
    final bytes =
        await _file(uid, characterId, slot).getData(_maxDownloadBytes);
    if (bytes == null) {
      throw SnapshotException('The backup of $characterId is missing');
    }
    return CharacterSnapshot.decode(bytes);
  }

  @override
  Future<CloudCharacter> upload(
      String uid, CharacterSnapshot snapshot, String deviceId) async {
    final ref = _characters(uid).doc(snapshot.characterId);
    final before = (await ref.get(_server)).data();
    _checkHold(snapshot.characterId, before, deviceId);
    final slot = before?[_slotField] == 'a' ? 'b' : 'a';

    await _file(uid, snapshot.characterId, slot).putData(
      Uint8List.fromList(snapshot.encode()),
      SettableMetadata(contentType: 'application/gzip'),
    );

    final record = CloudCharacter.fromSnapshot(snapshot,
        holderDeviceId: deviceId, uploadedAt: DateTime.now());
    await firestore.runTransaction((txn) async {
      final now = await txn.get(ref);
      _checkHold(snapshot.characterId, now.data(), deviceId);
      txn.set(ref, {..._toDoc(record), _slotField: slot});
    });
    return record;
  }

  @override
  Future<CloudCharacter?> getCharacter(String uid, String characterId) async {
    final doc = await _characters(uid).doc(characterId).get(_server);
    final data = doc.data();
    return data == null ? null : _fromDoc(characterId, data);
  }

  @override
  Future<CloudCharacter> claimHold(
      String uid, String characterId, String deviceId,
      {String? expectHash}) {
    final ref = _characters(uid).doc(characterId);
    return firestore.runTransaction((txn) async {
      final data = (await txn.get(ref)).data();
      if (data == null) {
        throw SnapshotException('No backup of $characterId in the account');
      }
      if (expectHash != null && data['hash'] != expectHash) {
        throw HoldChangedException(characterId);
      }
      txn.update(ref, {'holderDeviceId': deviceId, 'unsavedSince': null});
      return _fromDoc(characterId, data)
          .copyWith(holderDeviceId: () => deviceId, unsavedSince: () => null);
    });
  }

  @override
  Future<void> markUnsaved(
      String uid, String characterId, String deviceId, DateTime since) {
    final ref = _characters(uid).doc(characterId);
    return firestore.runTransaction((txn) async {
      final data = (await txn.get(ref)).data();
      // Never uploaded: nothing in the account for another device to take.
      if (data == null) return;
      _checkHold(characterId, data, deviceId);
      if (data['unsavedSince'] != null) return;
      txn.update(ref, {'unsavedSince': since.millisecondsSinceEpoch});
    });
  }

  @override
  Future<void> deleteCharacter(String uid, String characterId) async {
    for (final slot in const ['a', 'b']) {
      try {
        await _file(uid, characterId, slot).delete();
      } on FirebaseException catch (e) {
        if (e.code != 'object-not-found') rethrow;
      }
    }
    await _characters(uid).doc(characterId).delete();
  }

  static void _checkHold(
      String characterId, Map<String, dynamic>? doc, String deviceId) {
    final holder = doc?['holderDeviceId'] as String?;
    if (holder != null && holder != deviceId) {
      throw HoldLostException(characterId, holder);
    }
  }

  static Map<String, Object?> _toDoc(CloudCharacter c) => {
        'name': c.name,
        'characterClass': c.characterClass,
        'level': c.level,
        'dbVersion': c.dbVersion,
        'hash': c.hash,
        'uploadedAt': c.uploadedAt.millisecondsSinceEpoch,
        'holderDeviceId': c.holderDeviceId,
        'unsavedSince': c.unsavedSince?.millisecondsSinceEpoch,
      };

  static CloudCharacter _fromDoc(String id, Map<String, dynamic> d) =>
      CloudCharacter(
        id: id,
        name: d['name'] as String,
        characterClass: d['characterClass'] as int,
        level: d['level'] as int,
        dbVersion: d['dbVersion'] as int,
        hash: d['hash'] as String,
        uploadedAt: DateTime.fromMillisecondsSinceEpoch(d['uploadedAt'] as int),
        holderDeviceId: d['holderDeviceId'] as String?,
        unsavedSince: d['unsavedSince'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(d['unsavedSince'] as int),
      );
}
