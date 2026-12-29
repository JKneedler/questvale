import 'dart:math';

import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:questvale/services/run_shape.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:questvale/helpers/clock.dart';

class QuestService {
  final Database db;
  final Random random;

  QuestService({required this.db, Random? random})
      : random = random ?? Random() {
    questRepository = QuestRepository(db: db);
    rewardService = RewardService(random: this.random);
  }

  late QuestRepository questRepository;
  late RewardService rewardService;

  // Quest structure numbers (vault: Quests/Overview, "Quest structure
  // numbers", decided 2026-12-24).

  // Chance that a room after the quest's first is a chest instead of a
  // fight. The first room is always a fight, so a quest can't be entered
  // and fled just to farm chests.
  static const double chestChance = 0.15;

  // Chance a room after the first (not a boss room) is a Shrine or a
  // Campfire, at most one of each per floor; a capped roll becomes a fight
  // (vault: Quests/Overview, "Room odds", decided 2026-12-28, C6).
  static const double shrineChance = 0.05;
  static const double campfireChance = 0.05;
  // A Stranded Merchant, the same way (at most one per floor; vault:
  // Quests/Overview, "Room odds", decided 2026-12-29, C4).
  static const double merchantChance = 0.02;

  // Chance a fight that isn't a boss room is an ambush, either way (vault:
  // Quests/Overview, "Ambush odds", decided 2026-12-28, C6). The quest's
  // first room can be one.
  static const double playerAmbushChance = 0.10;
  static const double enemyAmbushChance = 0.15;
  // An Enemy Ambush's first strikes land this soon, then normal cadence.
  static const Duration enemyAmbushFirstStrike = Duration(seconds: 30);

  // Chance each enemy in a fight that isn't a boss room spawns as an Elite,
  // at most one per fight (vault: Quests/Overview, "Elites").
  static const double eliteChance = 0.05;

  // Weights for a normal fight having 1, 2 or 3 enemies.
  static const Map<int, int> enemyCountWeights = {1: 25, 2: 50, 3: 25};

  // Weights for a chest's rarity when one appears.
  static const Map<Rarity, int> chestRarityWeights = {
    Rarity.common: 50,
    Rarity.uncommon: 30,
    Rarity.rare: 15,
    Rarity.epic: 4,
    Rarity.legendary: 1,
  };

  // The zone's level requirement, enforced here as well as by the Quest
  // Board's button, so no other path can start a quest the player is too
  // low for.
  static bool meetsLevelRequirement(Character character, QuestZone zone) =>
      character.level >= zone.requiredLevel;

  Future<bool> beginQuestGeneration(
      Character character, QuestZone questZone) async {
    if (!meetsLevelRequirement(character, questZone)) return false;
    if (questZone.enemies.isEmpty) return false;
    final quest = generateQuest(character, questZone);
    try {
      await questRepository.insertQuest(quest);
    } catch (e) {
      return false;
    }
    // Quest-long markers (a blessing, Plague) from a quest that ended some
    // other way don't carry in.
    await StatusEffectService(db: db).clearQuestMarkers(character.id);
    // Cooldowns are cleared whenever a quest ends; clearing them at the
    // start too means nothing left over from an older build (or a quest
    // cancelled some other way) can carry into this one.
    await ScheduledTimerRepository(db: db)
        .deleteSkillCooldownsForCharacter(character.id);
    // The Rogue enters every quest unseen: Shadow starts full (vault: Rogue
    // skill tree, Shadow → Lifetime).
    if (character.characterClass == CharacterClass.rogue) {
      await ShadowService(characterRepository: CharacterRepository(db: db))
          .fill(character.id);
    }
    return true;
  }

  int _rollEncountersPerFloor(QuestZone questZone) =>
      random.nextInt(questZone.maxEncountersPerFloor -
          questZone.minEncountersPerFloor +
          1) +
      questZone.minEncountersPerFloor;

  Quest generateQuest(Character character, QuestZone questZone) {
    final numFloors =
        random.nextInt(questZone.maxFloors - questZone.minFloors + 1) +
            questZone.minFloors;
    return Quest(
      id: Uuid().v4(),
      zoneId: questZone.id,
      characterId: character.id,
      numFloors: numFloors,
      numEncountersCurFloor: _rollEncountersPerFloor(questZone),
      curFloor: 1,
      curEncounterNum: 1,
      createdAt: Clock.now(),
    );
  }

  // Where the quest goes after its current encounter: the next room, the
  // first room of the next floor (with that floor's own room count rolled),
  // or done. Returns the quest unchanged when the last room of the last
  // floor is finished; isQuestFinished tells those apart.
  Quest advance(Quest quest, QuestZone questZone) {
    if (quest.curEncounterNum < quest.numEncountersCurFloor) {
      return quest.copyWith(curEncounterNum: quest.curEncounterNum + 1);
    }
    if (quest.curFloor < quest.numFloors) {
      return quest.copyWith(
        curFloor: quest.curFloor + 1,
        curEncounterNum: 1,
        numEncountersCurFloor: _rollEncountersPerFloor(questZone),
      );
    }
    return quest;
  }

  static bool isOnLastEncounter(Quest quest) =>
      quest.curFloor >= quest.numFloors &&
      quest.curEncounterNum >= quest.numEncountersCurFloor;

  static bool isFirstEncounter(Quest quest) =>
      quest.curFloor == 1 && quest.curEncounterNum == 1;

  // How many times this run has met its mini-boss before the room on
  // [quest]'s current floor: once on each earlier floor.
  static int miniBossReturnsFor(Quest quest) => max(0, quest.curFloor - 1);

  static bool isOnLastEncounterOfFloor(Quest quest) =>
      quest.curEncounterNum >= quest.numEncountersCurFloor;

  // The boss room this room is, if any (vault: Quests/Overview, "Boss
  // rooms"): every floor's last room is the zone's mini-boss, and the last
  // floor's is its final boss. A zone without that boss yet rolls the room
  // like any other.
  static EncounterType? bossRoomFor(Quest quest, QuestZone questZone) {
    if (!isOnLastEncounterOfFloor(quest)) return null;
    if (quest.curFloor >= quest.numFloors) {
      return questZone.boss != null ? EncounterType.finalBoss : null;
    }
    return questZone.miniBoss != null ? EncounterType.miniBoss : null;
  }

  EncounterType rollEncounterType(Quest quest, QuestZone questZone) {
    final scripted = scriptedRoomFor(quest, questZone);
    if (scripted != null) {
      return scripted == eliteRoom
          ? EncounterType.genericCombat
          : EncounterType.values.byName(scripted);
    }
    final bossRoom = bossRoomFor(quest, questZone);
    if (bossRoom != null) return bossRoom;
    if (!isFirstEncounter(quest)) {
      final roll = random.nextDouble();
      if (roll < chestChance) return EncounterType.chest;
      if (roll < chestChance + shrineChance) {
        if (quest.shrineFloor != quest.curFloor) return EncounterType.shrine;
      } else if (roll < chestChance + shrineChance + campfireChance) {
        if (quest.campfireFloor != quest.curFloor) {
          return EncounterType.campfire;
        }
      } else if (roll <
          chestChance + shrineChance + campfireChance + merchantChance) {
        if (quest.merchantFloor != quest.curFloor) {
          return EncounterType.strandedMerchant;
        }
      }
    }
    return rollFightType();
  }

  // The developer Room Tour's room for [quest]'s current encounter, or
  // null in a zone that rolls its rooms. Past the list, the last room
  // repeats.
  static const eliteRoom = 'elite';

  static String? scriptedRoomFor(Quest quest, QuestZone questZone) {
    final rooms = questZone.scriptedRooms;
    if (rooms.isEmpty) return null;
    return rooms[min(quest.curEncounterNum, rooms.length) - 1];
  }

  // [quest] once [type]'s room has been made: a Shrine, Campfire or
  // Stranded Merchant marks its floor as used.
  static Quest noteRoom(Quest quest, EncounterType type) {
    if (type == EncounterType.shrine) {
      return quest.copyWith(shrineFloor: quest.curFloor);
    }
    if (type == EncounterType.campfire) {
      return quest.copyWith(campfireFloor: quest.curFloor);
    }
    if (type == EncounterType.strandedMerchant) {
      return quest.copyWith(merchantFloor: quest.curFloor);
    }
    return quest;
  }

  // A fight is a Player Ambush, an Enemy Ambush or a plain fight.
  EncounterType rollFightType() {
    final roll = random.nextDouble();
    if (roll < playerAmbushChance) return EncounterType.playerAmbush;
    if (roll < playerAmbushChance + enemyAmbushChance) {
      return EncounterType.enemyAmbush;
    }
    return EncounterType.genericCombat;
  }

  T _weighted<T>(Map<T, num> weights) {
    final total = weights.values.fold<num>(0, (a, b) => a + b);
    var roll = random.nextDouble() * total;
    for (final entry in weights.entries) {
      if (roll < entry.value) return entry.key;
      roll -= entry.value;
    }
    return weights.keys.last;
  }

  int rollEnemyCount() => _weighted(enemyCountWeights);

  // A boss room's guaranteed item (vault: Equipment/Overview, "Boss loot"):
  // a mini-boss's rolls on the chest rarity table, a final boss's on that
  // table one step higher, so Uncommon at worst.
  static Map<Rarity, int>? bossItemTableFor(EncounterType type) {
    switch (type) {
      case EncounterType.miniBoss:
        return chestRarityWeights;
      case EncounterType.finalBoss:
        return stepUp(chestRarityWeights);
      default:
        return null;
    }
  }

  // [weights] with every rarity moved one step up (Legendary stays).
  static Map<Rarity, int> stepUp(Map<Rarity, int> weights) {
    final stepped = <Rarity, int>{};
    for (final entry in weights.entries) {
      final rarity =
          Rarity.values[min(entry.key.index + 1, Rarity.legendary.index)];
      stepped[rarity] = (stepped[rarity] ?? 0) + entry.value;
    }
    return stepped;
  }

  Rarity rollChestRarity() => _weighted(chestRarityWeights);

  // Picks one enemy by its spawnRate. If a zone's rates are all zero, every
  // enemy is equally likely.
  EnemyData pickEnemy(List<EnemyData> enemies) {
    final total = enemies.fold<double>(0, (a, e) => a + e.spawnRate);
    if (total <= 0) return enemies[random.nextInt(enemies.length)];
    return _weighted({for (final e in enemies) e: e.spawnRate});
  }

  // [fixedEnemyIds] (Training Grounds) sets exactly which enemies fill the
  // fight, in order, instead of rolling them; the fight is never a chest.
  Future<Encounter> generateEncounter(Quest quest, QuestZone questZone,
      {List<String>? fixedEnemyIds}) async {
    final String encounterId = Uuid().v4();
    final fixed = [
      for (final id in fixedEnemyIds ?? const <String>[])
        ...questZone.enemies.where((e) => e.id == id),
    ];
    final encounterType = fixed.isNotEmpty
        ? EncounterType.genericCombat
        : rollEncounterType(quest, questZone);
    if (encounterType.isRestRoom) {
      return Encounter(
        id: encounterId,
        encounterType: encounterType,
        questId: quest.id,
        createdAt: Clock.now(),
      );
    }
    if (encounterType.isChestEncounter()) {
      return Encounter(
        id: encounterId,
        encounterType: encounterType,
        questId: quest.id,
        createdAt: Clock.now(),
        chestRarity: rollChestRarity(),
      );
    }
    // A boss room holds its boss, and a final boss's companions beside it
    // from the start (B11).
    final boss = encounterType == EncounterType.finalBoss
        ? questZone.boss
        : encounterType == EncounterType.miniBoss
            ? questZone.miniBoss
            : null;
    final count = boss != null
        ? 1
        : fixed.isNotEmpty
            ? min(fixed.length, EnemyAttackSchedulingService.maxEnemiesInFight)
            : rollEnemyCount();
    // Only rolled fights get Elites: never a boss room or a Training
    // Grounds setup. The Room Tour's Elite room is led by one.
    final scripted = scriptedRoomFor(quest, questZone);
    final canRollElite = boss == null && fixed.isEmpty && scripted == null;
    final forceElite = scripted == eliteRoom;
    var eliteTaken = false;
    final enemies = <Enemy>[];
    for (var position = 0; position < count; position++) {
      final data = boss ??
          (fixed.isNotEmpty
              ? fixed[position]
              : pickEnemy(questZone.normalEnemies));
      final isElite = (forceElite && position == 0) ||
          (canRollElite && !eliteTaken && random.nextDouble() < eliteChance);
      if (isElite) eliteTaken = true;
      // A mini-boss met again in this run comes back with more (vault:
      // Quests/Overview, "Mini-Boss"): one return per earlier floor.
      final returnCount = encounterType == EncounterType.miniBoss
          ? miniBossReturnsFor(quest)
          : 0;
      enemies.add(Enemy(
        id: Uuid().v4(),
        encounterId: encounterId,
        enemyDataId: data.id,
        currentHealth: isElite ? data.asElite().health : data.health,
        position: position,
        isElite: isElite,
        returnCount: returnCount,
      ));
    }
    if (encounterType == EncounterType.finalBoss && boss != null) {
      for (final companion in questZone.companionsOf(boss)) {
        if (enemies.length >= EnemyAttackSchedulingService.maxEnemiesInFight) {
          break;
        }
        enemies.add(Enemy(
          id: Uuid().v4(),
          encounterId: encounterId,
          enemyDataId: companion.id,
          currentHealth: companion.health,
          position: enemies.length,
        ));
      }
    }
    return Encounter(
      id: encounterId,
      encounterType: encounterType,
      questId: quest.id,
      enemies: enemies,
      createdAt: Clock.now(),
    );
  }

  // What a finished encounter pays (vault: Quests/Overview, "Rewards";
  // Equipment/Overview, "Gear Drops"): a fight pays each of its enemies'
  // exp, gold and drop table; a chest pays its gold and one item of its
  // rarity; a boss room adds its guaranteed item. Gear is made at the
  // zone's tier.
  // [extraGain] adds to gear's Exp Gain and Gold Gain (a Shrine's Fortune).
  EncounterReward generateEncounterReward(Character character,
      Encounter encounter, Quest quest, QuestZone questZone,
      {double extraGain = 0}) {
    final RolledReward rolled;
    if (encounter.encounterType.isChestEncounter()) {
      rolled = rewardService.rollChest(encounter.chestRarity ?? Rarity.common);
    } else {
      final enemies = [
        // A summoned add or a boss's companion pays nothing (the boss
        // pays the room).
        for (final enemy in encounter.enemies)
          if (!enemy.isSummoned &&
              questZone.dataFor(enemy) != null &&
              questZone.dataFor(enemy)!.role != EnemyRole.companion)
            questZone.dataFor(enemy)!,
      ];
      final fight = rewardService.rollFight(enemies, zoneTier: questZone.tier);
      final bossItem = bossItemTableFor(encounter.encounterType);
      rolled = bossItem == null
          ? fight
          : RolledReward(
              xp: fight.xp,
              gold: fight.gold,
              materials: fight.materials,
              gearRarities: [...fight.gearRarities, _weighted(bossItem)],
              runeRarities: fight.runeRarities,
            );
    }
    return _toReward(rolled, character, encounter.id, quest, questZone,
        extraGain: extraGain);
  }

  // The completion bonus, paid only when the last room is cleared.
  EncounterReward generateCompletionReward(
          Character character, Quest quest, QuestZone questZone) =>
      _toReward(rewardService.rollCompletionBonus(questZone), character,
          EncounterReward.completionEncounterId(quest.id), quest, questZone);

  EncounterReward _toReward(RolledReward rolled, Character character,
      String encounterId, Quest quest, QuestZone questZone,
      {double extraGain = 0}) {
    // Exp Gain and Gold Gain from worn gear (no passive grants either).
    final gains = PlayerStatModifierStats.fromStatModifiers(
        character.equippedEquipmentList);
    rolled = RewardService.applyGainModifiers(
      rolled,
      expMultiplier: 1 + gains.expGainMultiplier + extraGain,
      goldMultiplier: 1 + gains.goldGainMultiplier + extraGain,
    );
    final rewardId = Uuid().v4();
    return EncounterReward(
      id: rewardId,
      encounterId: encounterId,
      questId: quest.id,
      xp: rolled.xp,
      gold: rolled.gold,
      equipmentRewards: [
        for (final rarity in rolled.gearRarities)
          EquipmentService.generateDrop(character,
              rarity: rarity, tier: questZone.tier, random: random),
      ],
      materialRewards: rolled.materials,
      runeRewards: [
        for (final rarity in rolled.runeRarities)
          RuneService.generate(character.id, character.characterClass,
                  rarity: rarity, random: random)
              .fromReward(rewardId),
      ],
    );
  }

  // What a completed run of [zone] pays on average, from this service's
  // structure numbers (the Forge's Q reads it).
  static ExpectedRunReward expectedRun(QuestZone zone) =>
      RewardService.expectedRun(zone,
          shape: RunShape.expected(zone),
          enemyCountWeights: enemyCountWeights,
          chestRarityWeights: chestRarityWeights);
}
