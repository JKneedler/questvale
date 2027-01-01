import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'dart:math';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';

// What a Rage gain did: the bar after it, how much went in, and how much
// was past the cap (wasted, or Frenzy stacks with the Tier 4 passive).
class RageGain {
  final WarriorRage rage;
  final int gained;
  final int overflow;

  const RageGain(
      {required this.rage, required this.gained, required this.overflow});
}

// What a Rage spender took from the bar on a cast.
class RageSpend {
  final WarriorRage? rage;
  final int spent;

  const RageSpend({this.rage, this.spent = 0});

  static const none = RageSpend();
}

// The Warrior's Rage rules (vault: Warrior skill tree, "Core Resource:
// Rage"). The pure statics hold the formulas so they're testable without a
// database; the instance methods read and write the bar.
//
// - Rage per enemy hit = the hit's raw size (before damage reduction,
//   Armor, block and shield) ÷ the Warrior's base max HP (class + level,
//   not gear) × 250, floored at 10 and capped at 50 per hit. Rage
//   multipliers (Brace, Hot-Blooded, …) apply after that clamp.
// - DoT ticks on the Warrior give Rage by the same formula with no floor.
// - The bar is 0–100; what goes past the cap is overflow.
// - It lasts the quest and is emptied when the quest ends.
class RageService {
  static const perHitScale = 250.0;
  static const hitFloor = 10;
  static const hitCeiling = 50;

  final CharacterRepository characterRepository;

  RageService({required this.characterRepository});

  // The HP Rage measures hits against: class base + level, without gear's
  // Max HP % (vault: Rage bar — Health gear never shrinks Rage per hit).
  static int baseMaxHealthFor(Character character) =>
      character.characterClass.baseMaxHealth +
      character.characterClass.healthPerLevel * (character.level - 1);

  // Rage from an enemy attack of [rawDamage] on a Warrior with
  // [baseMaxHealth]. [multiplier] is every Rage bonus that applies to this
  // hit (1 = none). A hit with no damage gives nothing. Pure.
  static int rageFromHit(int rawDamage, int baseMaxHealth,
      {double multiplier = 1}) {
    if (rawDamage <= 0 || baseMaxHealth <= 0) return 0;
    final base = (rawDamage / baseMaxHealth * perHitScale)
        .clamp(hitFloor.toDouble(), hitCeiling.toDouble());
    return (base * multiplier).round();
  }

  // Rage from a DoT tick of [rawTick] (its size before Armor/resist and
  // shield): the same formula with no floor. Pure.
  static int rageFromTick(int rawTick, int baseMaxHealth,
      {double multiplier = 1}) {
    if (rawTick <= 0 || baseMaxHealth <= 0) return 0;
    final base =
        min(hitCeiling.toDouble(), rawTick / baseMaxHealth * perHitScale);
    return (base * multiplier).round();
  }

  // [rage] plus [amount], capped at [cap]; the rest is overflow. Pure.
  static RageGain add(WarriorRage rage, int amount,
      {int cap = WarriorRage.cap}) {
    if (amount <= 0) {
      return RageGain(rage: rage, gained: 0, overflow: 0);
    }
    final room = max(0, cap - rage.rage);
    final gained = min(room, amount);
    return RageGain(
        rage: rage.copyWith(rage: rage.rage + gained),
        gained: gained,
        overflow: amount - gained);
  }

  // Whether [rage] can pay [cost]. Pure.
  static bool canPay(RageCost cost, int rage) => rage >= cost.minimum;

  // Whether a Warrior holding [rage] can cast [skillData] (always true for
  // a caster without a Rage bar). Pure.
  static bool canCast(SkillData skillData, WarriorRage? rage) =>
      rage == null || canPay(skillData.rageCost, rage.rage);

  // The price as shown on a skill: "30 Rage", or "All Rage (50+)". Null for
  // Rage-free skills. Pure.
  static String? costLabel(RageCost cost) {
    if (cost.isNone) return null;
    return cost.spendAll ? 'All Rage (${cost.amount}+)' : '${cost.amount} Rage';
  }

  // What paying [cost] takes from [rage]: the fixed price, or the whole bar
  // for a spend-all finisher. Pure.
  static int amountSpent(RageCost cost, int rage) {
    if (cost.isNone) return 0;
    return cost.spendAll ? rage : min(rage, cost.amount);
  }

  Future<WarriorRage> rageOf(String characterId) =>
      characterRepository.getWarriorRage(characterId);

  Future<RageGain> gain(String characterId, int amount) async {
    final current = await rageOf(characterId);
    final result = add(current, amount);
    if (result.gained > 0) {
      await characterRepository.updateWarriorRage(result.rage);
      CombatEvents.resource(CombatResource.rage, result.gained);
      // Achievements: the bar just filled.
      if (result.rage.rage >= WarriorRage.cap) {
        await GameAchievements(characterRepository.db)
            .count(characterId, AchievementMetrics.rageFilled);
      }
    }
    return result;
  }

  // Spends [skillData]'s Rage cost. The cast was already checked against
  // canPay, so this never goes below 0.
  Future<RageSpend> spendFor(SkillData skillData, Character caster) async {
    final cost = skillData.rageCost;
    if (cost.isNone) return RageSpend.none;
    final current = await rageOf(caster.id);
    final spent = amountSpent(cost, current.rage);
    final updated = current.copyWith(rage: current.rage - spent);
    await characterRepository.updateWarriorRage(updated);
    CombatEvents.resource(CombatResource.rage, -spent, skillId: skillData.id);
    return RageSpend(rage: updated, spent: spent);
  }

  // Sets the bar (developer tools), clamped to 0–cap.
  Future<WarriorRage> set(String characterId, int rage) async {
    final updated = (await rageOf(characterId))
        .copyWith(rage: rage.clamp(0, WarriorRage.cap).toInt());
    await characterRepository.updateWarriorRage(updated);
    return updated;
  }

  // Rage resets to 0 when the quest ends (cleared, fled or dead — vault:
  // Skills Overview, class-resource lifetime), and Unyielding is ready
  // again.
  Future<void> empty(String characterId) => characterRepository
      .updateWarriorRage(WarriorRage(characterId: characterId));

  // Unyielding's once-per-quest use.
  Future<void> markUnyieldingUsed(String characterId) async =>
      characterRepository.updateWarriorRage(
          (await rageOf(characterId)).copyWith(unyieldingUsed: true));
}
