import 'package:flutter/foundation.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite/sqflite.dart';

// The in-game achievement hooks (C13; vault: Achievements/Overview, badge
// catalogue "Questing", class feats, "Forge, Runes, Lab, Shop"). One line
// at each place the game does something; every earn lands in the queue.
//
// - Nothing in a dev zone counts (Training Grounds, Room Tour).
// - A hook never breaks the game: a failure is logged and dropped.
// - With no game data loaded (most tests) every hook is a no-op.
class GameAchievements {
  final AchievementService? service;

  GameAchievements(DatabaseExecutor db)
      : service = AchievementService.forDb(db);

  GameAchievements.withService(this.service);

  // Whether the last quest ended in death, for Back on your feet.
  static const lastQuestDiedKey = 'meta:lastQuestDied';

  Future<void> _safely(Future<void> Function(AchievementService s) run) async {
    final s = service;
    if (s == null) return;
    try {
      await run(s);
    } catch (e, stack) {
      debugPrint('Achievement hook failed: $e\n$stack');
    }
  }

  // A plain counter (Forge, Runesmith, class feats).
  Future<void> count(String characterId, String key, {int by = 1}) =>
      _safely((s) => s.increment(characterId, key, by: by));

  // A won fight: every enemy in it is defeated.
  Future<void> fightWon(
          String characterId, Encounter encounter, QuestZone zone) =>
      _safely((s) async {
        if (zone.isDev) return;
        final enemies = encounter.enemies;
        if (enemies.isEmpty) return;
        await s.increment(characterId, AchievementMetrics.enemiesDefeated,
            by: enemies.length);
        final elites = enemies.where((e) => e.isElite).length;
        if (elites > 0) {
          await s.increment(characterId, AchievementMetrics.elitesDefeated,
              by: elites);
        }
        final miniBosses = enemies
            .where((e) => zone.dataFor(e)?.role == EnemyRole.miniBoss)
            .length;
        if (miniBosses > 0) {
          await s.increment(characterId, AchievementMetrics.miniBossesDefeated,
              by: miniBosses);
        }
        for (final id in {for (final e in enemies) e.enemyDataId}) {
          await s.recordFlag(
              characterId, '${AchievementMetrics.killPrefix}$id');
        }
        if (encounter.encounterType == EncounterType.enemyAmbush) {
          await s.increment(characterId, AchievementMetrics.ambushesSurvived);
        }
      });

  // A room that isn't a fight, done: a chest opened, a Shrine used, a
  // Campfire rested at, a Stranded Merchant met.
  Future<void> roomDone(
          String characterId, EncounterType type, QuestZone zone) =>
      _safely((s) async {
        if (zone.isDev) return;
        final metric = _roomMetric(type);
        if (metric != null) await s.increment(characterId, metric);
      });

  static String? _roomMetric(EncounterType type) {
    switch (type) {
      case EncounterType.chest:
        return AchievementMetrics.chestsOpened;
      case EncounterType.shrine:
        return AchievementMetrics.shrinesUsed;
      case EncounterType.campfire:
        return AchievementMetrics.campfiresRested;
      case EncounterType.strandedMerchant:
        return AchievementMetrics.merchantsMet;
      default:
        return null;
    }
  }

  // A reward paid (a room's or the completion bonus): gold earned, and an
  // Epic or Legendary drop.
  Future<void> rewardPaid(
          String characterId, EncounterReward reward, QuestZone zone) =>
      _safely((s) async {
        if (zone.isDev) return;
        if (reward.gold > 0) {
          await s.increment(characterId, AchievementMetrics.goldEarned,
              by: reward.gold);
        }
        final rarities = reward.equipmentRewards.map((e) => e.rarity);
        final epics = rarities.where((r) => r == Rarity.epic).length;
        final legendaries = rarities.where((r) => r == Rarity.legendary).length;
        if (epics > 0) {
          await s.increment(characterId, AchievementMetrics.epicDrops,
              by: epics);
        }
        if (legendaries > 0) {
          await s.increment(characterId, AchievementMetrics.legendaryDrops,
              by: legendaries);
        }
      });

  // A quest ended. A clear means the final boss fell (the last room is
  // always the boss room): Quests cleared, the zone's clears, its Zone
  // conquered flag, and Back on your feet if the one before ended in
  // death.
  Future<void> questEnded(
          String characterId, QuestZone zone, QuestEndReason reason) =>
      _safely((s) async {
        if (zone.isDev) return;
        final repo = s.repository;
        switch (reason) {
          case QuestEndReason.completed:
            await s.increment(characterId, AchievementMetrics.questsCleared);
            await s.increment(
                characterId, '${AchievementMetrics.clearsPrefix}${zone.id}');
            await s.recordFlag(
                characterId, '${AchievementMetrics.bossPrefix}${zone.id}');
            if (await repo.getCounter(characterId, lastQuestDiedKey) > 0) {
              await s.recordFlag(
                  characterId, AchievementMetrics.backOnYourFeet);
            }
            break;
          case QuestEndReason.fled:
            await s.increment(characterId, AchievementMetrics.questsFled);
            break;
          case QuestEndReason.defeated:
            break;
        }
        await repo.setCounter(characterId, lastQuestDiedKey,
            reason == QuestEndReason.defeated ? 1 : 0);
      });

  // A cast landed: its biggest hit (damage over time left out), and a
  // Rogue's ambush.
  Future<void> castDone(
          String characterId, SkillData skill, Iterable<CombatEvent> events) =>
      _safely((s) async {
        var best = 0;
        for (final e in events) {
          if (e.kind != CombatEventKind.damage ||
              e.cause == CombatEventCause.tick ||
              e.cause == CombatEventCause.enemyAttack ||
              e.targetId == characterId) {
            continue;
          }
          final hit = e.amount + e.absorbed;
          if (hit > best) best = hit;
        }
        if (best > 0) {
          await s.recordBest(characterId, AchievementMetrics.bigHit, best);
        }
        if (skill.isAmbush && skill.characterClass == CharacterClass.rogue) {
          await s.increment(characterId, AchievementMetrics.rogueAmbushes);
        }
      });
}
