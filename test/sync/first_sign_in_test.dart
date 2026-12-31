import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/character_unit.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_cloud_backend.dart';
import 'sync_fixtures.dart';

const uid = 'uid-1';

FirstSignIn _signIn(Database db, CloudBackend cloud) => FirstSignIn(
    db: db,
    backend: cloud,
    restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi));

Future<List<String>> _ids(Database db) async => [
      for (final r in await db.query('Characters', orderBy: 'id'))
        r['id'] as String
    ];

void main() {
  sqfliteFfiInit();

  test('an empty account gets every real character, never a test one',
      () async {
    final db = await freshDb();
    await fillCharacter(db, 'a', 'a-');
    await fillCharacter(db, 'b', 'b-');
    await fillCharacter(db, 't', 't-', isTest: true);
    final cloud = FakeCloudBackend();

    final result = await _signIn(db, cloud).run(uid);
    expect(result.uploaded, ['a', 'b']);
    expect(result.downloaded, isEmpty);
    expect(cloud.records[uid]!.keys, unorderedEquals(['a', 'b']));

    final repo = SyncRepository(db: db);
    final deviceId = await repo.getDeviceId();
    expect(cloud.records[uid]!['a']!.holderDeviceId, deviceId);
    final sync = await repo.getCharacterSync('a');
    expect(sync.held, isTrue);
    expect(
        sync.lastUploadedHash, (await CharacterSnapshot.capture(db, 'a')).hash);
    expect(await repo.getAccountUid(), uid);
    await db.close();
  });

  test('an empty device gets the account\'s characters, held elsewhere',
      () async {
    final phone = await freshDb();
    await fillCharacter(phone, 'a', 'a-');
    final cloud = FakeCloudBackend();
    await _signIn(phone, cloud).run(uid);

    final tablet = await freshDb();
    final result = await _signIn(tablet, cloud).run(uid);
    expect(result.downloaded, ['a']);
    expect(await CharacterUnit.read(tablet, 'a'),
        await CharacterUnit.read(phone, 'a'));
    final sync = await SyncRepository(db: tablet).getCharacterSync('a');
    expect(sync.held, isFalse, reason: 'the phone still holds it');
    await phone.close();
    await tablet.close();
  });

  test('both sides keep every character, even past five', () async {
    final source = await freshDb();
    final cloud = FakeCloudBackend();
    for (final id in ['c1', 'c2', 'c3']) {
      await fillCharacter(source, id, '$id-');
      cloud.seed(uid, await CharacterSnapshot.capture(source, id),
          holder: 'phone');
    }
    final db = await freshDb();
    for (final id in ['d1', 'd2', 'd3']) {
      await fillCharacter(db, id, '$id-');
    }
    final result = await _signIn(db, cloud).run(uid);
    expect(result.uploaded, ['d1', 'd2', 'd3']);
    expect(result.downloaded, unorderedEquals(['c1', 'c2', 'c3']));
    expect(await _ids(db), ['c1', 'c2', 'c3', 'd1', 'd2', 'd3']);
    expect(cloud.records[uid]!.length, 6);
    await source.close();
    await db.close();
  });

  group('the same character on both sides', () {
    test('same data: nothing moves', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-');
      final cloud = FakeCloudBackend()
        ..seed(uid, await CharacterSnapshot.capture(db, 'a'), holder: 'phone');
      final result = await _signIn(db, cloud).run(uid);
      expect(result.alreadyInSync, ['a']);
      expect(result.uploaded, isEmpty);
      expect(result.downloaded, isEmpty);
      await db.close();
    });

    test('different data held elsewhere: the account\'s copy wins', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-', gold: 500);
      final cloudCopy = await CharacterSnapshot.capture(db, 'a');
      await db.update('Characters', {'gold': 1}, where: "id = 'a'");
      final cloud = FakeCloudBackend()..seed(uid, cloudCopy, holder: 'phone');

      final result = await _signIn(db, cloud).run(uid);
      expect(result.downloaded, ['a']);
      expect((await db.query('Characters')).single['gold'], 500);
      await db.close();
    });

    test('different data held by nobody: this device\'s copy wins', () async {
      final db = await freshDb();
      await fillCharacter(db, 'a', 'a-', gold: 500);
      final cloudCopy = await CharacterSnapshot.capture(db, 'a');
      await db.update('Characters', {'gold': 1}, where: "id = 'a'");
      final cloud = FakeCloudBackend()..seed(uid, cloudCopy);

      final result = await _signIn(db, cloud).run(uid);
      expect(result.uploaded, ['a']);
      final back = await cloud.download(uid, 'a');
      expect(back.rows['Characters']!.single['gold'], 1);
      expect(cloud.previous['$uid/a'], isNotNull, reason: 'one kept back');
      await db.close();
    });
  });

  test('a character from a newer app stays in the account', () async {
    final source = await freshDb();
    await fillCharacter(source, 'a', 'a-');
    final s = await CharacterSnapshot.capture(source, 'a');
    final cloud = FakeCloudBackend()
      ..seed(
          uid,
          CharacterSnapshot(
              characterId: 'a',
              dbVersion: QuestvaleDB.version + 1,
              createdAt: s.createdAt,
              schema: s.schema,
              rows: s.rows),
          holder: 'phone');
    final db = await freshDb();
    final result = await _signIn(db, cloud).run(uid);
    expect(result.needsUpdate, ['a']);
    expect(await _ids(db), isEmpty);
    await source.close();
    await db.close();
  });

  test('another device\'s hold blocks an upload', () async {
    final db = await freshDb();
    await fillCharacter(db, 'a', 'a-');
    final cloud = FakeCloudBackend();
    final snapshot = await CharacterSnapshot.capture(db, 'a');
    await cloud.upload(uid, snapshot, 'phone');
    expect(() => cloud.upload(uid, snapshot, 'tablet'),
        throwsA(isA<HoldLostException>()));
    await db.close();
  });
}
