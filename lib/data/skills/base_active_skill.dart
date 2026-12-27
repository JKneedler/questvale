import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/mastery_service.dart';

abstract class BaseActiveSkill {
  final String id;
  final SkillData data;
  final int level;

  // This skill's Mastery for the caster (vault: Skills Overview →
  // Mastery). Set by SkillService.getSkillById from the owned
  // CharacterSkill; SkillMastery.none for previews. A skill's Mastery
  // effect checks [isMastered] and reads token steps from it.
  SkillMastery mastery = SkillMastery.none;

  BaseActiveSkill({
    required this.id,
    required this.data,
    required this.level,
  });

  bool get isMastered => mastery.isMastered;

  String get description;

  // Shared 'x%' description-template formatter — a SkillEffectComponent's
  // baseValue is stored as a fraction (1.5 == 150%), so every skill needs
  // the same *100 conversion when substituting into its description
  // string.
  String percentText(double? value) => '${((value ?? 0) * 100).round()}%';

  // Same template `description` renders, but with the real, already-
  // computed final amount substituted for the level-scaled percentage —
  // used specifically by the combat screen's skill-target view
  // (QuestVitalsAndSkillsCard's _SkillTargetContent), where (unlike the
  // Skills Gear-Up/upgrade screen `description` itself is written for,
  // which has no caster to compute real stats against yet) the actual
  // number a cast will deal/grant is fully knowable ahead of casting.
  // Default falls back to `description` verbatim; only skills with a real
  // damage/shield component need to override it — see each subclass.
  String combatDescription(PlayerCombatStats playerCombatStats) => description;

  // Shared rounding helper for combatDescription overrides — the same
  // math basicEnemyDamage/CombatService.applyDamage ultimately run
  // (valueAtLevel * attackPowerFor(damageType)), so a shown number can't
  // drift from what actually lands when the skill is cast.
  int realDamageAmount(PlayerCombatStats playerCombatStats) {
    final damage = data.damageEffect;
    if (damage == null) return 0;
    return (damage.valueAtLevel(level) *
            playerCombatStats
                .attackPowerFor(damage.damageType ?? SkillDamageType.physical))
        .round();
  }

  // A shield worth [fractionOfMaxHp] of max HP, grown by Shield Strength %
  // (gear and Kindling Spirit, vault: Mage skill tree). The holder's max HP
  // cap is applied when it lands (StatusEffectService.applyShield).
  static int shieldAmount(
          double fractionOfMaxHp, PlayerCombatStats playerCombatStats) =>
      (fractionOfMaxHp *
              playerCombatStats.maxHealth *
              playerCombatStats.shieldStrengthMultiplier)
          .round();

  // This skill's shield at its level (FrostArmor/HoarfrostBurst's
  // execute() and their combat descriptions use the same number).
  int realShieldAmount(PlayerCombatStats playerCombatStats) => shieldAmount(
      data.shieldEffect?.valueAtLevel(level) ?? 0, playerCombatStats);

  // Burn's shape for every Mage source (vault: "5% ATK over 6h" per
  // stack); Kindle sets its own per-stack size.
  static const burnDuration = Duration(hours: 6);
  static const burnTickPercentOfAttackPower = 0.05;

  // One Burn stack's tick against [target], fixed now at cast time (ticks
  // reuse it rather than re-reading the caster's stats later). The tick is
  // self-firing Fire damage, so its +% pool is Fire % plus Burn Damage %
  // (and Elite & Boss % against one), added together once (B10).
  static int burnTickDamage(CombatService combatService,
          PlayerCombatStats playerCombatStats, Enemy target,
          {double percentOfAttackPower = burnTickPercentOfAttackPower}) =>
      (percentOfAttackPower *
              playerCombatStats.attackPowerWith(
                DamageType.fire,
                source: DamageSource.selfFiring,
                targetIsEliteOrBoss:
                    combatService.enemyDataFor(target)?.role.isEliteOrBoss ??
                        false,
                extraLines: [
                  playerCombatStats.statModifierStats.burnDamageMultiplier
                ],
              ))
          .round();

  // Puts [stacks] Burn stacks on [target] (merged per the vault's rule,
  // up to [stackCap]). False when it's Fire-immune and nothing landed.
  static Future<bool> burn(
    CombatService combatService,
    PlayerCombatStats playerCombatStats,
    Enemy target,
    SkillCastContext context, {
    int stacks = 1,
    int? stackCap,
    double percentOfAttackPower = burnTickPercentOfAttackPower,
  }) =>
      combatService.statusEffectService.applyBurn(
        targetId: target.id,
        encounterId: context.encounterId,
        tickDamage: burnTickDamage(combatService, playerCombatStats, target,
            percentOfAttackPower: percentOfAttackPower),
        applicationDuration: burnDuration,
        stacks: stacks,
        stackCap: stackCap ?? playerCombatStats.burnStackCap,
        durationMultiplier: playerCombatStats.statusDurationMultiplier,
      );

  // Poison's shape for the Rogue (vault: Envenom, "4% attack power per
  // stack per 30-min tick, 6h").
  static const poisonDuration = Duration(hours: 6);
  static const poisonTickPercentOfAttackPower = 0.04;

  // One Poison stack's tick against [target], fixed now at cast time. The
  // tick is self-firing Poison damage, so its pool is Poison % (Cunning
  // included) and Elite & Boss % against one.
  static int poisonTickDamage(CombatService combatService,
          PlayerCombatStats playerCombatStats, Enemy target,
          {double percentOfAttackPower = poisonTickPercentOfAttackPower}) =>
      (percentOfAttackPower *
              playerCombatStats.attackPowerWith(
                DamageType.poison,
                source: DamageSource.selfFiring,
                targetIsEliteOrBoss:
                    combatService.enemyDataFor(target)?.role.isEliteOrBoss ??
                        false,
              ))
          .round();

  // Puts [stacks] Poison stacks on [target] (weighted merge, up to the
  // caster's cap). False when it's Poison-immune and nothing landed.
  static Future<bool> poison(
    CombatService combatService,
    PlayerCombatStats playerCombatStats,
    Enemy target,
    SkillCastContext context, {
    int stacks = 1,
    double percentOfAttackPower = poisonTickPercentOfAttackPower,
    Duration duration = poisonDuration,
  }) =>
      poisonOn(combatService, playerCombatStats, target, context.encounterId,
          stacks: stacks,
          percentOfAttackPower: percentOfAttackPower,
          duration: duration);

  // The same outside a cast (a sprung Caltrops, Miasma, a burst Dormant
  // Toxin). Venomcraft's hours are added to [duration].
  static Future<bool> poisonOn(
    CombatService combatService,
    PlayerCombatStats playerCombatStats,
    Enemy target,
    String encounterId, {
    int stacks = 1,
    double percentOfAttackPower = poisonTickPercentOfAttackPower,
    Duration duration = poisonDuration,
  }) async {
    if (stacks <= 0) return false;
    // Dirty Fighting: Poison on an Exposed or Rigged enemy gains stacks.
    final dirty = playerCombatStats.statModifierStats.dirtyFighting.round();
    if (dirty > 0) {
      final statuses = combatService.statusEffectService;
      final exposed = await statuses.statusEffectRepository
              .getInstance(target.id, StatusEffectType.exposed) !=
          null;
      if (exposed ||
          await statuses.hasMarker(target.id, CombatMarkerType.rigged)) {
        stacks += dirty;
      }
    }
    final statuses = combatService.statusEffectService;
    final landed = await statuses.applyPoison(
      targetId: target.id,
      encounterId: encounterId,
      tickDamage: poisonTickDamage(combatService, playerCombatStats, target,
          percentOfAttackPower: percentOfAttackPower),
      applicationDuration: duration + playerCombatStats.poisonDurationBonus,
      stacks: stacks,
      stackCap: playerCombatStats.poisonStackCap,
      durationMultiplier: playerCombatStats.statusDurationMultiplier,
    );
    // Creeping Venom's clock starts when the Poison does.
    if (landed &&
        playerCombatStats.statModifierStats.creepingVenom > 0 &&
        !await statuses.hasMarker(target.id, CombatMarkerType.creeping)) {
      await statuses.setMarker(target.id, CombatMarkerType.creeping,
          setAt: Clock.now());
    }
    return landed;
  }

  // Rigs [trick] on each of [targets]; with no target and Master of
  // Tricks (Tier 5), on the Rogue instead (aimed at themselves).
  static Future<void> rigTargets(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targets,
      SkillCastContext context,
      RogueTrick trick) async {
    final statuses = combatService.statusEffectService;
    if (targets.isEmpty) {
      if (playerCombatStats.statModifierStats.masterOfTricks > 0) {
        await statuses.rig(context.caster.id, trick);
      }
      return;
    }
    for (final enemy in targets) {
      await statuses.rig(enemy.id, trick);
    }
  }

  // The Rogue's Exposed on [enemyId] for [duration], plus Lethality's
  // hours, grown by Status Duration %.
  static Future<void> expose(
          CombatService combatService,
          PlayerCombatStats playerCombatStats,
          String enemyId,
          String encounterId,
          Duration duration) =>
      combatService.statusEffectService.applyExposed(
          targetId: enemyId,
          encounterId: encounterId,
          duration: duration + playerCombatStats.exposedDurationBonus,
          durationMultiplier: playerCombatStats.statusDurationMultiplier);

  // context is everything CombatService.castSkill already resolved before
  // execute() ever runs — AP was checked/spent, the cooldown was checked/
  // armed, and the caster's class resource (Mote generation/consumption for
  // Mage; nothing yet for Warrior/Rogue) was resolved via
  // ClassResourceResolver. Mage skills read context.moteResult exactly like
  // they used to read the old bare moteResult parameter this replaced.
  // Skills that don't interact with any of that can just ignore it.
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    return;
  }

  // damageMultiplierOverride lets a mote-consumer skill (Ember Burst,
  // Hoarfrost Burst) pass a multiplier computed from motesConsumed instead
  // of the flat data.damageEffect.baseValue every other skill uses as-is.
  Future<List<DamageResult>> basicEnemyDamage(
    CombatService combatService,
    PlayerCombatStats playerCombatStats,
    List<Enemy> enemies, {
    double? damageMultiplierOverride,
    Iterable<double> extraDamageLines = const [],
    double armorPiercing = 0,
    double critChanceBonus = 0,
  }) async {
    final damageEffect = data.damageEffect;
    List<DamageResult> damageResults = [];
    for (int i = 0; i < enemies.length; i++) {
      if (data.targetingType == SkillTargetingType.singleEnemy && i != 0) break;

      final damageData = DamageData(
          damageMultiplier: damageMultiplierOverride ??
              damageEffect?.valueAtLevel(level) ??
              1,
          damageType: damageEffect?.damageType ?? SkillDamageType.physical);
      final damageResult = await combatService.applyDamage(
          damageData, playerCombatStats, enemies[i].id,
          extraDamageLines: extraDamageLines,
          armorPiercing: armorPiercing,
          critChanceBonus: critChanceBonus);
      print(
          '${data.name} dealt ${damageResult.damageDone} damage to ${enemies[i].id} and ${damageResult.didKill ? 'killed' : 'did not kill'} it');
      damageResults.add(damageResult);
    }
    return damageResults;
  }

  // A hybrid (Frostfire) skill's hit as its parts — one DamageData per
  // damage component (a Fire part and an Ice part), each scaled by
  // [scale] (e.g. motes consumed). Pure.
  List<DamageData> hybridParts({double scale = 1}) => [
        for (final effect in data.damageEffects)
          DamageData(
            damageMultiplier: effect.valueAtLevel(level) * scale,
            damageType: effect.damageType ?? SkillDamageType.physical,
          ),
      ];

  // A hybrid cast on one enemy (vault: Combat Formulas, B10): one crit
  // roll for the whole cast, each part resisted and rounded on its own.
  // Returns one result per part that landed.
  Future<List<DamageResult>> hybridEnemyDamage(
    CombatService combatService,
    PlayerCombatStats playerCombatStats,
    Enemy enemy, {
    double scale = 1,
    Iterable<double> extraDamageLines = const [],
  }) =>
      combatService.applyHybridDamage(
          hybridParts(scale: scale), playerCombatStats, enemy.id,
          extraDamageLines: extraDamageLines);
}
