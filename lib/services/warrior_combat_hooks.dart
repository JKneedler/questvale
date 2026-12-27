import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/battle_sense.dart';
import 'package:questvale/data/skills/brace.dart';
import 'package:questvale/data/skills/slash.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Warrior's event-driven rules (vault: Warrior skill tree):
// - Rage: every enemy hit that lands gives Rage from its raw size, after
//   the attack resolves; DoT ticks on the Warrior give Rage with no floor.
// - Hot-Blooded: +% Rage from hits and ticks.
// - Brace: hits that land on Brace's shield (the Braced self-buff) give
//   +25% Rage; Braced ends when the shield breaks.
// - The nameplate preview: what each enemy's next attack would give.
// - Openings (Battle Sense): an enemy whose attack hits is left Open until
//   its next attack; the next cast hit on it (not Slash) spends it for the
//   counter bonus.
// - Retaliation (strikeBack): Physical self-firing hits back at enemies.
class WarriorCombatHooks extends ClassCombatHooks {
  final Character character;
  final PlayerCombatStats playerCombatStats;
  // The Warrior's owned active skills by id, with level and Mastery.
  final Map<String, BaseActiveSkill> ownedSkills;

  WarriorCombatHooks({
    required this.character,
    required this.playerCombatStats,
    required this.ownedSkills,
  });

  int get _baseMaxHealth => RageService.baseMaxHealthFor(character);

  double get _hotBlooded => playerCombatStats.statModifierStats.rageGain;

  // Openings are opt-in: owning Battle Sense turns them on.
  bool get openingsOn =>
      character.skills.any((s) => s.skillId == BattleSense.skillId);

  // The counter bonus on an Open target: Battle Sense plus gear's Counter
  // Damage %, as a separate multiplier (outside the +% pool).
  double get counterBonus =>
      playerCombatStats.statModifierStats.counterDamageMultiplier;

  // Whether a cast of [skillData] spends Openings: every cast hit but the
  // basic attack (Counter Slash, its Mastery, changes that later). Pure.
  static bool spendsOpenings(SkillData skillData) =>
      skillData.id != Slash.skillId;

  // Every Rage bonus on a direct hit, added together: Hot-Blooded, and
  // Brace when the hit lands on its shield. Pure.
  static double hitMultiplier(
          {double hotBlooded = 0, bool onBracedShield = false}) =>
      1 + hotBlooded + (onBracedShield ? Brace.rageBonus : 0);

  Future<bool> _braced(StatusEffectService statuses, String id) async =>
      await statuses.statusEffectRepository
          .getInstance(id, StatusEffectType.braced) !=
      null;

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    final id = event.character.id;
    final braced = await _braced(statuses, id);
    final rage = RageService.rageFromHit(event.rawDamage, _baseMaxHealth,
        multiplier: hitMultiplier(
            hotBlooded: _hotBlooded,
            onBracedShield: braced && event.shieldAbsorbed > 0));
    if (rage > 0) {
      await RageService(characterRepository: combat.characterRepository)
          .gain(id, rage);
    }
    // The attacker is left Open until its next attack (reconcile cleared
    // any old Opening as this attack started).
    if (openingsOn) {
      await statuses.setMarker(event.attacker.id, CombatMarkerType.open);
    }
    // Brace's bonus lasts as long as its shield.
    if (braced && event.shieldBroke) {
      await statuses.removeEffect(id, StatusEffectType.braced);
    }
    return PlayerHitOutcome.none;
  }

  @override
  Future<double> castHitMultiplier(
      StatusEffectService statuses, String enemyId, SkillData skillData) async {
    if (!openingsOn || !spendsOpenings(skillData)) return 1;
    if (!await statuses.spendMarker(enemyId, CombatMarkerType.open)) return 1;
    return 1 + counterBonus;
  }

  // Retaliation and the Warrior's other strike-backs (Retaliate, Spiked
  // Guard, Wrath): [raw] Physical damage at [targetId] before the +% pool,
  // which it gets (Physical %, War Cry, Low-Health Damage %). Self-firing:
  // ignores Armor, never crits, never spends or makes Openings, and heals
  // through lifesteal, returned in the result for the caller to apply.
  // [currentHealth] is the Warrior's HP now, for Low-Health Damage %.
  Future<DamageResult> strikeBack(CombatService combat,
      {required String targetId,
      required double raw,
      required int currentHealth}) async {
    final lines = <double>[
      await combat.statusEffectService.selfBuffDamageBonus(character.id),
      CombatService.lowHealthLine(currentHealth, playerCombatStats.maxHealth,
          playerCombatStats.statModifierStats),
    ].where((l) => l > 0);
    final pooled = raw *
        DamageFormula.damageBonusMultiplier(playerCombatStats.damageBonusLines(
            DamageType.physical,
            source: DamageSource.selfFiring,
            extraLines: lines));
    return combat.applySelfFiringDamage(
      raw: pooled,
      damageType: DamageType.physical,
      playerCombatStats: playerCombatStats,
      enemyId: targetId,
      ignoreArmor: true,
    );
  }

  @override
  Future<void> onPlayerDotTick(
      StatusEffectService statuses, String characterId, int rawTick) async {
    final rage = RageService.rageFromTick(rawTick, _baseMaxHealth,
        multiplier: 1 + _hotBlooded);
    if (rage > 0) {
      await RageService(characterRepository: statuses.characterRepository)
          .gain(characterId, rage);
    }
  }

  // Assumes the hit lands on Brace's shield if it's up now.
  @override
  Future<int?> resourcePreviewForAttack(
      StatusEffectService statuses, String characterId, int rawDamage) async {
    final shield = await statuses.statusEffectRepository
        .getInstance(characterId, StatusEffectType.shield);
    final onBraced =
        (shield?.magnitude ?? 0) > 0 && await _braced(statuses, characterId);
    return RageService.rageFromHit(rawDamage, _baseMaxHealth,
        multiplier:
            hitMultiplier(hotBlooded: _hotBlooded, onBracedShield: onBraced));
  }
}
