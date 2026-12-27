import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/combat_editor_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The developer combat editor (vault: Account Page, "Combat editor").

void main() {
  sqfliteFfiInit();

  test('motes stay inside the cap, Fire giving way first', () {
    const bank = MageMotes(characterId: 'c');
    final both = CombatEditorService.motesWithin(bank, fire: 4, ice: 2, cap: 5);
    expect([both.fireMotes, both.iceMotes], [3, 2]);
    final ice = CombatEditorService.motesWithin(bank, fire: 1, ice: 9, cap: 3);
    expect([ice.fireMotes, ice.iceMotes], [0, 3]);
    final low = CombatEditorService.motesWithin(bank, fire: -2, ice: 1, cap: 3);
    expect([low.fireMotes, low.iceMotes], [0, 1]);
  });

  test('every status has a place to go', () {
    expect(DevStatus.forTarget(player: true), [
      DevStatus.burn,
      DevStatus.poison,
      DevStatus.shield,
      DevStatus.warCry,
      DevStatus.retaliate,
      DevStatus.frenzy,
      DevStatus.unbreakable,
      DevStatus.shadowstep,
      DevStatus.vanish,
      DevStatus.miasma,
      DevStatus.vanishingAct,
      DevStatus.puppetMaster
    ]);
    expect(
        DevStatus.forTarget(player: false), isNot(contains(DevStatus.shield)));
  });

  group('with a fight', () {
    late Database db;
    late CombatEditorService editor;
    late EnemyRepository enemies;
    late ScheduledTimerRepository timers;
    late String labId;
    late String homeId;
    const enemy = Enemy(
        id: 'dummy-1',
        enemyDataId: 'dummy',
        encounterId: 'enc',
        currentHealth: 500,
        position: 0);

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      final creation = CharacterCreationService(db: db);
      labId = (await creation.create(
              name: 'Lab', characterClass: CharacterClass.mage, isTest: true))
          .id;
      homeId = (await creation.create(
              name: 'Home', characterClass: CharacterClass.mage))
          .id;
      editor = CombatEditorService(db: db);
      enemies = EnemyRepository(db: db);
      timers = ScheduledTimerRepository(db: db);
      await enemies.insertEnemy(enemy);
      final now = Clock.now();
      await timers.insertTimer(ScheduledTimer(
        id: 'move',
        ownerId: enemy.id,
        encounterId: 'enc',
        kind: ScheduledTimerKind.enemyMove,
        payload: 'Jab',
        remainingWorkMs: const Duration(hours: 2).inMilliseconds,
        segmentStartedAt: now,
        currentRate: 1,
        nextTriggerAt: now.add(const Duration(hours: 2)),
      ));
    });

    tearDown(() => db.close());

    test('sets enemy health within 0 and max', () async {
      expect(await editor.setEnemyHealth(labId, enemy, 900, maxHealth: 800),
          isTrue);
      expect((await enemies.getEnemyById(enemy.id)).currentHealth, 800);
      await editor.setEnemyHealth(labId, enemy, -5, maxHealth: 800);
      expect((await enemies.getEnemyById(enemy.id)).currentHealth, 0);
    });

    test('a real character is never edited', () async {
      expect(await editor.setEnemyHealth(homeId, enemy, 1, maxHealth: 800),
          isFalse);
      expect((await enemies.getEnemyById(enemy.id)).currentHealth, 500);
      expect(
          await editor.applyStatus(homeId,
              targetId: enemy.id,
              encounterId: 'enc',
              request: const DevStatusRequest(
                  status: DevStatus.slow, duration: Duration(hours: 1))),
          CombatEditorService.notTest);
      expect(await editor.setMotes(homeId, fire: 1, ice: 1, cap: 3), isNull);
      expect(await editor.attackNow(homeId, enemy.id), isFalse);
    });

    test('player health stays between 1 and max', () async {
      await editor.setPlayerHealth(labId, 0, maxHealth: 70);
      final character =
          await editor.characterRepository.getCharacterById(labId);
      expect(character.currentHealth, 1);
    });

    test('a spent Burn lands with its stacks and no charge', () async {
      final problem = await editor.applyStatus(labId,
          targetId: enemy.id,
          encounterId: 'enc',
          request: const DevStatusRequest(
              status: DevStatus.burn,
              stacks: 4,
              strength: 12,
              duration: Duration(hours: 6),
              charged: false));
      expect(problem, isNull);
      final burn = await editor.statusEffectService.statusEffectRepository
          .getInstance(enemy.id, StatusEffectType.burn);
      expect(burn!.stacks, 4);
      expect(burn.isCharged, isFalse);
    });

    test('Freeze lands on a Thawed enemy, and clearing it restarts the attack',
        () async {
      await editor.statusEffectService
          .setMarker(enemy.id, CombatMarkerType.thawed);
      expect(
          await editor.applyStatus(labId,
              targetId: enemy.id,
              encounterId: 'enc',
              request: const DevStatusRequest(
                  status: DevStatus.freeze, duration: Duration(hours: 2))),
          isNull);
      expect(
          (await timers.getTimerForOwner(
                  enemy.id, ScheduledTimerKind.enemyMove))!
              .isPaused,
          isTrue);

      await editor.clearStatus(labId,
          targetId: enemy.id, effectType: StatusEffectType.freeze);
      expect(await editor.statusEffectService.isFrozen(enemy.id), isFalse);
      expect(
          await editor.statusEffectService
              .hasMarker(enemy.id, CombatMarkerType.thawed),
          isFalse);
      expect(
          (await timers.getTimerForOwner(
                  enemy.id, ScheduledTimerKind.enemyMove))!
              .currentRate,
          1);
      expect(
          await timers.getTimerForOwner(
              StatusEffectService.timerOwnerId(
                  enemy.id, StatusEffectType.freeze),
              ScheduledTimerKind.statusEffectExpiry),
          isNull);
    });

    test('Weakness takes a percent', () async {
      await editor.applyStatus(labId,
          targetId: enemy.id,
          encounterId: 'enc',
          request: const DevStatusRequest(
              status: DevStatus.weaknessFire,
              strength: 30,
              duration: Duration(hours: 8)));
      final weakness = await editor.statusEffectService.statusEffectRepository
          .getInstance(enemy.id, StatusEffectType.weaknessFire);
      expect(weakness!.magnitude, closeTo(0.3, 1e-9));
    });

    test('a shield only goes on the player', () async {
      expect(
          await editor.applyStatus(labId,
              targetId: enemy.id,
              encounterId: 'enc',
              request: const DevStatusRequest(
                  status: DevStatus.shield,
                  strength: 20,
                  duration: Duration(hours: 4))),
          isNotNull);
      expect(
          await editor.applyStatus(labId,
              targetId: labId,
              encounterId: 'enc',
              request: const DevStatusRequest(
                  status: DevStatus.shield,
                  strength: 20,
                  duration: Duration(hours: 4))),
          isNull);
    });

    test('clear all empties the target', () async {
      for (final status in [
        DevStatus.burn,
        DevStatus.slow,
        DevStatus.exposed
      ]) {
        await editor.applyStatus(labId,
            targetId: enemy.id,
            encounterId: 'enc',
            request: DevStatusRequest(
                status: status, strength: 5, duration: status.defaultDuration));
      }
      expect(
          await editor.statusEffectService.statusEffectRepository
              .getInstancesForOwner(enemy.id),
          hasLength(3));
      await editor.clearAll(labId, enemy.id);
      expect(
          await editor.statusEffectService.statusEffectRepository
              .getInstancesForOwner(enemy.id),
          isEmpty);
    });

    test('attack now makes the attack due', () async {
      expect(await editor.attackNow(labId, enemy.id), isTrue);
      final move =
          await timers.getTimerForOwner(enemy.id, ScheduledTimerKind.enemyMove);
      expect(move!.isDueAt(Clock.now()), isTrue);
    });

    test('reset cooldowns clears only this character\'s', () async {
      final now = Clock.now();
      ScheduledTimer cooldown(String owner) => ScheduledTimer(
            id: owner,
            ownerId: '$owner:mage-1-frost_armor',
            encounterId: 'enc',
            kind: ScheduledTimerKind.skillCooldown,
            payload: '',
            remainingWorkMs: 60000,
            segmentStartedAt: now,
            currentRate: 1,
            nextTriggerAt: now.add(const Duration(minutes: 1)),
          );
      await timers.insertTimer(cooldown(labId));
      await timers.insertTimer(cooldown(homeId));
      expect(await editor.resetCooldowns(homeId), isFalse);
      expect(await editor.resetCooldowns(labId), isTrue);
      expect(await timers.getSkillCooldownsForCharacter(labId), isEmpty);
      expect(await timers.getSkillCooldownsForCharacter(homeId), hasLength(1));
    });

    test('motes are saved within the cap', () async {
      final motes = await editor.setMotes(labId, fire: 2, ice: 2, cap: 3);
      expect([motes!.fireMotes, motes.iceMotes], [1, 2]);
      final saved = await editor.characterRepository.getMageMotes(labId);
      expect([saved.fireMotes, saved.iceMotes], [1, 2]);
    });
  });
}
