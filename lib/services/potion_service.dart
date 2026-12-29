import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';

// Why a misc potion wasn't drunk, or that it was.
enum PotionDrinkOutcome { drank, noQuest, notEquipped, used }

class PotionDrinkResult {
  final PotionDrinkOutcome outcome;
  // Enemy statuses (and marks) the drink cleansed.
  final int cleansed;
  // Shield it granted (Brine Elixir); in a fight it lands now, otherwise
  // at the next fight's start.
  final int shield;

  const PotionDrinkResult(this.outcome, {this.cleansed = 0, this.shield = 0});

  bool get drank => outcome == PotionDrinkOutcome.drank;
}

// One equipped misc potion as the combat Potions sheet shows it.
class EquippedPotion {
  final Potion potion;
  final int level;
  final int slot;
  // Its row in the running quest, once drunk there.
  final QuestPotion? drunk;

  const EquippedPotion(
      {required this.potion,
      required this.level,
      required this.slot,
      this.drunk});

  bool get used => drunk != null;
  int get fightsLeft => drunk?.fightsLeft ?? 0;
}

// The misc potion loadout: how many slots the character has, and what's in
// each (null = empty).
class PotionLoadout {
  final int slotCount;
  final List<CharacterPotion?> slots;
  final List<CharacterPotion> owned;

  const PotionLoadout(
      {required this.slotCount, required this.slots, required this.owned});
}

// Misc potions in play (vault: Potions/Overview; C3). The loadout holds
// 1–3 brewed potions (BrewingRank.slotsFor), set in town and locked while a
// quest runs. Each equipped potion is drunk once per quest, for no AP, in
// any room; its buff lasts Potion.fights fights, counting down as each is
// won (the fight it's drunk in counts as the first). Buffs are read where
// their pools are: PlayerCombatStats (resist, Tenacity, Status Duration)
// and StatusEffectService (+% damage, damage reduction, Unmake).
class PotionService {
  final Database db;
  late final PotionRepository potionRepository;
  late final QuestRepository questRepository;
  late final EncounterRepository encounterRepository;
  late final StatusEffectService statusEffectService;

  // A potion Shield's clock: it lasts its fights, not hours, so this only
  // has to outlast one fight.
  static const shieldDuration = Duration(days: 3);

  PotionService({required this.db}) {
    potionRepository = PotionRepository(db: db);
    questRepository = QuestRepository(db: db);
    encounterRepository = EncounterRepository(db: db);
    statusEffectService = StatusEffectService(db: db);
  }

  Future<Quest?> _runningQuest(String characterId) async {
    final quest = await questRepository.getQuest(characterId);
    if (quest == null || quest.completedAt != null) return null;
    return quest;
  }

  Future<bool> inQuest(String characterId) async =>
      await _runningQuest(characterId) != null;

  Future<PotionLoadout> loadoutOf(
      String characterId, int characterLevel) async {
    final owned = await potionRepository.getPotions(characterId);
    final total = owned.fold<int>(0, (sum, p) => sum + p.level);
    final count = BrewingRank.slotsFor(
        characterLevel: characterLevel, totalLevels: total);
    return PotionLoadout(
        slotCount: count,
        slots: [
          for (var i = 0; i < count; i++)
            owned.firstWhereOrNull((p) => p.slot == i)
        ],
        owned: owned);
  }

  // What the bonuses of [characterId]'s running potions add up to.
  Future<PotionBonuses> bonusesFor(String characterId) async =>
      PotionBonuses.of(
          await potionRepository.getRunningQuestPotions(characterId));

  // Equips [potionId] in [slot], or takes it out (null). Not while a
  // quest runs (the loadout is set in town), and only into a slot the
  // character has. Returns whether it changed.
  Future<bool> equip(String characterId, String potionId, int? slot,
      {required int characterLevel}) async {
    if (await inQuest(characterId)) return false;
    final loadout = await loadoutOf(characterId, characterLevel);
    if (!loadout.owned.any((p) => p.potionId == potionId)) return false;
    if (slot != null && (slot < 0 || slot >= loadout.slotCount)) return false;
    await potionRepository.setSlot(characterId, potionId, slot);
    return true;
  }

  // The equipped potions, with what's been drunk in the running quest.
  Future<List<EquippedPotion>> equippedOf(
      String characterId, int characterLevel) async {
    final loadout = await loadoutOf(characterId, characterLevel);
    final quest = await _runningQuest(characterId);
    final drunk = quest == null
        ? const <QuestPotion>[]
        : await potionRepository.getQuestPotions(quest.id);
    final result = <EquippedPotion>[];
    for (var i = 0; i < loadout.slots.length; i++) {
      final row = loadout.slots[i];
      final potion = row == null ? null : Potion.byId(row.potionId);
      if (row == null || potion == null) continue;
      result.add(EquippedPotion(
          potion: potion,
          level: row.level,
          slot: i,
          drunk: drunk.firstWhereOrNull((d) => d.potionId == row.potionId)));
    }
    return result;
  }

  // Drinks [potionId]: its cleanse at once, then its buff for
  // Potion.fights fights. [maxHealth] sizes Brine Elixir's Shield;
  // [shieldCap] is the most Shield the player can hold.
  Future<PotionDrinkResult> drink(String characterId, String potionId,
      {required int characterLevel,
      required int maxHealth,
      required int shieldCap}) async {
    final quest = await _runningQuest(characterId);
    if (quest == null) {
      return const PotionDrinkResult(PotionDrinkOutcome.noQuest);
    }
    final equipped = (await equippedOf(characterId, characterLevel))
        .firstWhereOrNull((e) => e.potion.id == potionId);
    if (equipped == null) {
      return const PotionDrinkResult(PotionDrinkOutcome.notEquipped);
    }
    if (equipped.used) return const PotionDrinkResult(PotionDrinkOutcome.used);
    final potion = equipped.potion;
    final level = equipped.level;

    var cleansed = 0;
    switch (potion.cleanse) {
      case PotionCleanse.byLevel:
        cleansed = await statusEffectService.cleansePlayer(characterId,
            count: Potion.cleanseCountAt(level));
        break;
      case PotionCleanse.allWithMarks:
        cleansed =
            await statusEffectService.cleansePlayer(characterId, marks: true);
        break;
      case PotionCleanse.none:
        break;
    }

    var shield = 0;
    for (final effect in potion.effects) {
      if (effect.kind == PotionEffectKind.shield) {
        shield = roundHalfToEven(maxHealth * effect.valueAt(level));
      }
    }
    final encounter = await encounterRepository.getEncounterByQuestId(quest.id);
    final inFight = encounter != null &&
        encounter.completedAt == null &&
        encounter.encounterType.isCombatEncounter();
    if (shield > 0 && inFight) {
      await statusEffectService.applyShield(
          targetId: characterId,
          encounterId: encounter.id,
          magnitude: shield,
          duration: shieldDuration,
          maxMagnitude: shieldCap);
    }

    await potionRepository.deleteOtherQuestPotions(characterId, quest.id);
    await potionRepository.upsertQuestPotion(QuestPotion(
        questId: quest.id,
        characterId: characterId,
        potionId: potion.id,
        level: level,
        fightsLeft: potion.hasBuff ? Potion.fights : 0,
        shieldLeft: shield));
    return PotionDrinkResult(PotionDrinkOutcome.drank,
        cleansed: cleansed, shield: shield);
  }

  // A fight was won: every running buff has one fight fewer. Brine
  // Elixir's Shield keeps what's left of the player's Shield, up to its
  // own (it's granted again as the next fight starts).
  Future<void> countDownFight(String characterId) async {
    final running = await potionRepository.getRunningQuestPotions(characterId);
    if (running.every((p) => !p.isActive)) return;
    final held = (await statusEffectService.statusEffectRepository
                .getInstance(characterId, StatusEffectType.shield))
            ?.magnitude
            .round() ??
        0;
    for (final row in running.where((p) => p.isActive)) {
      final fights = row.fightsLeft - 1;
      await potionRepository.upsertQuestPotion(row.copyWith(
          fightsLeft: fights,
          shieldLeft: fights <= 0 ? 0 : min(row.shieldLeft, held)));
    }
  }

  // A fight starts: Brine Elixir's Shield (what's left of it) comes back.
  Future<void> onFightStart(String characterId, String encounterId,
      {required int shieldCap}) async {
    for (final row
        in await potionRepository.getRunningQuestPotions(characterId)) {
      if (!row.isActive || row.shieldLeft <= 0) continue;
      await statusEffectService.applyShield(
          targetId: characterId,
          encounterId: encounterId,
          magnitude: row.shieldLeft,
          duration: shieldDuration,
          maxMagnitude: shieldCap);
    }
  }
}
