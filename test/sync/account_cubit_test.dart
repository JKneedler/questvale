import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_cloud_backend.dart';
import 'sync_fixtures.dart';

class FakeAccountService implements AccountService {
  @override
  bool available = true;
  @override
  SignedInAccount? current;
  Object? failWith;

  @override
  Future<SignedInAccount> signIn(SignInProvider provider) async {
    if (failWith != null) throw failWith!;
    return current = SignedInAccount(
        uid: 'uid-1', email: 'player@example.com', provider: provider);
  }

  @override
  Future<void> signOut() async => current = null;

  @override
  Future<SignedInAccount?> settled() async => current;

  bool cancelReauth = false;
  Object? failDeleteWith;

  @override
  Future<void> reauthenticate() async {
    if (cancelReauth) throw const SignInCancelled();
  }

  @override
  Future<void> deleteAccount() async {
    if (failDeleteWith != null) throw failDeleteWith!;
    current = null;
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  sqfliteFfiInit();

  late Database db;
  late FakeCloudBackend cloud;
  late FakeAccountService auth;
  var refreshed = 0;

  AccountCubit makeCubit() => AccountCubit(
        db: db,
        accountService: auth,
        backend: cloud,
        restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi),
        onCharactersChanged: () async => refreshed++,
        safetyCopyPath: () async => null,
      );

  setUp(() async {
    db = await freshDb();
    cloud = FakeCloudBackend();
    auth = FakeAccountService();
    refreshed = 0;
  });
  tearDown(() => db.close());

  test('signing in backs up the device\'s characters', () async {
    await fillCharacter(db, 'a', 'a-');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.apple);
    expect(cubit.state.signedIn, isTrue);
    expect(cubit.state.status, AccountStatus.idle);
    expect(cubit.state.message, 'Backed up 1 character');
    expect(cloud.records['uid-1']!.keys, ['a']);
    expect(await SyncRepository(db: db).getAccountUid(), 'uid-1');
    expect(refreshed, 0);
    await cubit.close();
  });

  test('characters from the account refresh the list', () async {
    final other = await freshDb();
    await fillCharacter(other, 'a', 'a-');
    await FirstSignIn(
            db: other,
            backend: cloud,
            restorer: SnapshotRestorer(scratchFactory: databaseFactoryFfi))
        .run('uid-1');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.google);
    expect(cubit.state.message, 'Added 1 character from your account');
    expect(refreshed, 1);
    await other.close();
    await cubit.close();
  });

  test('cancelling leaves everything as it was, quietly', () async {
    auth.failWith = const SignInCancelled();
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.apple);
    expect(cubit.state.signedIn, isFalse);
    expect(cubit.state.message, isNull);
    expect(await SyncRepository(db: db).getAccountUid(), isNull);
    await cubit.close();
  });

  test('a failed sign-in says so', () async {
    auth.failWith = Exception('offline');
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.apple);
    expect(cubit.state.signedIn, isFalse);
    expect(cubit.state.message, startsWith('Sign-in failed'));
    await cubit.close();
  });

  test('an unfinished first sign-in runs again on the next launch', () async {
    await fillCharacter(db, 'a', 'a-');
    auth.current = const SignedInAccount(uid: 'uid-1');
    final cubit = makeCubit();
    await _settle();
    expect(cubit.state.signedIn, isTrue);
    expect(cloud.records['uid-1']!.keys, ['a']);
    expect(await SyncRepository(db: db).getAccountUid(), 'uid-1');
    await cubit.close();
  });

  test('without Firebase, sign-in does nothing', () async {
    auth.available = false;
    final cubit = makeCubit();
    await cubit.signIn(SignInProvider.apple);
    expect(cubit.state.available, isFalse);
    expect(cubit.state.signedIn, isFalse);
    await cubit.close();
  });

  test('the summary names what happened', () {
    expect(
        AccountCubit.summarise(const FirstSignInResult(
            uploaded: ['a', 'b'], downloaded: ['c'], needsUpdate: ['d'])),
        'Backed up 2 characters. Added 1 character from your account. '
        '1 character needs an app update');
    expect(AccountCubit.summarise(const FirstSignInResult()),
        'Signed in. Everything is backed up');
  });
}
