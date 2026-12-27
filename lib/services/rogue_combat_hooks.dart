import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/shadowstep.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Rogue's event-driven rules (vault: Rogue skill tree):
// - Tricks: a Rigged enemy's next attack springs its trick. A partial
//   trick's share is already in the damage-reduction pool (Tripwire: half,
//   StatusEffectService.damageReductionSources); after the hit the marker
//   clears, the trick deals its self-firing damage, and the bar refills
//   +25 Shadow (plus Keen Eye's extra).
// - Shadowstep: the next attack on the Rogue deals 50% less, and the next
//   damaging cast gets +25% crit chance; the buff ends once both are used.
// - The nameplate preview: the Shadow a rigged enemy's attack would give.
class RogueCombatHooks extends ClassCombatHooks {
  final Character character;
  final PlayerCombatStats playerCombatStats;
  // The Rogue's owned active skills by id, with level and Mastery.
  final Map<String, BaseActiveSkill> ownedSkills;

  RogueCombatHooks({
    required this.character,
    required this.playerCombatStats,
    required this.ownedSkills,
  });

  // The Shadow a sprung trick refills: +25, plus Keen Eye's extra.
  int get trickRefill =>
      ShadowService.trickRefill +
      playerCombatStats.statModifierStats.trickRefill.round();

  // A sprung trick's raw damage for [trick]: its multiplier times the
  // Rogue's Physical attack power as self-firing damage, with Trick
  // Damage % (Cunning) in the pool. Uses the Rogue's skill level and stats
  // at spring time.
  double springDamage(RogueTrick trick, {bool targetIsEliteOrBoss = false}) {
    final multiplier = _springMultiplier(trick);
    if (multiplier <= 0) return 0;
    return multiplier *
        playerCombatStats.attackPowerWith(DamageType.physical,
            source: DamageSource.selfFiring,
            targetIsEliteOrBoss: targetIsEliteOrBoss,
            extraLines: [playerCombatStats.statModifierStats.trickDamage]);
  }

  double _springMultiplier(RogueTrick trick) {
    switch (trick) {
      case RogueTrick.tripwire:
        final owned = ownedSkills[Tripwire.skillId];
        return owned is Tripwire
            ? owned.springMultiplier
            : Tripwire.defaultMultiplier;
    }
  }

  Future<StatusEffectInstance?> _shadowstep(StatusEffectService statuses) =>
      statuses.statusEffectRepository
          .getInstance(character.id, StatusEffectType.shadowstep);

  // Whether Shadowstep's defensive part is still unused. Pure.
  static bool defenceUnused(StatusEffectInstance? buff) =>
      buff != null && buff.stacks >= Shadowstep.defenceUnused;

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    var heal = 0;
    var changed = false;

    // Shadowstep softened this hit: its defensive part is used.
    final step = await _shadowstep(statuses);
    if (defenceUnused(step)) {
      await _useShadowstepPart(statuses, step!, defence: true);
    }

    final trick = await statuses.riggedTrick(event.attacker.id);
    if (trick != null) {
      await statuses.clearMarker(event.attacker.id, CombatMarkerType.rigged);
      final raw = springDamage(trick,
          targetIsEliteOrBoss:
              combat.enemyDataFor(event.attacker)?.role.isEliteOrBoss ?? false);
      if (raw > 0 && event.attacker.currentHealth > 0) {
        final result = await combat.applySelfFiringDamage(
          raw: raw,
          damageType: DamageType.physical,
          playerCombatStats: playerCombatStats,
          enemyId: event.attacker.id,
        );
        heal += result.lifestealHeal;
        changed = true;
      }
      await ShadowService(characterRepository: statuses.characterRepository)
          .gain(character.id, trickRefill);
    }
    return PlayerHitOutcome(lifestealHeal: heal, enemiesChanged: changed);
  }

  // Uses one part of Shadowstep; the buff ends when both are used.
  Future<void> _useShadowstepPart(
      StatusEffectService statuses, StatusEffectInstance buff,
      {bool defence = false, bool crit = false}) async {
    final stacks = defence ? 1 : buff.stacks;
    final magnitude = crit ? 0.0 : buff.magnitude;
    if (stacks < Shadowstep.defenceUnused && magnitude <= 0) {
      await statuses.removeEffect(character.id, StatusEffectType.shadowstep);
      return;
    }
    await statuses.statusEffectRepository
        .upsertInstance(buff.copyWith(stacks: stacks, magnitude: magnitude));
  }

  // Shadowstep's defensive part: the next attack on the Rogue deals 50%
  // less (pooled with the other damage-reduction sources).
  @override
  Future<List<double>> playerDamageReductionSources(
      StatusEffectService statuses) async {
    final step = await _shadowstep(statuses);
    return [if (defenceUnused(step)) Shadowstep.damageReduction];
  }

  // Shadowstep's other part: the next damaging cast's hits get +25% crit
  // chance. Rigging a trick isn't a hit, so it doesn't use it.
  @override
  Future<double> takeCastCritBonus(StatusEffectService statuses,
      String casterId, SkillData skillData) async {
    if (skillData.category == SkillCategory.trick) return 0;
    final step = await _shadowstep(statuses);
    if (step == null || step.magnitude <= 0) return 0;
    final bonus = step.magnitude;
    await _useShadowstepPart(statuses, step, crit: true);
    return bonus;
  }

  // The nameplate preview: a rigged enemy's attack refills Shadow.
  @override
  Future<int?> resourcePreviewForAttack(
      StatusEffectService statuses, String characterId, int rawDamage,
      {String? attackerId}) async {
    if (attackerId == null) return null;
    return await statuses.riggedTrick(attackerId) == null ? null : trickRefill;
  }
}
