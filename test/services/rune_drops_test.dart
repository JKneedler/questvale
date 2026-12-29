import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

// Rune and Rune Dust drops (C5, QUES-20; vault: Runes/Overview, "Rune
// Drops" and "Supporting Materials").

class _Always implements Random {
  @override
  double nextDouble() => 0;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

class _Never implements Random {
  @override
  double nextDouble() => 0.999999;
  @override
  int nextInt(int max) => 0;
  @override
  bool nextBool() => false;
}

EnemyData _enemy({
  EnemyRole role = EnemyRole.normal,
  double gearChance = 0.2,
}) =>
    EnemyData(
      id: 'enemy',
      name: 'Enemy',
      rarity: Rarity.common,
      enemyType: EnemyType.beast,
      experience: 8,
      health: 20,
      minGold: 0,
      maxGold: 3,
      spawnRate: 1,
      role: role,
      attacks: const [],
      drops: [
        if (gearChance > 0) EnemyDropData.gear(dropChance: gearChance),
      ],
    );

Future<Database> _freshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: QuestvaleDB.version,
        singleInstance: false,
        onCreate: (db, _) => QuestvaleDB.createTables(db),
      ),
    );

void main() {
  sqfliteFfiInit();

  group('rune chance', () {
    test('a normal enemy: a quarter of its gear chance', () {
      expect(RewardService.runeChanceFor(_enemy(gearChance: 0.2)),
          closeTo(0.05, 1e-9));
      expect(RewardService.runeChanceFor(_enemy(gearChance: 0)), 0);
    });

    test('an Elite doubles it, with its gear chance', () {
      expect(RewardService.runeChanceFor(_enemy(gearChance: 0.2).asElite()),
          closeTo(0.1, 1e-9));
    });

    test('mini-boss 25%, final boss 50%, companions nothing', () {
      expect(
          RewardService.runeChanceFor(_enemy(role: EnemyRole.miniBoss)), 0.25);
      expect(RewardService.runeChanceFor(_enemy(role: EnemyRole.boss)), 0.5);
      expect(RewardService.runeChanceFor(_enemy(role: EnemyRole.companion)), 0);
    });

    test('every shipped enemy has a sane rune chance', () {
      final data = GameData.fromJson(
        materialsJson:
            jsonDecode(File('data/materials.json').readAsStringSync())
                as List<dynamic>,
        questZonesJson:
            jsonDecode(File('data/quest_zones.json').readAsStringSync())
                as List<dynamic>,
      );
      expect(data.materialById(RewardService.runeDustId)?.name, 'Rune Dust');
      for (final zone in data.questZones) {
        for (final enemy in zone.normalEnemies) {
          final chance = RewardService.runeChanceFor(enemy);
          expect(chance, inInclusiveRange(0.0, 0.1), reason: enemy.id);
        }
      }
    });
  });

  group('Rune Dust', () {
    test('Elites 2, mini-bosses 4, bosses 8 × the zone tier', () {
      expect(RewardService.runeDustFor(_enemy().asElite(), 3), 6);
      expect(
          RewardService.runeDustFor(_enemy(role: EnemyRole.miniBoss), 3), 12);
      expect(RewardService.runeDustFor(_enemy(role: EnemyRole.boss), 1), 8);
      expect(RewardService.runeDustFor(_enemy(role: EnemyRole.boss), 6), 48);
      expect(RewardService.runeDustFor(_enemy(), 6), 0);
    });

    test('is paid with the roll, as a material', () {
      final rolled = RewardService(random: _Never())
          .rollEnemy(_enemy(role: EnemyRole.boss), zoneTier: 2);
      expect(rolled.runeRarities, isEmpty);
      expect(rolled.materials.single.materialId, RewardService.runeDustId);
      expect(rolled.materials.single.quantity, 16);
    });
  });

  group('rune rarity by zone tier', () {
    test('the tier below mostly, the zone\'s own rarely', () {
      expect(RewardService.runeRarityWeightsFor(1), {Rarity.common: 100});
      expect(RewardService.runeRarityWeightsFor(2),
          {Rarity.common: 80, Rarity.uncommon: 20});
      expect(RewardService.runeRarityWeightsFor(3),
          {Rarity.uncommon: 80, Rarity.rare: 20});
      expect(RewardService.runeRarityWeightsFor(5),
          {Rarity.epic: 80, Rarity.legendary: 20});
      expect(RewardService.runeRarityWeightsFor(6),
          {Rarity.epic: 50, Rarity.legendary: 50});
    });

    test('rolls only the zone\'s rarities', () {
      final service = RewardService(random: Random(7));
      final seen = <Rarity>{};
      for (var i = 0; i < 400; i++) {
        seen.addAll(service
            .rollEnemy(_enemy(role: EnemyRole.boss), zoneTier: 4)
            .runeRarities);
      }
      expect(seen, {Rarity.rare, Rarity.epic});
    });

    test('a fight adds its enemies\' runes together', () {
      final fight = RewardService(random: _Always())
          .rollFight([_enemy(), _enemy()], zoneTier: 1);
      expect(fight.runeRarities, [Rarity.common, Rarity.common]);
    });
  });

  group('rune rewards in the database', () {
    test('a reward\'s runes go to the bag and load back with it', () async {
      final db = await _freshDb();
      final Character character = await CharacterCreationService(db: db).create(
          name: 'Drops',
          characterClass: CharacterClass.warrior,
          themeId: 'sunrise-peach');
      final rewardId = const Uuid().v4();
      final rune = Rune(
          id: 'r1',
          characterId: character.id,
          type: Rune.randomType(CharacterClass.warrior, random: Random(1)),
          rarity: Rarity.uncommon);
      await EncounterRepository(db: db).insertEncounterReward(EncounterReward(
        id: rewardId,
        encounterId: 'e1',
        questId: 'q1',
        xp: 0,
        gold: 0,
        equipmentRewards: const [],
        runeRewards: [rune],
      ));
      final bag = await RuneRepository(db: db).getBagRunes(character.id);
      expect(bag.single.id, 'r1');
      expect(bag.single.rewardId, rewardId);
      final loaded = await EncounterRepository(db: db)
          .getEncounterRewardByEncounterId('e1');
      expect(loaded!.runeRewards.single.id, 'r1');
      await db.close();
    });

    test('the v40 migration adds rewardId to a v39 Runes table, twice safely',
        () async {
      final db = await _freshDb();
      await db.execute('DROP TABLE ${Rune.tableName}');
      await db.execute('''
        CREATE TABLE ${Rune.tableName} (
          id VARCHAR PRIMARY KEY, characterId VARCHAR NOT NULL,
          type INTEGER NOT NULL, rarity INTEGER NOT NULL,
          equipmentId VARCHAR, socketIndex INTEGER)''');
      await QuestvaleDB.migrateRuneRewardId(db);
      await QuestvaleDB.migrateRuneRewardId(db);
      final columns = await db.rawQuery('PRAGMA table_info(${Rune.tableName})');
      expect(columns.where((c) => c['name'] == Rune.rewardIdColumnName),
          hasLength(1));
      await db.close();
    });
  });
}
