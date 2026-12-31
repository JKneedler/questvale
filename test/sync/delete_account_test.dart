import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/backup_service.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/hold_service.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'account_cubit_test.dart' show FakeAccountService;
import 'fake_cloud_backend.dart';
import 'sync_fixtures.dart';

const uid = 'uid-1';

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

// Delete my account (vault: Cloud Sync, "Delete my account").
void main() {
  sqfliteFfiInit();

  late Database db;
  late FakeCloudBackend cloud;
  late FakeAccountService auth;
  late List<String> arrived;

  SnapshotRestorer restorer() =>
      SnapshotRestorer(scratchFactory: databaseFactoryFfi);

  AccountCubit makeCubit() => AccountCubit(
        db: db,
        accountService: auth,
        backend: cloud,
        restorer: restorer(),
        onCharactersChanged: () async {},
        onHeldArrived: (ids) async => arrived.addAll(ids),
        safetyCopyPath: () async => null,
      );

  Future<int> gold(Database db, String id) async =>
      (await db.query('Characters', where: 'id = ?', whereArgs: [id]))
          .single['gold'] as int;

  setUp(() async {
    db = await freshDb();
    cloud = FakeCloudBackend();
    auth = FakeAccountService();
    arrived = [];
  });
  tearDown(() => db.close());

  test('deletes the account\'s backups and keeps the device\'s characters',
      () async {
    await fillCharacter(db, 'a', 'a-');
    await fillCharacter(db, 'b', 'b-');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    expect(cloud.records[uid]!.keys, hasLength(2));

    await cubit.deleteAccount();
    expect(cloud.records[uid], isEmpty);
    expect(cloud.latest, isEmpty);
    expect(auth.current, isNull);
    expect(cubit.state.signedIn, isFalse);
    expect(cubit.state.message, startsWith('Your account is deleted'));

    final repo = SyncRepository(db: db);
    expect(await repo.getAccountUid(), isNull);
    expect(await repo.getAllCharacterSync(), isEmpty);
    expect((await db.query('Characters')).length, 2);
    await cubit.close();
  });

  test('a copy held elsewhere is brought up to date, then unlocked', () async {
    final tablet = await freshDb();
    await fillCharacter(tablet, 'a', 'a-');
    await FirstSignIn(db: tablet, backend: cloud, restorer: restorer())
        .run(uid);
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    expect((await SyncRepository(db: db).getCharacterSync('a')).held, isFalse);

    await tablet.update('Characters', {'gold': 999}, where: "id = 'a'");
    await BackupService(db: tablet, backend: cloud).backupChanged();

    await cubit.deleteAccount();
    expect(await gold(db, 'a'), 999);
    expect((await SyncRepository(db: db).getCharacterSync('a')).held, isTrue);
    expect(arrived, ['a'], reason: 'its reminders are scheduled here now');

    // The tablet finds the account gone on its next launch and unlocks.
    final tabletRepo = SyncRepository(db: tablet);
    expect(await tabletRepo.getAccountUid(), uid);
    final tabletCubit = AccountCubit(
      db: tablet,
      accountService: FakeAccountService(),
      backend: cloud,
      restorer: restorer(),
      onCharactersChanged: () async {},
      safetyCopyPath: () async => null,
    );
    await _settle();
    expect(await tabletRepo.getAccountUid(), isNull);
    expect(tabletCubit.state.message, startsWith('Your account is no longer'));
    await tabletCubit.close();
    await tablet.close();
    await cubit.close();
  });

  test('backing out of the confirmation changes nothing', () async {
    await fillCharacter(db, 'a', 'a-');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    auth.cancelReauth = true;
    await cubit.deleteAccount();
    expect(cubit.state.signedIn, isTrue);
    expect(cubit.state.message, isNull);
    expect(cloud.records[uid]!.keys, ['a']);
    await cubit.close();
  });

  test('offline, it stays signed in and can be tried again', () async {
    await fillCharacter(db, 'a', 'a-');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    cloud.offline = true;
    await cubit.deleteAccount();
    expect(cubit.state.signedIn, isTrue);
    expect(cubit.state.message, startsWith('Couldn\'t delete'));
    expect(await SyncRepository(db: db).getAccountUid(), uid);

    cloud.offline = false;
    await cubit.deleteAccount();
    expect(cubit.state.signedIn, isFalse);
    expect(cloud.records[uid], isEmpty);
    await cubit.close();
  });

  test('if the sign-in can\'t be deleted, the player can try again', () async {
    await fillCharacter(db, 'a', 'a-');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    auth.failDeleteWith = Exception('requires-recent-login');
    await cubit.deleteAccount();
    expect(cubit.state.signedIn, isTrue);
    expect(cloud.records[uid], isEmpty, reason: 'the backups are gone');
    expect(await SyncRepository(db: db).getAccountUid(), uid);
    // A hold refresh in between doesn't remove the device's character.
    await HoldService(db: db, backend: cloud, restorer: restorer()).refresh();
    expect((await db.query('Characters')).length, 1);

    auth.failDeleteWith = null;
    await cubit.deleteAccount();
    expect(cubit.state.signedIn, isFalse);
    expect(await SyncRepository(db: db).getAccountUid(), isNull);
    await cubit.close();
  });

  test('a device never signed in isn\'t touched at launch', () async {
    await fillCharacter(db, 'a', 'a-');
    final cubit = makeCubit();
    await _settle();
    expect(cubit.state.message, isNull);
    expect((await SyncRepository(db: db).getCharacterSync('a')).held, isTrue);
    await cubit.close();
  });

  test('long toasts stay up long enough to read', () {
    expect(
        messageToastDuration('Signed out'), const Duration(milliseconds: 1800));
    final long = messageToastDuration(
        'Your account is deleted. Your characters stay on this device');
    expect(long.inMilliseconds, greaterThan(3500));
    expect(messageToastDuration('x' * 500), const Duration(seconds: 6));
  });
}
