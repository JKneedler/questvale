import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/reconcile_queue.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/time_skip_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ScheduledTimer _timer(String id, DateTime due, {bool paused = false}) =>
    ScheduledTimer(
      id: id,
      ownerId: 'owner-$id',
      encounterId: 'encounter-1',
      kind: ScheduledTimerKind.enemyMove,
      payload: '',
      remainingWorkMs: 60000,
      segmentStartedAt: due.subtract(const Duration(hours: 1)),
      currentRate: paused ? 0 : 1,
      nextTriggerAt: paused ? ScheduledTimer.pausedDeadline : due,
    );

void main() {
  sqfliteFfiInit();
  tearDown(() => Clock.setOffset(Duration.zero));

  group('untilNextEvent', () {
    final now = DateTime(2026, 12, 27, 12);

    test('the soonest running timer, a second past its deadline', () {
      final next = TimeSkipService.untilNextEvent([
        _timer('a', now.add(const Duration(hours: 3))),
        _timer('b', now.add(const Duration(minutes: 40))),
        _timer('c', now, paused: true),
      ], now);
      expect(next, const Duration(minutes: 40, seconds: 1));
    });

    test('an overdue timer needs only the extra second', () {
      expect(
          TimeSkipService.untilNextEvent(
              [_timer('a', now.subtract(const Duration(minutes: 5)))], now),
          const Duration(seconds: 1));
    });

    test('nothing running means nothing to skip to', () {
      expect(TimeSkipService.untilNextEvent([], now), isNull);
      expect(
          TimeSkipService.untilNextEvent([_timer('p', now, paused: true)], now),
          isNull);
    });
  });

  group('skip', () {
    late Database db;
    late CharacterCreationService creation;
    late TimeSkipService service;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      creation = CharacterCreationService(db: db);
      service = TimeSkipService(db: db);
    });

    test('moves a test character\'s clock forward and adds up', () async {
      final lab = await creation.create(
          name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
      final skips = <Duration>[];
      final sub = Clock.skips.listen(skips.add);

      final before = DateTime.now();
      await service.skip(lab.id, const Duration(hours: 3));
      final offset = await service.skip(lab.id, const Duration(minutes: 10));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(offset, const Duration(hours: 3, minutes: 10));
      expect(skips, [
        const Duration(hours: 3),
        const Duration(hours: 3, minutes: 10),
      ]);
      expect(
          Clock.now().difference(before).inMinutes, greaterThanOrEqualTo(190));
      expect((await DevRepository(db: db).getFlags(lab.id)).clockOffset,
          const Duration(hours: 3, minutes: 10));
    });

    test('a real character never skips', () async {
      final home = await creation.create(
          name: 'Home', characterClass: CharacterClass.mage);
      expect(await service.skip(home.id, const Duration(days: 1)), isNull);
      expect(Clock.offset, Duration.zero);
      final row = (await db.query(Character.characterTableName,
              where: 'id = ?', whereArgs: [home.id]))
          .first;
      expect(row[Character.clockOffsetMsColumnName], 0);
    });

    test('backwards or zero skips are refused', () async {
      final lab = await creation.create(
          name: 'Lab', characterClass: CharacterClass.mage, isTest: true);
      expect(await service.skip(lab.id, Duration.zero), isNull);
      expect(await service.skip(lab.id, const Duration(hours: -1)), isNull);
      expect(Clock.offset, Duration.zero);
    });
  });

  test('a skipped clock makes a timer due', () {
    final timer = _timer('a', DateTime.now().add(const Duration(hours: 2)));
    expect(timer.isDueAt(Clock.now()), isFalse);
    Clock.setOffset(const Duration(hours: 3));
    expect(timer.isDueAt(Clock.now()), isTrue);
  });

  test('reconcile passes run one at a time, in order', () async {
    final events = <String>[];
    Future<void> pass(String name, int ms) async {
      events.add('$name start');
      await Future<void>.delayed(Duration(milliseconds: ms));
      events.add('$name end');
    }

    await Future.wait([
      ReconcileQueue.run(() => pass('a', 30)),
      ReconcileQueue.run(() => pass('b', 1)),
    ]);
    expect(events, ['a start', 'a end', 'b start', 'b end']);
  });

  test('a failed pass doesn\'t block the next', () async {
    await expectLater(
        ReconcileQueue.run<void>(() async => throw StateError('boom')),
        throwsStateError);
    expect(await ReconcileQueue.run(() async => 7), 7);
  });

  test('formatSpan', () {
    expect(DataFormatters.formatSpan(const Duration(minutes: 10)), '10 min');
    expect(DataFormatters.formatSpan(const Duration(hours: 1)), '1 h');
    expect(DataFormatters.formatSpan(const Duration(hours: 2, minutes: 5)),
        '2 h 5 min');
    expect(DataFormatters.formatSpan(const Duration(days: 1, hours: 3)),
        '1 d 3 h');
    expect(DataFormatters.formatSpan(const Duration(seconds: 30)), '0 min');
  });
}
