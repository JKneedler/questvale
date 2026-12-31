import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/data/models/character_sync.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/backup_service.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/hold_service.dart';
import 'package:questvale/sync/sign_out.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'account_cubit_test.dart' show FakeAccountService;
import 'fake_cloud_backend.dart';
import 'sync_fixtures.dart';

const uid = 'uid-1';

void main() {
  sqfliteFfiInit();

  late Database db;
  late FakeCloudBackend cloud;

  setUp(() async {
    db = await freshDb();
    cloud = FakeCloudBackend();
  });
  tearDown(() => db.close());

  Future<void> signIn() => FirstSignIn(
          db: db,
          backend: cloud,
          restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi))
      .run(uid);

  BackupService backups() => BackupService(db: db, backend: cloud);

  group('BackupService', () {
    test('signed out, nothing is uploaded', () async {
      await fillCharacter(db, 'a', 'a-');
      final result = await backups().backupChanged();
      expect(result.uploaded, isEmpty);
      expect(cloud.records, isEmpty);
    });

    test('uploads only characters that changed', () async {
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 'b', 'b-');
      await signIn();
      expect((await backups().backupChanged()).uploaded, isEmpty);

      await db.update('Characters', {'gold': 7}, where: "id = 'b'");
      final result = await backups().backupChanged();
      expect(result.uploaded, ['b']);
      expect(
          (await cloud.download(uid, 'b')).rows['Characters']!.single['gold'],
          7);
      expect(await backups().unbackedCharacters(), isEmpty);
    });

    test('new characters go up; test characters never do', () async {
      await signIn();
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 't', 't-', isTest: true);
      expect((await backups().backupChanged()).uploaded, ['a']);
      expect(cloud.records[uid]!.keys, ['a']);
    });

    test('offline: the upload fails, is reported and retried', () async {
      await fillCharacter(db, 'a', 'a-');
      await signIn();
      await db.update('Characters', {'gold': 7}, where: "id = 'a'");
      cloud.offline = true;
      final failed = await backups().backupChanged();
      expect(failed.ok, isFalse);
      expect(await backups().unbackedCharacters(), ['a']);
      cloud.offline = false;
      expect((await backups().backupChanged()).uploaded, ['a']);
      expect(await backups().unbackedCharacters(), isEmpty);
    });

    test('a character another device took is no longer uploaded', () async {
      await fillCharacter(db, 'a', 'a-');
      await signIn();
      final snapshot = await cloud.download(uid, 'a');
      cloud.seed(uid, snapshot, holder: 'tablet');
      await db.update('Characters', {'gold': 7}, where: "id = 'a'");
      final result = await backups().backupChanged();
      expect(result.holdLost, ['a']);
      // The hold refresh that follows makes it a copy here.
      final refresh = await HoldService(
              db: db,
              backend: cloud,
              restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi))
          .refresh();
      expect([for (final l in refresh.lost) l.characterId], ['a']);
      expect(
          (await SyncRepository(db: db).getCharacterSync('a')).held, isFalse);
      expect(await backups().unbackedCharacters(), isEmpty,
          reason: 'not held here, so not this device\'s to lose');
    });

    test('a deleted character leaves the account, even after offline',
        () async {
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 'b', 'b-');
      await signIn();
      cloud.offline = true;
      await backups().deleteFromAccount('a');
      expect(await SyncRepository(db: db).getPendingCloudDeletes(), ['a']);
      cloud.offline = false;
      await backups().backupChanged();
      expect(cloud.records[uid]!.keys, ['b']);
      expect(await SyncRepository(db: db).getPendingCloudDeletes(), isEmpty);
    });
  });

  group('SignOutCleaner', () {
    test('removes real characters, keeps test ones and device settings',
        () async {
      await fillCharacter(db, 'a', 'a-');
      await fillCharacter(db, 't', 't-', isTest: true);
      await SyncRepository(db: db).setBackupNudgeShown();
      await signIn();
      final deletions = await SignOutCleaner(db: db).run();
      expect(deletions, hasLength(1));
      expect(deletions.single.reminderIds, ['a-rem']);
      expect((await db.query('Characters')).map((r) => r['id']), ['t']);
      final repo = SyncRepository(db: db);
      expect(await repo.getAccountUid(), isNull);
      expect(await repo.getBackupNudgeShown(), isTrue);
      expect(
          await db.query('CharacterSync', where: "characterId = 'a'"), isEmpty);
      expect(cloud.records[uid]!.keys, ['a'], reason: 'the account keeps it');
    });

    test('signing back in brings the characters back', () async {
      await fillCharacter(db, 'a', 'a-');
      await signIn();
      await SignOutCleaner(db: db).run();
      final result = await FirstSignIn(
              db: db,
              backend: cloud,
              restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi))
          .run(uid);
      expect(result.downloaded, ['a']);
      expect((await SyncRepository(db: db).getCharacterSync('a')).held, isTrue);
    });
  });

  group('AccountCubit backups and sign-out', () {
    late FakeAccountService auth;
    var deletionsSeen = <CharacterDeletion>[];

    AccountCubit cubit() => AccountCubit(
          db: db,
          accountService: auth,
          backend: cloud,
          restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi),
          onCharactersChanged: () async {},
          onSignedOut: (d) async => deletionsSeen = d,
          safetyCopyPath: () async => null,
        );

    setUp(() {
      auth = FakeAccountService();
      deletionsSeen = [];
    });

    test('backupNow uploads and records when', () async {
      await fillCharacter(db, 'a', 'a-');
      final c = cubit();
      await c.signIn(SignInProvider.google);
      expect(c.state.backedUpAt.keys, ['a']);
      await db.update('Characters', {'gold': 7}, where: "id = 'a'");
      cloud.clock = DateTime(2026, 12, 31, 13);
      await c.backupNow();
      expect(c.state.backedUpAt['a'], DateTime(2026, 12, 31, 13));
      expect(c.state.lastBackupFailed, isFalse);
      await c.close();
    });

    test('sign-out check: clean, then a warning when offline', () async {
      await fillCharacter(db, 'a', 'a-');
      final c = cubit();
      await c.signIn(SignInProvider.google);
      expect((await c.checkSignOut()).wouldLoseProgress, isFalse);

      await db.update('Characters', {'gold': 7}, where: "id = 'a'");
      cloud.offline = true;
      expect((await c.checkSignOut()).wouldLoseProgress, isTrue);
      expect(c.state.lastBackupFailed, isTrue);
      await c.close();
    });

    test('signing out clears the device and the account state', () async {
      await fillCharacter(db, 'a', 'a-');
      final c = cubit();
      await c.signIn(SignInProvider.google);
      await c.signOut();
      expect(c.state.signedIn, isFalse);
      expect(auth.current, isNull);
      expect(deletionsSeen, hasLength(1));
      expect(await db.query('Characters'), isEmpty);
      await c.close();
    });

    test('the nudge shows once, after a real quest clear, signed out',
        () async {
      final c = cubit();
      await c.questCleared(isTest: true);
      expect(c.state.showNudge, isFalse);
      await c.questCleared(isTest: false);
      expect(c.state.showNudge, isTrue);
      c.nudgeShown();
      await c.questCleared(isTest: false);
      expect(c.state.showNudge, isFalse, reason: 'never again');
      await c.close();
    });

    test('no nudge when signed in or without Firebase', () async {
      auth.available = false;
      final off = cubit();
      await off.questCleared(isTest: false);
      expect(off.state.showNudge, isFalse);
      await off.close();

      auth.available = true;
      final on = cubit();
      await on.signIn(SignInProvider.google);
      await on.questCleared(isTest: false);
      expect(on.state.showNudge, isFalse);
      expect(await SyncRepository(db: db).getBackupNudgeShown(), isFalse);
      await on.close();
    });
  });

  test('backedUpLabel', () {
    final now = DateTime(2026, 12, 31, 12);
    String l(Duration d) => backedUpLabel(now.subtract(d), now: now);
    expect(l(const Duration(seconds: 20)), 'Backed up just now');
    expect(l(const Duration(minutes: 3)), 'Backed up 3 min ago');
    expect(l(const Duration(hours: 5)), 'Backed up 5 h ago');
    expect(l(const Duration(days: 1, hours: 2)), 'Backed up yesterday');
    expect(l(const Duration(days: 4)), 'Backed up 4 days ago');
  });

  test('CharacterSync defaults to held', () {
    expect(const CharacterSync(characterId: 'x').held, isTrue);
  });
}
