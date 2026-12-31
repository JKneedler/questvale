import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/backup_service.dart';
import 'package:questvale/sync/character_snapshot.dart';
import 'package:questvale/sync/character_unit.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/hold_service.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_cloud_backend.dart';
import 'sync_fixtures.dart';

const uid = 'uid-1';

// Two devices on one account (vault: Accounts and Data Ownership, "Two
// devices"; Cloud Sync, "Take-over").
void main() {
  sqfliteFfiInit();

  late FakeCloudBackend cloud;
  late Database phone;
  late Database tablet;

  SnapshotRestorer restorer({int? appVersion}) => SnapshotRestorer(
      scratchFactory: databaseFactoryFfi, appVersion: appVersion);

  Future<void> signIn(Database db) =>
      FirstSignIn(db: db, backend: cloud, restorer: restorer()).run(uid);
  HoldService holds(Database db, {int? appVersion}) => HoldService(
      db: db, backend: cloud, restorer: restorer(appVersion: appVersion));
  BackupService backups(Database db) => BackupService(db: db, backend: cloud);
  Future<bool> held(Database db, String id) async =>
      (await SyncRepository(db: db).getCharacterSync(id)).held;
  Future<String> deviceId(Database db) => SyncRepository(db: db).getDeviceId();

  setUp(() async {
    cloud = FakeCloudBackend();
    phone = await freshDb();
    tablet = await freshDb();
    await fillCharacter(phone, 'a', 'a-');
    await signIn(phone);
    await signIn(tablet);
  });
  tearDown(() async {
    await phone.close();
    await tablet.close();
  });

  test('the second device gets a copy it doesn\'t hold', () async {
    expect(await held(phone, 'a'), isTrue);
    expect(await held(tablet, 'a'), isFalse);
    final summaries =
        await CharacterRepository(db: tablet).getCharacterSummaries();
    expect(summaries.single.heldElsewhere, isTrue);
    expect(
        (await CharacterRepository(db: phone).getCharacterSummaries())
            .single
            .heldElsewhere,
        isFalse);
  });

  group('take-over', () {
    test('restores the latest backup and moves the hold', () async {
      await phone.update('Characters', {'gold': 55}, where: "id = 'a'");
      await backups(phone).backupChanged();

      await holds(tablet).takeOver('a');
      expect(await held(tablet, 'a'), isTrue);
      expect(cloud.records[uid]!['a']!.holderDeviceId, await deviceId(tablet));
      expect(await CharacterUnit.read(tablet, 'a'),
          await CharacterUnit.read(phone, 'a'));
      expect(await backups(tablet).unbackedCharacters(), isEmpty);
    });

    test(
        'the old device finds out, cancels its notifications and stops '
        'uploading', () async {
      await holds(tablet).takeOver('a');
      await phone.update('Characters', {'gold': 9}, where: "id = 'a'");

      final upload = await backups(phone).backupChanged();
      expect(upload.holdLost, ['a']);
      final refresh = await holds(phone).refresh();
      final lost = refresh.lost.single;
      expect(lost.characterId, 'a');
      expect(lost.hadUnsavedProgress, isTrue);
      expect(lost.notifications.reminderIds, ['a-rem']);
      expect(lost.notifications.enemyWarningTimerIds, ['a-move']);
      expect(await held(phone, 'a'), isFalse);
      expect(await backups(phone).unbackedCharacters(), isEmpty);
      expect(cloud.records[uid]!['a']!.holderDeviceId, await deviceId(tablet));
    });

    test('without changes, the old device loses nothing', () async {
      await holds(tablet).takeOver('a');
      final lost = (await holds(phone).refresh()).lost.single;
      expect(lost.hadUnsavedProgress, isFalse);
      expect(
          lostHoldMessage(lost),
          'Name a- is being played on your other '
          'device');
    });

    test('taking it back gets the other device\'s progress', () async {
      await holds(tablet).takeOver('a');
      await tablet.update('Characters', {'gold': 321}, where: "id = 'a'");
      await backups(tablet).backupChanged();
      await holds(phone).refresh();

      await holds(phone).takeOver('a');
      expect(await held(phone, 'a'), isTrue);
      expect(
          (await phone.query('Characters', where: "id = 'a'")).single['gold'],
          321);
      expect((await holds(tablet).refresh()).lost.single.characterId, 'a');
    });

    test('a newer app\'s backup can\'t be taken', () async {
      await expectLater(holds(tablet, appVersion: 1).takeOver('a'),
          throwsA(isA<SnapshotTooNewException>()));
      expect(await held(tablet, 'a'), isFalse);
      expect(cloud.records[uid]!['a']!.holderDeviceId, await deviceId(phone));
      expect((await holds(tablet, appVersion: 1).takeOverInfo('a')).needsUpdate,
          isTrue);
    });

    test('offline, nothing changes and it can be tried again', () async {
      cloud.offline = true;
      await expectLater(holds(tablet).takeOver('a'), throwsException);
      expect(await held(tablet, 'a'), isFalse);
      cloud.offline = false;
      await holds(tablet).takeOver('a');
      expect(await held(tablet, 'a'), isTrue);
    });
  });

  group('the unsaved stamp', () {
    test('is set once per stretch of changes and cleared by the upload',
        () async {
      final stamped = <String>{};
      expect(await holds(phone).stampUnsaved(stamped), isEmpty);
      expect(cloud.records[uid]!['a']!.unsavedSince, isNull,
          reason: 'nothing changed yet');

      await phone.update('Characters', {'gold': 1}, where: "id = 'a'");
      final first = HoldService(
          db: phone,
          backend: cloud,
          restorer: restorer(),
          now: () => DateTime(2026, 12, 31, 14, 5));
      await first.stampUnsaved(stamped);
      expect(stamped, {'a'});
      expect(cloud.records[uid]!['a']!.unsavedSince,
          DateTime(2026, 12, 31, 14, 5));

      final info = await holds(tablet).takeOverInfo('a');
      expect(info.unsavedSince, DateTime(2026, 12, 31, 14, 5),
          reason: 'the take-over sheet warns');

      await backups(phone).backupChanged();
      expect(cloud.records[uid]!['a']!.unsavedSince, isNull);
    });

    test('a take-over clears it', () async {
      await phone.update('Characters', {'gold': 1}, where: "id = 'a'");
      await holds(phone).stampUnsaved(<String>{});
      await holds(tablet).takeOver('a');
      expect(cloud.records[uid]!['a']!.unsavedSince, isNull);
    });

    test('reports a character another device took', () async {
      await holds(tablet).takeOver('a');
      await phone.update('Characters', {'gold': 1}, where: "id = 'a'");
      expect(await holds(phone).stampUnsaved(<String>{}), ['a']);
    });
  });

  group('refresh', () {
    test('a character made on another device arrives as a copy', () async {
      await fillCharacter(tablet, 'b', 'b-');
      await backups(tablet).backupChanged();
      final refresh = await holds(phone).refresh();
      expect(refresh.added, ['b']);
      expect(await held(phone, 'b'), isFalse);
      expect(await CharacterUnit.read(phone, 'b'),
          await CharacterUnit.read(tablet, 'b'));
    });

    test('one nobody holds arrives held, and is claimed', () async {
      final other = await freshDb();
      await fillCharacter(other, 'c', 'c-');
      cloud.seed(uid, await CharacterSnapshot.capture(other, 'c'));
      await other.close();

      expect((await holds(phone).refresh()).added, ['c']);
      expect(await held(phone, 'c'), isTrue);
      expect(cloud.records[uid]!['c']!.holderDeviceId, await deviceId(phone));
    });

    test('a copy whose holder deleted it goes; a held one stays', () async {
      await CharacterRepository(db: phone).deleteCharacter('a');
      await backups(phone).deleteFromAccount('a');
      await fillCharacter(tablet, 'b', 'b-');

      final refresh = await holds(tablet).refresh();
      expect(refresh.removed, hasLength(1));
      expect(refresh.removed.single.reminderIds, ['a-rem']);
      final left = await tablet.query('Characters', columns: ['id']);
      expect([for (final r in left) r['id']], ['b'],
          reason: 'b is held here and just not uploaded yet');
    });

    test('a newer app\'s character is listed, not downloaded', () async {
      await fillCharacter(tablet, 'b', 'b-');
      await backups(tablet).backupChanged();
      final refresh = await holds(phone, appVersion: 1).refresh();
      expect([for (final c in refresh.needsUpdate) c.id], ['b']);
      expect(refresh.added, isEmpty);
    });

    test('offline, refresh throws and changes nothing', () async {
      await holds(tablet).takeOver('a');
      cloud.offline = true;
      await expectLater(holds(phone).refresh(), throwsException);
      expect(await held(phone, 'a'), isTrue);
    });

    test('signed out, it does nothing', () async {
      final fresh = await freshDb();
      await fillCharacter(fresh, 'z', 'z-');
      final refresh = await holds(fresh).refresh();
      expect(refresh.changedCharacters, isFalse);
      await fresh.close();
    });
  });

  test('upcoming reminders are the ones still to come', () async {
    final repo = CharacterRepository(db: tablet);
    final at = DateTime(2026, 12, 31);
    expect(await repo.upcomingReminders('a', at), isEmpty,
        reason: 'the fixture reminder is at midnight');
    final soon = await repo.upcomingReminders(
        'a', at.subtract(const Duration(minutes: 1)));
    expect(soon.single.key.id, 'a-rem');
    expect(soon.single.value, 'T');
  });

  test('shortTime shows the time today and the date before', () {
    final now = DateTime(2026, 12, 31, 18);
    // intl puts a narrow no-break space before AM/PM.
    String plain(String s) => s.replaceAll('\u202f', ' ');
    expect(
        plain(shortTime(DateTime(2026, 12, 31, 14, 5), now: now)), '2:05 PM');
    expect(plain(shortTime(DateTime(2026, 12, 30, 14, 5), now: now)),
        'Dec 30, 2:05 PM');
  });
}
