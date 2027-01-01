import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/services/game_achievements.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../sync/sync_fixtures.dart';
import 'achievement_fixtures.dart';

void main() {
  sqfliteFfiInit();

  final gameData = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson:
        jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
  );
  final devZone = gameData.questZoneFromJson(
      (jsonDecode(File('data/dev_zones.json').readAsStringSync()) as List).first
          as Map<String, dynamic>);
  final hollow = zones.firstWhere((z) => z.id == 'verdant-hollow');

  late Database db;
  late AchievementRepository repo;
  late GameAchievements hooks;

  setUp(() async {
    db = await freshDb();
    repo = AchievementRepository(db: db);
    hooks = GameAchievements.withService(AchievementService(
        repository: repo, catalogue: catalogue, zones: zones, skills: skills));
    await addCharacter(db, 'a');
  });
  tearDown(() => db.close());

  Future<int> counter(String key) => repo.getCounter('a', key);

  Encounter fight(List<EnemyData> data,
          {EncounterType type = EncounterType.genericCombat,
          bool elite = false}) =>
      Encounter(
        id: 'e',
        encounterType: type,
        questId: 'q',
        createdAt: DateTime(2027),
        enemies: [
          for (var i = 0; i < data.length; i++)
            Enemy(
                id: 'x$i',
                enemyDataId: data[i].id,
                encounterId: 'e',
                currentHealth: 0,
                position: i,
                isElite: elite && i == 0),
        ],
      );

  test('a won fight counts its enemies, elites, mini-bosses and types',
      () async {
    final normals = hollow.normalEnemies;
    final mini = hollow.enemies.firstWhere((e) => e.role == EnemyRole.miniBoss);
    await hooks.fightWon(
        'a', fight([normals[0], normals[0]], elite: true), hollow);
    await hooks.fightWon(
        'a', fight([mini], type: EncounterType.enemyAmbush), hollow);
    expect(await counter(AchievementMetrics.enemiesDefeated), 3);
    expect(await counter(AchievementMetrics.elitesDefeated), 1);
    expect(await counter(AchievementMetrics.miniBossesDefeated), 1);
    expect(await counter(AchievementMetrics.ambushesSurvived), 1);
    expect(await counter('kill:${normals[0].id}'), 1);
    expect(await counter('kill:${mini.id}'), 1);
  });

  test('nothing in a dev zone counts', () async {
    expect(devZone.isDev, isTrue);
    await hooks.fightWon('a', fight(devZone.enemies.take(1).toList()), devZone);
    await hooks.roomDone('a', EncounterType.chest, devZone);
    await hooks.questEnded('a', devZone, QuestEndReason.completed);
    expect(await repo.getCounters('a'), isEmpty);
  });

  test('rooms', () async {
    await hooks.roomDone('a', EncounterType.chest, hollow);
    await hooks.roomDone('a', EncounterType.shrine, hollow);
    await hooks.roomDone('a', EncounterType.campfire, hollow);
    await hooks.roomDone('a', EncounterType.strandedMerchant, hollow);
    await hooks.roomDone('a', EncounterType.genericCombat, hollow);
    for (final m in [
      AchievementMetrics.chestsOpened,
      AchievementMetrics.shrinesUsed,
      AchievementMetrics.campfiresRested,
      AchievementMetrics.merchantsMet,
    ]) {
      expect(await counter(m), 1, reason: m);
    }
  });

  test('a clear conquers the zone; Back on your feet follows a death',
      () async {
    await hooks.questEnded('a', hollow, QuestEndReason.completed);
    expect(await counter(AchievementMetrics.questsCleared), 1);
    expect(await counter('clears:verdant-hollow'), 1);
    expect(await counter('boss:verdant-hollow'), 1);
    expect(await repo.getBankedTokens('a'), 1);
    expect(await counter(AchievementMetrics.backOnYourFeet), 0);

    await hooks.questEnded('a', hollow, QuestEndReason.defeated);
    await hooks.questEnded('a', hollow, QuestEndReason.fled);
    await hooks.questEnded('a', hollow, QuestEndReason.completed);
    expect(await counter(AchievementMetrics.backOnYourFeet), 0,
        reason: 'the quest before was fled, not lost');
    expect(await counter(AchievementMetrics.questsFled), 1);

    await hooks.questEnded('a', hollow, QuestEndReason.defeated);
    await hooks.questEnded('a', hollow, QuestEndReason.completed);
    expect(await counter(AchievementMetrics.backOnYourFeet), 1);
    // Still one Zone conquered token.
    expect(await repo.getBankedTokens('a'), 1);
  });

  test('rewards: gold earned and Epic or Legendary drops', () async {
    Equipment item(Rarity r) => Equipment(
        id: 'i$r',
        characterId: 'a',
        rarity: r,
        type: EquipmentType.helmet,
        tier: 1,
        attackPower: 0,
        damageType: DamageType.physical,
        armorValue: 1,
        statModifiers: const []);
    await hooks.rewardPaid(
        'a',
        EncounterReward(
            id: 'r',
            encounterId: 'e',
            questId: 'q',
            xp: 5,
            gold: 120,
            equipmentRewards: [item(Rarity.epic), item(Rarity.rare)]),
        hollow);
    expect(await counter(AchievementMetrics.goldEarned), 120);
    expect(await counter(AchievementMetrics.epicDrops), 1);
    expect(await counter(AchievementMetrics.legendaryDrops), 0);
  });

  test("a cast's biggest hit leaves out ticks and hits on you", () async {
    CombatEvent hit(int amount,
            {CombatEventCause cause = CombatEventCause.cast,
            String target = 'x',
            int absorbed = 0}) =>
        CombatEvent(
            characterId: 'a',
            at: DateTime(2027),
            kind: CombatEventKind.damage,
            cause: cause,
            targetId: target,
            amount: amount,
            absorbed: absorbed);
    final skill = skills.firstWhere((s) => s.isAmbush);
    await hooks.castDone('a', skill, [
      hit(700, absorbed: 400),
      hit(5000, cause: CombatEventCause.tick),
      hit(9000, target: 'a'),
    ]);
    expect(await counter(AchievementMetrics.bigHit), 1100);
    expect(await counter(AchievementMetrics.rogueAmbushes), 1);
  });

  test('with no game data loaded, hooks do nothing', () async {
    AchievementService.useGameData(null);
    final idle = GameAchievements(db);
    expect(idle.service, isNull);
    await idle.count('a', AchievementMetrics.raiseRarity);
    expect(await repo.getCounters('a'), isEmpty);
  });
}
