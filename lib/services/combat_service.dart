import 'dart:math';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/blazing_spirit.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/class_resource_resolver.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/reaction_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';

class DamageData {
  final double damageMultiplier;
  final SkillDamageType damageType;

  DamageData({required this.damageMultiplier, required this.damageType});
}

class DamageResult {
  final int damageDone;
  final bool didKill;
  final bool isCrit;
  // Lifesteal this hit earned (0 for redirected attacks). Inside a cast
  // it's also banked and healed by castSkill; outside one the caller heals.
  final int lifestealHeal;
  // On a kill, the damage past the HP the target had left (Wildfire
  // Burst's jump, Cataclysm's explosion). 0 otherwise.
  final int overkill;
  // The hit got a class's cast-hit multiplier (the Warrior spent an
  // Opening on the target for the counter bonus).
  final bool countered;
  // How much of the hit the target's Shield took (reflection counts it).
  final int shieldAbsorbed;

  DamageResult(
      {required this.damageDone,
      required this.didKill,
      this.isCrit = false,
      this.lifestealHeal = 0,
      this.overkill = 0,
      this.countered = false,
      this.shieldAbsorbed = 0});
}

// Bundles resolveDamageAgainstEnemy's two outputs — the DamageResult a
// caller reports, and the Enemy row a caller still needs to persist. No
// records in this SDK version (<3.0.0), hence a plain class rather than a
// `(Enemy, DamageResult)` tuple.
class DamageResolution {
  final Enemy updatedEnemy;
  final DamageResult result;

  const DamageResolution({required this.updatedEnemy, required this.result});
}

// Why a skill cast did or didn't happen — CombatCubit reads this to decide
// whether to reload combat state or surface a blocked-cast reason. Real UI
// for the blocked reasons is its own pass (see the Skill System Foundations
// ticket) — for now a block just means "nothing happened."
enum SkillCastBlockReason {
  insufficientAp,
  onCooldown,
  noMotes,
  noRage,
  gate,
  noShadow
}

class SkillCastResult {
  final bool wasCast;
  final SkillCastBlockReason? blockReason;
  // This cast's AP made the skill Mastered (vault: Skills Overview).
  final bool becameMastered;
  // Thermal Shock reactions this cast set off, in order.
  final List<ReactionEvent> reactions;

  const SkillCastResult._({required this.wasCast, this.blockReason})
      : becameMastered = false,
        reactions = const [];

  const SkillCastResult.cast(
      {this.becameMastered = false, this.reactions = const []})
      : wasCast = true,
        blockReason = null;

  static const success = SkillCastResult._(wasCast: true);
  static const insufficientAp = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.insufficientAp);
  static const onCooldown = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.onCooldown);
  static const noMotes = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.noMotes);
  static const noRage = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.noRage);
  static const gated =
      SkillCastResult._(wasCast: false, blockReason: SkillCastBlockReason.gate);
  static const noShadow = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.noShadow);
}

// Everything CombatService.castSkill resolved before handing control to the
// skill's own execute() — AP/cooldown were already checked and applied by
// the time this exists, so a skill never sees a context for a cast that
// didn't happen. Replaces the old bespoke MoteInteractionResult parameter on
// BaseActiveSkill.execute() with one bundle that generalizes to any future
// class resource, per the vault's Skill System Architecture note.
class SkillCastContext {
  final Character caster;
  final SkillData skillData;
  final ClassResourceResult resourceResult;
  // Null when the skill has no cooldown (e.g. Arcane Bolt) — no timer is
  // armed for a 0-cooldown skill, since there's nothing to wait out.
  final ScheduledTimer? cooldownTimer;
  // The encounter this cast happened in — skills that apply a status
  // effect (Firebolt's Burn, Frost Shard's Slow) need this to scope the
  // ScheduledTimer they arm, same as cooldownTimer above.
  final String encounterId;

  const SkillCastContext({
    required this.caster,
    required this.skillData,
    required this.resourceResult,
    required this.encounterId,
    this.cooldownTimer,
  });

  // Convenience passthrough so Mage skills can keep reading
  // `context.moteResult` exactly like they read the old `moteResult`
  // parameter, without every skill needing to know about the
  // ClassResourceResolver indirection behind it. Resolves to
  // MoteInteractionResult.none for any non-Mage cast, same default as
  // before.
  MoteInteractionResult get moteResult {
    final result = resourceResult;
    return result is MoteClassResourceResult
        ? result.moteResult
        : MoteInteractionResult.none;
  }

  // What a Warrior cast took from the Rage bar (none for other classes and
  // for Rage-free skills). Spend-all finishers scale off rageSpent.spent.
  RageSpend get rageSpent {
    final result = resourceResult;
    return result is RageClassResourceResult
        ? result.rageSpend
        : RageSpend.none;
  }

  // What a Rogue cast did to the Shadow bar (none for other classes). An
  // ambush scales off shadowSpent.spent.
  ShadowSpend get shadowSpent {
    final result = resourceResult;
    return result is ShadowClassResourceResult
        ? result.shadowSpend
        : ShadowSpend.none;
  }
}

class CombatService {
  final Database db;
  // The zone the fight is in: its tier sets the Armor constant K, and its
  // enemy list supplies each enemy's Armor and resist %. Null (outside a
  // quest) means Tier I and no enemy defenses.
  final QuestZone? questZone;
  // Crit and block rolls; injectable for tests.
  final Random random;
  // Lifesteal banked by applyDamage during one cast, healed by castSkill.
  int _pendingLifestealHeal = 0;
  // The part of _pendingLifestealHeal that came from skills' own heals
  // (for the combat event's cause).
  int _pendingSkillHeal = 0;
  // The character casting right now (set by castSkill), so a hit can find
  // what shrinks the caster's own hits (step 0, e.g. enemy Poison on the
  // player).
  String? _casterId;
  Character? _caster;
  // Whether this cast's hits can react (the caster owns Thermal Shock),
  // and the reactions they set off.
  bool _reactionsOn = false;
  List<ReactionEvent> _reactions = [];
  // The caster's class hooks for this cast (kills run onEnemyKilled).
  ClassCombatHooks _hooks = ClassCombatHooks.none;
  // +% lines every hit of this cast gets (Cadence), and whether its Ice
  // hits ignore Freeze's damage reduction (Deep Cold).
  List<double> _castLines = const [];
  // The skill being cast (for ClassCombatHooks.castHitMultiplier).
  SkillData? _castSkill;
  // The caster's lifesteal for this cast (Bloodthirst, Sanguine Rush —
  // lifeStealFor); null outside a cast (the stats' own).
  double? _castLifeSteal;
  bool _deepColdOn = false;
  // Extra crit chance on every hit of this cast (Shadowstep).
  double _castCritBonus = 0;
  // An ambush hit of this cast that leaves its target below this share of
  // its max health kills it (Death Mark sets 20%; Executioner's passive
  // share applies to every ambush on its own).
  double castExecuteBelow = 0;
  String? _castEncounterId;
  PlayerCombatStats? _castStats;
  // Frostfire Ascendance (Tier 5): while the buff is on, each Fire or Ice
  // cast hit also lands the other element's part at this share of its
  // multiplier (0 = off). _ascending guards the added part from adding one
  // of its own; _inHybrid skips casts that are already hybrid.
  double _ascendShare = 0;
  bool _ascending = false;
  bool _inHybrid = false;
  // A hybrid cast's Resonance line, decided by its first part (its own
  // parts never switch).
  double? _hybridResonance;
  // A snowstorm is blowing over this cast (Frostbound Expanse).
  bool _storm = false;
  // The abyss's open window over this cast (Heart of the Abyss): +50%.
  double _abyss = 0;
  // Undying Ascendance (its Mastery): how far reactions may extend the
  // buff in total (zero without the Mastery).
  Duration _undyingCap = Duration.zero;
  late CharacterRepository characterRepository;
  late EnemyRepository enemyRepository;
  late ScheduledTimerRepository scheduledTimerRepository;
  late StatusEffectService statusEffectService;

  CombatService({required this.db, this.questZone, Random? random})
      : random = random ?? Random() {
    characterRepository = CharacterRepository(db: db);
    enemyRepository = EnemyRepository(db: db);
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    statusEffectService =
        StatusEffectService(db: db, enemyDataFor: enemyDataFor);
    statusEffectService.zoneModifierId = questZone?.modifier?.id;
  }

  // The single orchestration point for a skill cast (see the vault's Skill
  // System Architecture note) — checks/spends AP, checks/arms the skill's
  // cooldown, resolves the caster's class resource, then hands the skill's
  // own execute() one SkillCastContext bundling all of that. Nothing before
  // this ticket enforced AP or cooldowns at all; every skill was castable
  // for free, unlimited times, back-to-back.
  Future<SkillCastResult> castSkill({
    required BaseActiveSkill skill,
    required Character character,
    required PlayerCombatStats playerCombatStats,
    required List<Enemy> targets,
    required String encounterId,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final skillData = skill.data;
    // Kingsguard (the Eclipsed King): a guard takes a single-target cast
    // hit aimed at him, before anything resolves.
    targets = await _intercepted(skillData, targets);
    final apCost = skillData.apCost ?? 0;
    // Developer free casting skips only the AP; Mastery still counts the
    // skill's real cost below (vault: Account Page, "Character setup and
    // free casting"). Always off on a real character.
    // No cooldowns (vault: same section) skips the cooldown check and
    // never arms the timer.
    final devFlags = await DevRepository(db: db).getFlags(character.id);
    final apCharged = devFlags.freeCasting ? 0 : apCost;
    if (character.actionPoints < apCharged) {
      return SkillCastResult.insufficientAp;
    }

    final ownerId = cooldownOwnerId(character.id, skillData.id);
    final now = Clock.now();
    final existingCooldown = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.skillCooldown);
    if (!devFlags.noCooldowns && !isSkillReady(existingCooldown, now)) {
      return SkillCastResult.onCooldown;
    }

    // Hard require-gates (≥2 Fire, 1 + 1, …) refuse the cast before any
    // AP is spent.
    if (character.characterClass == CharacterClass.mage &&
        !skillData.moteRequirement.isNone) {
      final motes = await characterRepository.getMageMotes(character.id);
      if (!MoteService.meetsMoteRequirement(skillData, motes)) {
        return SkillCastResult.noMotes;
      }
    }
    // Rage prices (fixed or spend-all minimum) likewise.
    if (character.characterClass == CharacterClass.warrior &&
        !skillData.rageCost.isNone) {
      final rage = await characterRepository.getWarriorRage(character.id);
      if (!RageService.canPay(skillData.rageCost, rage.rage)) {
        return SkillCastResult.noRage;
      }
    }
    // An ambush needs its minimum Shadow (the bar settled to now).
    if (character.characterClass == CharacterClass.rogue &&
        !skillData.shadowCost.isNone) {
      final shadow =
          await ShadowService(characterRepository: characterRepository)
              .shadowOf(character.id, now: now);
      if (!ShadowService.canPay(skillData.shadowCost, shadow.value)) {
        return SkillCastResult.noShadow;
      }
    }
    // Hard gates (an Open target, a Shield, below half HP), checked now
    // only: what the cast then does never cancels it.
    var openTargets = 0;
    if (skillData.gate == SkillGate.twoOpenEnemies) {
      for (final t in targets) {
        if (t.currentHealth > 0 &&
            await statusEffectService.hasMarker(t.id, CombatMarkerType.open)) {
          openTargets++;
        }
      }
    }
    if (skillData.gate != SkillGate.none &&
        !skillData.gate.met(
          targetOpen: targets.isNotEmpty &&
              await statusEffectService.hasMarker(
                  targets.first.id, CombatMarkerType.open),
          openEnemies: openTargets,
          hasShield: ((await statusEffectService.statusEffectRepository
                          .getInstance(character.id, StatusEffectType.shield))
                      ?.magnitude ??
                  0) >
              0,
          currentHealth: character.currentHealth,
          maxHealth: playerCombatStats.maxHealth,
          targetExposed: targets.isNotEmpty &&
              await statusEffectService.statusEffectRepository.getInstance(
                      targets.first.id, StatusEffectType.exposed) !=
                  null,
          targetPoisonStacks: targets.isEmpty
              ? 0
              : await statusEffectService.poisonStacks(targets.first.id),
          targetRigged: targets.isNotEmpty &&
              await statusEffectService.hasMarker(
                  targets.first.id, CombatMarkerType.rigged),
        )) {
      return SkillCastResult.gated;
    }

    final updatedCharacter = await characterRepository.updateCharacter(
        character.copyWith(actionPoints: character.actionPoints - apCharged));

    // Unseen: a class can keep an attacking cast from restarting the lurk.
    // Creeping Venom catches up before this cast can pause the refill.
    await hooks.catchUp(this, encounterId);
    final rogue = character.characterClass == CharacterClass.rogue;
    final lurkOverride = rogue
        ? await hooks.castRestartsLurk(statusEffectService, skillData,
            targets.where((e) => e.currentHealth > 0).toList())
        : null;
    final resolver = rogue
        ? RogueShadowResolver(
            shadowService:
                ShadowService(characterRepository: characterRepository),
            restartsLurk: lurkOverride,
            deepCap: playerCombatStats.statModifierStats.deepShadows)
        : ClassResourceResolver.forCharacterClass(
            character.characterClass, characterRepository);
    final resourceResult = await resolver.resolve(skillData, character);

    ScheduledTimer? cooldownTimer;
    if (!devFlags.noCooldowns && (skillData.cooldown ?? 0) > 0) {
      final timer = buildCooldownTimer(
        character: character,
        skillData: skillData,
        // A Shrine's Haste adds to gear's reduction, under the same cap.
        cooldownMultiplier: DamageFormula.cooldownMultiplier(playerCombatStats
                .statModifierStats.cooldownReductionPercentage +
            await statusEffectService.blessingCooldownReduction(character.id)),
        encounterId: encounterId,
        now: now,
        id: existingCooldown?.id ?? const Uuid().v4(),
        rate: await statusEffectService.cooldownRate(character.id),
      );
      if (existingCooldown != null) {
        await scheduledTimerRepository.updateTimer(timer);
      } else {
        await scheduledTimerRepository.insertTimer(timer);
      }
      cooldownTimer = timer;
    }

    final context = SkillCastContext(
      caster: updatedCharacter,
      skillData: skillData,
      resourceResult: resourceResult,
      encounterId: encounterId,
      cooldownTimer: cooldownTimer,
    );

    _pendingLifestealHeal = 0;
    _pendingSkillHeal = 0;
    _casterId = character.id;
    _caster = updatedCharacter;
    _reactionsOn = ReactionRules.enabledFor(character);
    _reactions = [];
    _hooks = hooks;
    _castEncounterId = encounterId;
    _castStats = playerCombatStats;
    _deepColdOn = character.skills.any((s) => s.skillId == deepColdSkillId);
    final cadence = await _advanceCadence(
        updatedCharacter, skillData, playerCombatStats, encounterId);
    final balance = await _perfectBalanceLine(
        updatedCharacter, playerCombatStats.statModifierStats);
    // Warrior self-buffs (War Cry): one pooled line for every hit.
    final selfBuffs =
        await statusEffectService.selfBuffDamageBonus(updatedCharacter.id);
    _castCritBonus = skillData.damageEffect == null
        ? 0
        : await hooks.takeCastCritBonus(
            statusEffectService, updatedCharacter.id, skillData);
    _castLines = [
      // Ambush Damage % (Rogue gloves) on every hit of an ambush.
      if (skillData.isAmbush &&
          playerCombatStats.statModifierStats.ambushDamageMultiplier > 0)
        playerCombatStats.statModifierStats.ambushDamageMultiplier,
      if (cadence > 0) cadence,
      if (balance > 0) balance,
      if (selfBuffs > 0) selfBuffs,
      ...healthLines(updatedCharacter.currentHealth,
          playerCombatStats.maxHealth, playerCombatStats.statModifierStats),
    ];
    _castSkill = skillData;
    _castLifeSteal = await lifeStealFor(
        updatedCharacter.id, updatedCharacter.currentHealth, playerCombatStats);
    _ascendShare = await _ascendanceShare(updatedCharacter.id);
    _undyingCap = undyingCapFor(character);
    // Area skills (and any list of targets) only hit enemies still alive.
    // A veiled enemy (the Pale Stalker's Snow Veil) takes nothing from this
    // cast, riders included, and the veil lifts; a cast with no other
    // target does nothing at all.
    final living = <Enemy>[];
    var veiled = false;
    for (final target in targets.where((e) => e.currentHealth > 0)) {
      if (await statusEffectService.hasMarker(
          target.id, CombatMarkerType.veil)) {
        await statusEffectService.clearMarker(target.id, CombatMarkerType.veil);
        veiled = true;
        continue;
      }
      living.add(target);
    }
    // A snowstorm over this cast (Frostbound): Fire hits and Burns +50%.
    _storm = await ZoneModifiers.inSnowstorm(statusEffectService.zoneModifierId,
        statusEffectService, character.id, Clock.now());
    statusEffectService.stormBurn = _storm;
    _abyss = await ZoneModifiers.abyssBonus(statusEffectService.zoneModifierId,
        statusEffectService, character.id, Clock.now());
    if (living.isNotEmpty || !veiled) {
      await skill.execute(this, playerCombatStats, living, context);
    }
    _storm = false;
    _abyss = 0;
    statusEffectService.stormBurn = false;
    _casterId = null;
    _caster = null;
    _reactionsOn = false;
    _hooks = ClassCombatHooks.none;
    _castLines = const [];
    _castSkill = null;
    _castLifeSteal = null;
    _deepColdOn = false;
    _castCritBonus = 0;
    castExecuteBelow = 0;
    _castEncounterId = null;
    _castStats = null;
    _ascendShare = 0;
    _undyingCap = Duration.zero;
    final reactions = _reactions;
    _reactions = [];
    if (_pendingLifestealHeal > 0) {
      final current = await characterRepository.getCharacterById(character.id);
      await healCharacter(
          current, _pendingLifestealHeal, playerCombatStats.maxHealth,
          cause: _pendingSkillHeal * 2 >= _pendingLifestealHeal
              ? CombatEventCause.skillHeal
              : CombatEventCause.lifesteal,
          skillId: skillData.id);
    }
    _pendingLifestealHeal = 0;
    _pendingSkillHeal = 0;

    // Mastery progress is AP spent casting the skill, for every class.
    final mastered =
        await MasteryService(characterRepository: characterRepository)
            .recordCast(
                characterId: character.id,
                skillId: skillData.id,
                apSpent: apCost);

    return SkillCastResult.cast(becameMastered: mastered, reactions: reactions);
  }

  // A composite owner id so one character's several skills each get their
  // own cooldown row under ScheduledTimerRepository's existing
  // one-timer-per-(ownerId, kind) shape, without a schema change.
  static String cooldownOwnerId(String characterId, String skillId) =>
      '$characterId:$skillId';

  // Pure — no DB, unit testable on its own (see combat_service_test.dart).
  // [cooldownMultiplier] is the caster's cooldown reduction
  // (PlayerCombatStats.cooldownMultiplier, already capped at 50%).
  static ScheduledTimer buildCooldownTimer({
    required Character character,
    required SkillData skillData,
    required String encounterId,
    required DateTime now,
    required String id,
    double cooldownMultiplier = 1.0,
    double rate = 1.0,
  }) {
    final cooldownMs = ((skillData.cooldown ?? 0) *
            cooldownMultiplier *
            Duration.millisecondsPerHour)
        .round();
    return ScheduledTimer(
      id: id,
      ownerId: cooldownOwnerId(character.id, skillData.id),
      encounterId: encounterId,
      kind: ScheduledTimerKind.skillCooldown,
      payload: skillData.id,
      remainingWorkMs: cooldownMs,
      segmentStartedAt: now,
      currentRate: rate,
      // [rate] < 1 while an enemy has Slowed the player's cooldowns.
      nextTriggerAt:
          now.add(Duration(milliseconds: (cooldownMs / rate).round())),
      recurring: false,
    );
  }

  // A skill with no cooldown timer at all (nothing was ever armed, or
  // nothing exists yet for it) is always ready. Pure — no DB.
  static bool isSkillReady(ScheduledTimer? cooldownTimer, DateTime now) {
    if (cooldownTimer == null) return true;
    return cooldownTimer.isDueAt(now);
  }

  // The outgoing hit (player → enemy), step 0 and steps 1–6 of the
  // vault's Combat Formulas: base attack power × (1 + the +% damage pool:
  // the type %, Elite & Boss % against an elite or boss, and any
  // [extraDamageLines]) × the skill's multiplier, × crit on a crit, then
  // the attacker's [damageReduction] (step 0, already pooled and capped),
  // the target's Armor (Physical) or resist % (elemental) less Penetration
  // and the skill's [armorPiercing], Freeze, and rounding with a minimum
  // of 1. [resistWeakness] / [armorSunder] are the target's Weakness for
  // this hit's type (resist points, or the Armor fraction for Physical),
  // taken off before Penetration. [enemyData] null means no defenses.
  //
  // Pure — no DB, no dice (the crit roll is passed in) — so it's unit
  // testable on its own (see combat_service_test.dart).
  static int computeHitDamage(
    DamageData damageData,
    PlayerCombatStats playerCombatStats, {
    EnemyData? enemyData,
    int zoneTier = 1,
    bool isCrit = false,
    bool targetFrozen = false,
    double damageReduction = 0,
    Iterable<double> extraDamageLines = const [],
    double armorPiercing = 0,
    double resistWeakness = 0,
    double armorSunder = 0,
    double frozenTaken = DamageFormula.freezeDamageTakenMultiplier,
  }) {
    final damageType = playerCombatStats.damageTypeFor(damageData.damageType);
    return DamageFormula.outgoingHit(
      frozenTaken: frozenTaken,
      attackPower: playerCombatStats.attackPowerWith(damageType,
          targetIsEliteOrBoss: enemyData?.role.isEliteOrBoss ?? false,
          extraLines: extraDamageLines),
      damageMultiplier: damageData.damageMultiplier,
      damageType: damageType,
      isCrit: isCrit,
      critMultiplier: playerCombatStats.critDamage,
      targetArmor: StatusEffectService.effectiveArmor(
          (enemyData?.armor ?? 0).toDouble(), armorSunder),
      targetResist: StatusEffectService.effectiveResist(
          enemyData?.resistFor(damageType) ?? 0, resistWeakness,
          isPlayer: false),
      zoneTier: zoneTier,
      targetFrozen: targetFrozen,
      damageReduction: damageReduction,
      armorPenetration: DamageFormula.armorIgnored(
          playerCombatStats.penetration,
          armorPiercing: armorPiercing),
      resistPenetration: playerCombatStats.penetration,
    );
  }

  // A hybrid (e.g. Fire + Ice) cast on one target (B10): one crit roll
  // shared by every part, then each part goes through its own resist and
  // rounds on its own, so an immune part deals 0 while the other lands.
  // Pure; returns one amount per part, in order.
  static List<int> computeHybridHitDamages(
    List<DamageData> parts,
    PlayerCombatStats playerCombatStats, {
    EnemyData? enemyData,
    int zoneTier = 1,
    bool isCrit = false,
    bool targetFrozen = false,
    double damageReduction = 0,
    Iterable<double> extraDamageLines = const [],
    Map<DamageType, double> weaknesses = const {},
  }) =>
      [
        for (final part in parts)
          computeHitDamage(part, playerCombatStats,
              enemyData: enemyData,
              zoneTier: zoneTier,
              isCrit: isCrit,
              targetFrozen: targetFrozen,
              damageReduction: damageReduction,
              extraDamageLines: extraDamageLines,
              resistWeakness: weaknesses[
                      playerCombatStats.damageTypeFor(part.damageType)] ??
                  0,
              armorSunder: weaknesses[DamageType.physical] ?? 0),
      ];

  // A redirected enemy attack (Mirror, Backfire, Turncoat, Puppet Master —
  // vault: Status Effects, Instant Effects): the attacker's damage and
  // type, shrunk by the attacker's own damage reduction (a Poisoned
  // attacker hits its friend softer; the player's doesn't apply), then the
  // target's Armor/resist (after Weakness) and Freeze, then the Rogue's
  // Redirect Damage % ([redirectBonus], the only +% line it gets). Never
  // crits. Pure.
  static int computeRedirectedHit({
    required EnemyAttackData attack,
    double attackerDamageReduction = 0,
    EnemyData? targetData,
    double resistWeakness = 0,
    double armorSunder = 0,
    bool targetFrozen = false,
    double redirectBonus = 0,
    int zoneTier = 1,
    double share = 1,
    double frozenTaken = DamageFormula.freezeDamageTakenMultiplier,
  }) =>
      DamageFormula.landHit(
        frozenTaken: frozenTaken,
        attack.damage *
            share *
            DamageFormula.damageBonusMultiplier([redirectBonus]),
        attack.damageType,
        targetArmor: StatusEffectService.effectiveArmor(
            (targetData?.armor ?? 0).toDouble(), armorSunder),
        targetResist: StatusEffectService.effectiveResist(
            targetData?.resistFor(attack.damageType) ?? 0, resistWeakness,
            isPlayer: false),
        zoneTier: zoneTier,
        targetFrozen: targetFrozen,
        damageReduction: attackerDamageReduction,
      );

  // Where a redirected attack goes: a random other living enemy, or the
  // attacker itself for [backfire]. Null when there's no one else alive
  // (Mirror fizzles). Pure apart from [random].
  static Enemy? pickRedirectTarget(
      Enemy attacker, List<Enemy> enemies, Random random,
      {bool backfire = false}) {
    if (backfire) return attacker;
    final others = enemies
        .where((e) => e.id != attacker.id && e.currentHealth > 0)
        .toList();
    if (others.isEmpty) return null;
    return others[random.nextInt(others.length)];
  }

  // The clamp-against-current-HP/did-this-kill-it math, factored out as a
  // pure function so StatusEffectService's Burn tick resolution can share
  // it without needing a full CombatService instance — CombatService
  // itself owns a StatusEffectService (see the constructor above), so
  // StatusEffectService holding a CombatService back would be a circular
  // instantiation. Unit testable on its own (see combat_service_test.dart).
  // [floor]: health it can't be taken below (the Hollow Lich's Deathless);
  // damage past it is lost.
  static DamageResolution resolveDamageAgainstEnemy(int damage, Enemy enemy,
      {int floor = 0}) {
    int damageDone = 0;
    bool didKill = false;
    if (floor > 0) {
      final done = max(0, min(damage, enemy.currentHealth - floor));
      return DamageResolution(
        updatedEnemy: enemy.copyWith(currentHealth: enemy.currentHealth - done),
        result: DamageResult(damageDone: done, didKill: false),
      );
    }
    if (enemy.currentHealth < damage) {
      damageDone = enemy.currentHealth;
      didKill = true;
    } else {
      damageDone = damage;
    }
    final newHealth = enemy.currentHealth - damageDone;
    if (newHealth <= 0) didKill = true;
    return DamageResolution(
      updatedEnemy: enemy.copyWith(currentHealth: newHealth),
      result: DamageResult(damageDone: damageDone, didKill: didKill),
    );
  }

  // Targeting helpers for skills that reach past their target (Fireburst's
  // second enemy, Wildfire Burst's jump, Bonfire's spill, Collapse's
  // splash). Pure apart from [random].

  // A random living enemy other than [excludeIds]; null when there's none.
  static Enemy? pickOtherLiving(
      List<Enemy> enemies, Set<String> excludeIds, Random random) {
    final others = enemies
        .where((e) => e.currentHealth > 0 && !excludeIds.contains(e.id))
        .toList();
    if (others.isEmpty) return null;
    return others[random.nextInt(others.length)];
  }

  // Every enemy in [encounterId] still alive, freshly read (HP moves
  // during a cast).
  Future<List<Enemy>> livingEnemies(String encounterId) async =>
      (await enemyRepository.getEnemiesByEncounterId(encounterId))
          .where((e) => e.currentHealth > 0)
          .toList();

  // On a kill, the damage past the HP the target had left; 0 otherwise.
  // Pure.
  static int overkillOf(int damage, DamageResult landed) => landed.didKill
      ? (damage - landed.damageDone).clamp(0, damage).toInt()
      : 0;

  EnemyData? enemyDataFor(Enemy enemy) => questZone?.dataFor(enemy);

  int get zoneTier => questZone?.tier ?? 1;

  // Low-Health Damage % (Warrior gloves): its +% line while the player is
  // below 50% of max HP, else 0. Pure.
  static double lowHealthLine(
      int currentHealth, int maxHealth, PlayerStatModifierStats stats) {
    final bonus = stats.lowHealthDamageMultiplier;
    if (bonus <= 0 || maxHealth <= 0) return 0;
    return currentHealth < maxHealth * lowHealthThreshold ? bonus : 0;
  }

  static const lowHealthThreshold = 0.5;

  // Bloodlust (Warrior Tier 2 passive): +1% damage per 2% of HP missing,
  // up to [cap] (0 without the passive). Pure.
  static double bloodlustLine(int currentHealth, int maxHealth, double cap) {
    if (cap <= 0 || maxHealth <= 0) return 0;
    final missing = (1 - currentHealth / maxHealth).clamp(0.0, 1.0);
    return min(cap, missing / 2).toDouble();
  }

  // The +% lines that depend on the player's HP right now: Low-Health
  // Damage % and Bloodlust. Cast hits read them once per cast; strike-backs
  // when they fire. Pure.
  static List<double> healthLines(
      int currentHealth, int maxHealth, PlayerStatModifierStats stats) {
    final low = lowHealthLine(currentHealth, maxHealth, stats);
    final lust = bloodlustLine(currentHealth, maxHealth, stats.bloodlustCap);
    return [if (low > 0) low, if (lust > 0) lust];
  }

  // Sanguine Rush (Bloodletting's Mastery) doubles lifesteal while it
  // lasts: × 2 with the buff on [ownerId], else × 1.
  // The player's lifesteal right now: gear and passives, plus Bloodthirst
  // below half HP, × Sanguine Rush. Casts read it once; strike-backs when
  // they fire.
  Future<double> lifeStealFor(String ownerId, int currentHealth,
      PlayerCombatStats playerCombatStats) async {
    final stats = playerCombatStats.statModifierStats;
    final thirst =
        currentHealth < playerCombatStats.maxHealth * lowHealthThreshold
            ? stats.bloodthirstLifesteal
            : 0;
    return (playerCombatStats.lifeSteal + thirst) *
        await lifestealMultiplierFor(ownerId);
  }

  Future<double> lifestealMultiplierFor(String ownerId) async =>
      await statusEffectService.statusEffectRepository
                  .getInstance(ownerId, StatusEffectType.sanguineRush) !=
              null
          ? 2
          : 1;

  // Lifesteal and skill heals banked so far this cast (healed when the
  // cast ends). Blood Guard reads it to find the overflow.
  int get pendingHeal => _pendingLifestealHeal;

  // A cast hit on one enemy: rolls crit (one roll per target, so an area
  // hit rolls for each target — B10), resolves the hit against the
  // enemy's defenses, lets an enemy shield soak it, and banks lifesteal
  // off the HP it removed (castSkill heals it once the cast is done).
  //
  // [critChanceBonus] is a per-target bonus such as Exposed's; [isCrit]
  // forces the roll's outcome (a hybrid cast's shared roll, an ambush on
  // an Exposed target). [extraDamageLines] add into the +% damage pool;
  // [armorPiercing] is the skill's own. An Exposed target adds +25% to the
  // crit chance, and an [isAmbush] hit on one always crits (B10).
  Future<DamageResult> applyDamage(
    DamageData damageData,
    PlayerCombatStats playerCombatStats,
    String enemyId, {
    double critChanceBonus = 0,
    bool? isCrit,
    bool isAmbush = false,
    Iterable<double> extraDamageLines = const [],
    double armorPiercing = 0,
  }) async {
    // Every hit of an ambush skill counts as an ambush (always crits on an
    // Exposed target).
    final crit = isCrit ??
        await rollCritOn(enemyId, playerCombatStats,
            bonus: critChanceBonus + _castCritBonus,
            isAmbush: isAmbush || (_castSkill?.isAmbush ?? false));
    final enemy = await enemyRepository.getEnemyById(enemyId);
    // A class's separate multiplier on this cast hit (the Warrior's
    // counter bonus, spending the target's Opening). The Ascendance part
    // is the same hit, so it doesn't ask again.
    final castSkill = _castSkill;
    final counter = castSkill == null || _ascending
        ? 1.0
        : await _hooks.castHitMultiplier(statusEffectService, enemy, castSkill);
    // A class can make this hit count as another skill's (Marked for
    // Death: an ambush on a marked enemy hits as a Death Mark).
    final hitOverride = castSkill == null || _ascending
        ? null
        : await _hooks.castHitOverride(statusEffectService, enemy, castSkill);
    if (hitOverride != null) {
      damageData = DamageData(
          damageMultiplier: hitOverride.multiplier,
          damageType: damageData.damageType);
    }
    if (counter != 1.0) {
      damageData = DamageData(
          damageMultiplier: damageData.damageMultiplier * counter,
          damageType: damageData.damageType);
    }
    final classLines = castSkill == null || _ascending
        ? const <double>[]
        : await _hooks.castHitLines(statusEffectService, enemy, castSkill);
    final damageType = playerCombatStats.damageTypeFor(damageData.damageType);
    final blazing = await _blazingSpiritLine(enemy, damageType,
        playerCombatStats.statModifierStats.burningEnemyFireDamage);
    // Deep Cold cancels Freeze's penalty on Ice hits; under Heat a Freeze
    // is a bonus, so Deep Cold does nothing there.
    final heat = statusEffectService.frozenTaken > 1;
    final frozen = await statusEffectService.isFrozen(enemyId) &&
        (heat || !(_deepColdOn && damageType == DamageType.ice));
    final liveData =
        await statusEffectService.withLiveArmor(enemyId, enemyDataFor(enemy));
    final damageReduction = await _casterDamageReduction(enemyId);
    // Resonance (Obsidian Depths): a cast hit of a switched type gets +25%;
    // a hybrid counts once, as its first part.
    var resonanceLine = 0.0;
    if (castSkill != null && !_ascending) {
      final decided = _inHybrid ? _hybridResonance : null;
      resonanceLine = decided ??
          await ZoneModifiers.resonate(statusEffectService.zoneModifierId,
              statusEffectService, enemyId, damageType);
      if (_inHybrid) _hybridResonance = resonanceLine;
    }
    final hitLines = [
      ...extraDamageLines,
      ..._castLines,
      ...classLines,
      if (blazing > 0) blazing,
      if (resonanceLine > 0) resonanceLine,
      // Snowstorm: the player's Fire cast hits +50%.
      if (_storm && castSkill != null && damageType == DamageType.fire)
        ZoneModifiers.stormFire - 1,
      // The abyss open after a pull: every cast hit +50%.
      if (_abyss > 0 && castSkill != null) _abyss,
    ];
    final damage = computeHitDamage(
      damageData,
      playerCombatStats,
      enemyData: liveData,
      zoneTier: zoneTier,
      isCrit: crit,
      targetFrozen: frozen,
      frozenTaken: statusEffectService.frozenTaken,
      damageReduction: damageReduction,
      extraDamageLines: hitLines,
      armorPiercing: armorPiercing,
      resistWeakness:
          await statusEffectService.weaknessAmount(enemyId, damageType),
      armorSunder: await statusEffectService.weaknessAmount(
          enemyId, DamageType.physical),
    );
    // A trait reading the cast hit's raw size (after crit, before Armor
    // and resists): Granitemaw's Stone skin chips on hits of 20+.
    final onCastHit = BossTraits.castHitSizeHooks[liveData?.traitId];
    int rawHit() => computeHitDamage(damageData, playerCombatStats,
        enemyData: liveData!.copyWith(armor: 0, resists: const {}),
        zoneTier: zoneTier,
        isCrit: crit,
        damageReduction: damageReduction,
        extraDamageLines: hitLines);
    if (castSkill != null && onCastHit != null && liveData != null) {
      await onCastHit(
          statusEffectService,
          enemy,
          liveData,
          CastHitSize(
              raw: rawHit(),
              landed: damage,
              damageType: damageType,
              casterId: _casterId));
    }
    // A reflective enemy, as it stands before this hit (Geodeheart's Facet
    // Shield must hold as the hit arrives).
    final mirror = castSkill == null || liveData == null
        ? null
        : await BossTraits.reflectionFor(statusEffectService, enemy, liveData);
    var result = await _landOnEnemy(damage, enemy, playerCombatStats,
        source: DamageSource.cast,
        isCrit: crit,
        countered: counter != 1.0,
        damageType: damageType);
    if (mirror != null) {
      await _reflect(enemy, liveData!, mirror, rawHit(),
          result.damageDone + result.shieldAbsorbed);
    }
    // Executes (Death Mark, Executioner): an ambush hit that leaves its
    // target low kills it.
    if (!result.didKill && (castSkill?.isAmbush ?? false) && !_ascending) {
      result = await _execute(
          result,
          enemyId,
          [
            castExecuteBelow,
            playerCombatStats.statModifierStats.executioner,
            hitOverride?.executeBelow ?? 0,
          ].reduce(max));
    }
    if (_reactionsOn && damage > 0) await _react(enemyId, damageType);
    if (!result.didKill) {
      await _ascend(damageData, playerCombatStats, enemyId, crit,
          extraDamageLines: extraDamageLines, armorPiercing: armorPiercing);
      final encounterId = _castEncounterId;
      if (castSkill != null && !_ascending && encounterId != null) {
        await _hooks.afterCastHit(this, enemy, castSkill, encounterId);
      }
    }
    return result;
  }

  // Reflection (Prism Sentinel, Geodeheart's Facet Shield, the Obsidian
  // Colossus): [mirror]'s share of the part of a cast hit above its
  // threshold of the enemy's max health, measured on the hit's raw size
  // (after crit, before Armor and resist) capped at what it removed
  // (health and Shield), so overkill reflects nothing. Lands on the caster
  // as Physical, ignoring Armor and Shield, never below 1 health, and
  // nothing reacts to it (no Rage, retaliation or Flask).
  Future<void> _reflect(Enemy enemy, EnemyData data, ReflectShare mirror,
      int raw, int removed) async {
    final casterId = _casterId;
    if (casterId == null) return;
    final amount = reflectedAmount(mirror,
        raw: raw, removed: removed, maxHealth: data.health);
    if (amount <= 0) return;
    final character = await characterRepository.getCharacterById(casterId);
    final health =
        max(min(character.currentHealth, 1), character.currentHealth - amount);
    final taken = character.currentHealth - health;
    if (taken > 0) {
      await characterRepository
          .updateCharacter(character.copyWith(currentHealth: health));
    }
    CombatEvents.damage(
        cause: CombatEventCause.reflection,
        actorId: enemy.id,
        targetId: casterId,
        amount: taken,
        damageType: DamageType.physical);
    await BossTraits.noteReflected(statusEffectService, enemy, data, amount);
  }

  // What [mirror] throws back from a cast hit of [raw] that removed
  // [removed] (health and Shield) from an enemy of [maxHealth]. Pure.
  static int reflectedAmount(ReflectShare mirror,
      {required int raw, required int removed, required int maxHealth}) {
    final excess = min(raw, removed) - maxHealth * mirror.above;
    if (excess <= 0) return 0;
    return roundHalfToEven(excess * mirror.share);
  }

  // Kills [enemyId] if [result] left it below [share] of its max health
  // (an execute: the rest of its health counts as this hit's damage, with
  // no lifesteal). Returns the hit's result either way.
  Future<DamageResult> _execute(
      DamageResult result, String enemyId, double share) async {
    if (share <= 0) return result;
    final enemy = await enemyRepository.getEnemyById(enemyId);
    final maxHealth = enemyDataFor(enemy)?.health ?? 0;
    if (enemy.currentHealth <= 0 ||
        maxHealth <= 0 ||
        enemy.currentHealth >= maxHealth * share ||
        // Deathless: an execute can't take it through its floor.
        await statusEffectService.healthFloor(enemy, enemyDataFor(enemy)) > 0) {
      return result;
    }
    final rest = enemy.currentHealth;
    final dead = enemy.copyWith(currentHealth: 0);
    await enemyRepository.updateEnemy(dead);
    CombatEvents.damage(
        cause: CombatEventCause.cast,
        actorId: _casterId,
        targetId: enemyId,
        skillId: _castSkill?.id,
        amount: rest,
        killed: true,
        executed: true);
    await _hooks.onEnemyKilled(statusEffectService, dead);
    return DamageResult(
      damageDone: result.damageDone + rest,
      didKill: true,
      isCrit: result.isCrit,
      lifestealHeal: result.lifestealHeal,
      overkill: 0,
      countered: result.countered,
    );
  }

  static const ascendanceSkillId = 'mage-5-frostfire_ascendance';
  static const perfectBalanceSkillId = 'mage-5-perfect_balance';
  static const undyingStep = Duration(minutes: 30);

  // The other element's part for a Fire or Ice hit under Ascendance (null
  // for anything else). Pure.
  static SkillDamageType? ascendedType(SkillDamageType hit) {
    switch (hit) {
      case SkillDamageType.fire:
        return SkillDamageType.ice;
      case SkillDamageType.ice:
        return SkillDamageType.fire;
      default:
        return null;
    }
  }

  // Frostfire Ascendance: the added part is a cast hit with the same crit,
  // so it reacts; it adds no part of its own and generates no mote.
  Future<void> _ascend(DamageData hit, PlayerCombatStats playerCombatStats,
      String enemyId, bool crit,
      {Iterable<double> extraDamageLines = const [],
      double armorPiercing = 0}) async {
    if (_ascendShare <= 0 || _ascending || _inHybrid) return;
    final other = ascendedType(hit.damageType);
    if (other == null) return;
    _ascending = true;
    try {
      await applyDamage(
        DamageData(
            damageMultiplier: hit.damageMultiplier * _ascendShare,
            damageType: other),
        playerCombatStats,
        enemyId,
        isCrit: crit,
        extraDamageLines: extraDamageLines,
        armorPiercing: armorPiercing,
      );
    } finally {
      _ascending = false;
    }
  }

  // The added part's share while [casterId] is Ascendant (the buff's
  // stacks hold it as a percent), else 0.
  Future<double> _ascendanceShare(String casterId) async {
    final buff = await statusEffectService.statusEffectRepository
        .getInstance(casterId, StatusEffectType.ascendance);
    return buff == null ? 0 : buff.stacks / 100;
  }

  // Undying Ascendance's extension cap for [caster]: 6h → 9h (token
  // steps) with a Mastered Ascendance, else zero.
  static Duration undyingCapFor(Character caster) {
    final owned =
        caster.skills.firstWhereOrNull((s) => s.skillId == ascendanceSkillId);
    if (owned == null) return Duration.zero;
    final mastery = SkillMastery.of(owned);
    if (!mastery.isMastered) return Duration.zero;
    return Duration(minutes: (mastery.tokenStep(6, 9) * 60).round());
  }

  // Undying Ascendance: [addedMs] already added, so this reaction's step,
  // trimmed to the cap. Pure.
  static Duration undyingExtension(int addedMs, Duration cap) {
    final left = cap.inMilliseconds - addedMs;
    if (left <= 0) return Duration.zero;
    return Duration(
        milliseconds: left < undyingStep.inMilliseconds
            ? left
            : undyingStep.inMilliseconds);
  }

  // Perfect Balance (Tier 5 passive): +x% on this cast's hits while the
  // bank holds equal Fire and Ice, at least one each.
  Future<double> _perfectBalanceLine(
      Character caster, PlayerStatModifierStats stats) async {
    if (stats.perfectBalanceDamage <= 0 ||
        caster.characterClass != CharacterClass.mage) {
      return 0;
    }
    final motes = await characterRepository.getMageMotes(caster.id);
    return perfectBalanceBonus(
        motes.fireMotes, motes.iceMotes, stats.perfectBalanceDamage);
  }

  // Pure.
  static double perfectBalanceBonus(int fire, int ice, double bonus) =>
      fire >= 1 && fire == ice ? bonus : 0;

  // Blazing Spirit's +% line for a Fire cast hit: [perEnemy] for each
  // living enemy in the fight that's Burning, up to BlazingSpirit's 3.
  // 0 for other types or without the passive.
  Future<double> _blazingSpiritLine(
      Enemy target, DamageType damageType, double perEnemy) async {
    if (perEnemy <= 0 || damageType != DamageType.fire) return 0;
    final living = await livingEnemies(target.encounterId);
    final burning = await statusEffectService.idsWith(
        living.map((e) => e.id), StatusEffectType.burn);
    return blazingSpiritBonus(perEnemy, burning.length);
  }

  // Pure: Blazing Spirit's bonus for [burningEnemies] Burning enemies.
  static double blazingSpiritBonus(double perEnemy, int burningEnemies) =>
      perEnemy * burningEnemies.clamp(0, BlazingSpirit.maxEnemies);

  static const deepColdSkillId = 'mage-3-deep_cold';
  static const cadenceDuration = Duration(hours: 12);

  // Cadence (Tier 3 passive): moves the caster's streak on for this cast
  // and returns this cast's +% line (0 without the passive). The buff
  // lasts 12h from the last elemental cast.
  Future<double> _advanceCadence(Character caster, SkillData skillData,
      PlayerCombatStats playerCombatStats, String encounterId) async {
    final perStack = playerCombatStats.statModifierStats.cadenceDamagePerStack;
    final element = skillData.castElement;
    if (perStack <= 0 || element == null) return 0;
    final buff = await statusEffectService.statusEffectRepository
        .getInstance(caster.id, StatusEffectType.cadence);
    final next = nextCadenceStacks(
        lastElement:
            buff == null ? null : MoteElement.values[buff.magnitude.round()],
        stacks: buff?.stacks ?? 0,
        cast: element);
    await statusEffectService.applySelfBuff(
      targetId: caster.id,
      encounterId: encounterId,
      buff: StatusEffectType.cadence,
      duration: cadenceDuration,
      stacks: next,
      magnitude: element.index.toDouble(),
    );
    return perStack * next;
  }

  // Cadence's streak after casting [cast]: up one (to 3) when it's the
  // other element from [lastElement], back to 0 when it's the same, 0 on
  // the first elemental cast. Pure.
  static int nextCadenceStacks(
      {required MoteElement? lastElement,
      required int stacks,
      required MoteElement cast}) {
    if (lastElement == null || lastElement == cast) return 0;
    return (stacks + 1).clamp(0, 3).toInt();
  }

  // Thermal Shock (see ReactionRules): a cast hit of Fire or Ice on a
  // target holding a charged opposite status spends the charge and banks
  // a mote of the other element.
  Future<void> _react(String enemyId, DamageType hitType) async {
    final caster = _caster;
    if (caster == null) return;
    final spend = ReactionRules.statusToSpend(
      hitType,
      burnCharged:
          await statusEffectService.isCharged(enemyId, StatusEffectType.burn),
      slowCharged:
          await statusEffectService.isCharged(enemyId, StatusEffectType.slow),
      freezeCharged:
          await statusEffectService.isCharged(enemyId, StatusEffectType.freeze),
    );
    if (spend == null) return;
    if (!await statusEffectService.spendCharge(enemyId, spend)) return;
    final element = ReactionRules.bankedElement(hitType);
    final banked = await MoteService(characterRepository: characterRepository)
        .bank(element, caster);
    _reactions.add(ReactionEvent(
      enemyId: enemyId,
      spentStatus: spend,
      bankedElement: element,
      fizzled: banked.moteFizzled,
    ));
    CombatEvents.record(CombatEventKind.reaction,
        actorId: caster.id,
        targetId: enemyId,
        skillId: _castSkill?.id,
        amount: element.index,
        detail: spend.index,
        flags: banked.moteFizzled ? CombatEventFlag.fizzled : 0);

    // Thermal Overload (Tier 4 passive): the reaction also deals a modest
    // share of attack power, in the hit's element, as self-firing damage
    // (so it can't crit or react again).
    await _undying(caster.id);

    final share = _castStats?.statModifierStats.reactionDamage ?? 0;
    if (share > 0) {
      final target = await enemyRepository.getEnemyById(enemyId);
      if (target.currentHealth > 0) {
        await applySelfFiringDamage(
          raw: share *
              _castStats!
                  .attackPowerWith(hitType, source: DamageSource.selfFiring),
          damageType: hitType,
          playerCombatStats: _castStats!,
          enemyId: enemyId,
          cause: CombatEventCause.reaction,
        );
      }
    }
  }

  // The class hooks of the cast in progress (none outside one), for
  // skills that end statuses with knock-on damage (Sundering Cold).
  ClassCombatHooks get castHooks => _hooks;

  // Banks lifesteal for self-firing [damageDone] landed outside
  // applySelfFiringDamage during a cast (an Absolute Zero shatter set off
  // by Shatter); castSkill heals it with the rest.
  // A skill's own heal (Reckless Swing's "heal 25% of the damage dealt"),
  // healed with the cast's lifesteal once the cast ends, capped at max HP.
  void bankHeal(int amount) {
    if (amount > 0) {
      _pendingLifestealHeal += amount;
      _pendingSkillHeal += amount;
    }
  }

  void bankSelfFiringLifesteal(
      int damageDone, PlayerCombatStats playerCombatStats) {
    _pendingLifestealHeal += DamageFormula.lifestealFor(
        damageDone, playerCombatStats.lifeSteal,
        source: DamageSource.selfFiring);
  }

  // Undying Ascendance: a reaction while Ascendant pushes the buff's end
  // back 30 min, up to the cap; the buff's magnitude counts what's added.
  Future<void> _undying(String casterId) async {
    if (_ascendShare <= 0 || _undyingCap == Duration.zero) return;
    final buff = await statusEffectService.statusEffectRepository
        .getInstance(casterId, StatusEffectType.ascendance);
    if (buff == null) return;
    final step = undyingExtension(buff.magnitude.round(), _undyingCap);
    if (step == Duration.zero) return;
    await statusEffectService.extendSelfBuff(
        casterId, StatusEffectType.ascendance, step,
        magnitude: buff.magnitude + step.inMilliseconds);
  }

  // A hybrid cast on one enemy: one crit roll for the whole cast, then
  // each part lands on its own (see computeHybridHitDamages). Returns one
  // result per part.
  Future<List<DamageResult>> applyHybridDamage(
    List<DamageData> parts,
    PlayerCombatStats playerCombatStats,
    String enemyId, {
    double critChanceBonus = 0,
    bool? isCrit,
    Iterable<double> extraDamageLines = const [],
  }) async {
    final crit = isCrit ??
        await rollCritOn(enemyId, playerCombatStats, bonus: critChanceBonus);
    final results = <DamageResult>[];
    final wasHybrid = _inHybrid;
    final wasResonance = _hybridResonance;
    _inHybrid = true;
    _hybridResonance = null;
    try {
      for (final part in parts) {
        final result = await applyDamage(part, playerCombatStats, enemyId,
            isCrit: crit, extraDamageLines: extraDamageLines);
        results.add(result);
        if (result.didKill) break;
      }
    } finally {
      _inHybrid = wasHybrid;
      _hybridResonance = wasResonance;
    }
    return results;
  }

  // Self-firing damage (B10: DoT-like hits that fire later on their own —
  // retaliation, Whiteout's repeat hits, reaction damage…): [raw] is the
  // amount after steps 1–3 (pool already applied by the caller; never a
  // crit). Runs step 0 and steps 4–6 against the enemy now, then shield,
  // HP and lifesteal. [ignoreArmor] for retaliation, which skips Armor.
  // The lifesteal is banked like a cast's and healed by castSkill, or
  // returned in the result for callers outside a cast to heal themselves.
  Future<DamageResult> applySelfFiringDamage({
    required double raw,
    required DamageType damageType,
    required PlayerCombatStats playerCombatStats,
    required String enemyId,
    bool ignoreArmor = false,
    CombatEventCause cause = CombatEventCause.selfFiring,
    int? eventDetail,
  }) async {
    final enemy = await enemyRepository.getEnemyById(enemyId);
    final enemyData =
        await statusEffectService.liveDefenses(enemyId, enemyDataFor(enemy));
    final damage = DamageFormula.landHit(
      raw,
      damageType,
      targetArmor: ignoreArmor
          ? 0
          : StatusEffectService.effectiveArmor(
              await statusEffectService.liveArmor(enemyId, enemyData),
              await statusEffectService.weaknessAmount(
                  enemyId, DamageType.physical)),
      targetResist: StatusEffectService.effectiveResist(
          enemyData?.resistFor(damageType) ?? 0,
          await statusEffectService.weaknessAmount(enemyId, damageType),
          isPlayer: false),
      zoneTier: zoneTier,
      targetFrozen: await statusEffectService.isFrozen(enemyId),
      frozenTaken: statusEffectService.frozenTaken,
      armorPenetration: playerCombatStats.penetration,
      resistPenetration: playerCombatStats.penetration,
    );
    return _landOnEnemy(damage, enemy, playerCombatStats,
        source: DamageSource.selfFiring,
        damageType: damageType,
        cause: cause,
        eventDetail: eventDetail);
  }

  // Rolls crit for a cast hit: the player's chance plus [bonus], capped at
  // 100%.
  bool rollCrit(PlayerCombatStats playerCombatStats, {double bonus = 0}) =>
      random.nextDouble() < playerCombatStats.critChanceWith(bonus: bonus);

  // Rolls crit for a cast hit on [enemyId], counting Exposed: +25% chance,
  // and an ambush on an Exposed target always crits (B10).
  Future<bool> rollCritOn(String enemyId, PlayerCombatStats playerCombatStats,
      {double bonus = 0, bool isAmbush = false}) async {
    final exposed = await statusEffectService.isExposed(enemyId);
    if (exposed && isAmbush) return true;
    return rollCrit(playerCombatStats,
        bonus: bonus + exposedCritBonus(exposed: exposed));
  }

  // Exposed's crit chance bonus. Pure.
  static double exposedCritBonus({required bool exposed}) =>
      exposed ? StatusEffectService.exposedCritChanceBonus : 0;

  // Lands [attack] from [attackerId] on [targetId] as a redirected attack
  // (see computeRedirectedHit), at [share] of its size (Turncoat). No
  // lifesteal; a kill counts as the player's. The caller still owes the attacker its "attacked" event
  // (EnemyAttackSchedulingService.completeAttack).
  Future<DamageResult> applyRedirectedAttack({
    required String attackerId,
    required String targetId,
    required EnemyAttackData attack,
    required PlayerCombatStats playerCombatStats,
    double share = 1,
  }) async {
    final target = await enemyRepository.getEnemyById(targetId);
    final reduction = DamageFormula.pooledDamageReduction(
        await statusEffectService.damageReductionSources(
            attackerId: attackerId,
            defenderId: targetId,
            venomPotency: playerCombatStats.venomPotency));
    final damage = computeRedirectedHit(
      attack: attack,
      attackerDamageReduction: reduction,
      targetData: await statusEffectService.withLiveArmor(
          targetId, enemyDataFor(target)),
      resistWeakness:
          await statusEffectService.weaknessAmount(targetId, attack.damageType),
      armorSunder: await statusEffectService.weaknessAmount(
          targetId, DamageType.physical),
      targetFrozen: await statusEffectService.isFrozen(targetId),
      frozenTaken: statusEffectService.frozenTaken,
      // Gear's Redirect Damage %, plus Mindless dead's +50% (Tomb).
      redirectBonus:
          playerCombatStats.statModifierStats.redirectDamageMultiplier +
              ZoneModifiers.redirectBonus(statusEffectService.zoneModifierId),
      zoneTier: zoneTier,
      share: share,
    );
    return _landOnEnemy(damage, target, playerCombatStats,
        source: DamageSource.redirected,
        damageType: attack.damageType,
        cause: CombatEventCause.redirect,
        actorId: attackerId);
  }

  // [targets] after interception: a single-target cast hit aimed at an
  // enemy whose trait intercepts (BossTraits.interceptors) goes to its
  // interceptor instead. Not a redirect.
  Future<List<Enemy>> _intercepted(
      SkillData skillData, List<Enemy> targets) async {
    if (skillData.targetingType != SkillTargetingType.singleEnemy ||
        skillData.damageEffect == null ||
        targets.length != 1) {
      return targets;
    }
    final data = enemyDataFor(targets.first);
    final intercept = BossTraits.interceptors[data?.traitId];
    if (intercept == null || data == null) return targets;
    final guard = await intercept(statusEffectService, targets.first, data);
    return guard == null ? targets : [guard];
  }

  // What shrinks the caster's own hits right now (step 0): effects on the
  // caster and on its target, pooled and capped at 75%.
  Future<double> _casterDamageReduction(String targetId) async {
    final casterId = _casterId;
    if (casterId == null) return 0;
    return DamageFormula.pooledDamageReduction(await statusEffectService
        .damageReductionSources(attackerId: casterId, defenderId: targetId));
  }

  Future<DamageResult> _landOnEnemy(
    int damage,
    Enemy enemy,
    PlayerCombatStats playerCombatStats, {
    required DamageSource source,
    bool isCrit = false,
    bool countered = false,
    DamageType? damageType,
    CombatEventCause? cause,
    String? actorId,
    int? eventDetail,
  }) async {
    // A cast hit on a Submerged Kraken.
    if (source == DamageSource.cast) {
      damage = await statusEffectService.castTakenBy(enemy.id, damage);
    }
    // Retaliation and redirects on an off-balance enemy (Howling wind).
    if (cause == CombatEventCause.retaliation ||
        source == DamageSource.redirected) {
      damage = await ZoneModifiers.offBalanceDamage(
          statusEffectService.zoneModifierId,
          statusEffectService,
          enemy.id,
          damage);
    }
    final afterShield = await statusEffectService.absorbDamage(
        enemy.id, await statusEffectService.takenBy(enemy.id, damage));
    final resolved = resolveDamageAgainstEnemy(afterShield, enemy,
        floor:
            await statusEffectService.healthFloor(enemy, enemyDataFor(enemy)));
    await enemyRepository.updateEnemy(resolved.updatedEnemy);
    await statusEffectService.noteDamage(enemy, enemyDataFor(enemy),
        damageType ?? DamageType.physical, resolved.result.damageDone);
    CombatEvents.damage(
        cause: cause ??
            (source == DamageSource.cast
                ? CombatEventCause.cast
                : source == DamageSource.redirected
                    ? CombatEventCause.redirect
                    : CombatEventCause.selfFiring),
        actorId: actorId ?? _casterId ?? CombatEvents.characterId,
        targetId: enemy.id,
        skillId: _castSkill?.id,
        amount: resolved.result.damageDone,
        absorbed: damage - afterShield,
        damageType: damageType,
        crit: isCrit,
        killed: resolved.result.didKill,
        countered: countered,
        detail: eventDetail);
    final heal = DamageFormula.lifestealFor(resolved.result.damageDone,
        _castLifeSteal ?? playerCombatStats.lifeSteal,
        source: source);
    _pendingLifestealHeal += heal;
    if (resolved.result.didKill) {
      await _hooks.onEnemyKilled(statusEffectService, resolved.updatedEnemy);
    }
    return DamageResult(
      damageDone: resolved.result.damageDone,
      didKill: resolved.result.didKill,
      isCrit: isCrit,
      lifestealHeal: heal,
      overkill: overkillOf(afterShield, resolved.result),
      shieldAbsorbed: damage - afterShield,
      countered: countered,
    );
  }

  // Heals [character] by [amount] (lifesteal), never past max HP and never
  // from 0 HP. Returns the saved character.
  Future<Character> healCharacter(
      Character character, int amount, int maxHealth,
      {CombatEventCause cause = CombatEventCause.lifesteal,
      String? skillId}) async {
    // Eclipse (the Citadel) +50%, then the Inquisitor's Condemn halves it.
    final condemned = StatusEffectService.timedMarkerActive(
        await statusEffectService.getMarker(
            character.id, CombatMarkerType.condemned),
        Clock.now());
    amount = roundHalfToEven(amount *
        ZoneModifiers.healMultiplier(statusEffectService.zoneModifierId) *
        (condemned ? 0.5 : 1));
    final heal = DamageFormula.lifestealHeal(
      damageDone: amount,
      lifeSteal: 1,
      currentHealth: character.currentHealth,
      maxHealth: maxHealth,
    );
    if (heal <= 0) return character;
    CombatEvents.record(CombatEventKind.heal,
        cause: cause, targetId: character.id, skillId: skillId, amount: heal);
    return characterRepository.updateCharacter(
        character.copyWith(currentHealth: character.currentHealth + heal));
  }

  // Enemy -> player direction, fired when a ScheduledTimer resolves (see
  // EnemyAttackSchedulingService). The vault's incoming hit order: the
  // player's Armor (Physical) or resist % (elemental), then the block roll
  // (stops the whole hit), then the shield, then HP. Enemies never crit.
  // Reflection is worked out after the block, before the shield, and is
  // returned for the caller to apply to the attacker.
  //
  // [damageReduction] is step 0: the pooled reduction from effects on the
  // attacker and on the player (see StatusEffectService
  // .damageReductionSources), capped by the player's own cap.
  Future<EnemyAttackDamageResult> applyEnemyAttackDamage(EnemyAttackData attack,
      Character character, PlayerCombatStats playerCombatStats,
      {int zoneTier = 1,
      double damageReduction = 0,
      String? attackerId}) async {
    final hit = DamageFormula.incomingHit(
      damageReduction: damageReduction,
      damage: attack.damage,
      damageType: attack.damageType,
      playerArmor: StatusEffectService.effectiveArmor(
          playerCombatStats.armor,
          await statusEffectService.weaknessAmount(
              character.id, DamageType.physical)),
      playerResist: playerCombatStats.resistFor(attack.damageType,
          weakness: await statusEffectService.weaknessAmount(
              character.id, attack.damageType)),
      zoneTier: zoneTier,
      blocked: random.nextDouble() < playerCombatStats.blockChance,
      reflection: playerCombatStats.damageReflection,
    );
    // A strip takes Shield off before the hit lands, only when it lands
    // (not on a Block): removed, not absorbed, and a stance that needs the
    // Shield (Braced) ends with it (vault: Combat Overview, strip rule).
    final strip = attack.effects
        .where((e) => e.kind == EnemyAttackEffectKind.strip)
        .fold<double>(0, (m, e) => max(m, e.strength));
    if (strip > 0 && !hit.blocked) {
      final held = (await statusEffectService.statusEffectRepository
                  .getInstance(character.id, StatusEffectType.shield))
              ?.magnitude
              .round() ??
          0;
      if (held > 0) {
        await statusEffectService.stripShield(
            character.id, strip >= 1 ? held : roundHalfToEven(held * strip));
        final left = await statusEffectService.statusEffectRepository
            .getInstance(character.id, StatusEffectType.shield);
        if (left == null &&
            await statusEffectService.has(
                character.id, StatusEffectType.braced)) {
          await statusEffectService.removeEffect(
              character.id, StatusEffectType.braced);
        }
      }
    }
    final shieldBefore = (await statusEffectService.statusEffectRepository
                .getInstance(character.id, StatusEffectType.shield))
            ?.magnitude
            .round() ??
        0;
    // A hit that ignores the Shield skips that step; the Shield stays.
    final ignoresShield =
        attack.effects.any((e) => e.kind == EnemyAttackEffectKind.ignoreShield);
    final mitigatedDamage = ignoresShield
        ? hit.toShield
        : await statusEffectService.absorbDamage(character.id, hit.toShield);
    final shieldAbsorbed = hit.toShield - mitigatedDamage;
    final newHealth = (character.currentHealth - mitigatedDamage)
        .clamp(0, playerCombatStats.maxHealth)
        .toInt();
    // The amount actually taken, not the raw attack stat — clamped at 0 HP
    // means a killing blow can deal less than its listed damage.
    final damageDealt = character.currentHealth - newHealth;
    final updated = character.copyWith(currentHealth: newHealth);
    final persisted = await characterRepository.updateCharacter(updated);
    CombatEvents.damage(
        cause: CombatEventCause.enemyAttack,
        actorId: attackerId,
        targetId: character.id,
        amount: damageDealt,
        absorbed: shieldAbsorbed,
        damageType: attack.damageType,
        blocked: hit.blocked,
        killed: newHealth <= 0,
        shieldBroke: shieldBefore > 0 && shieldAbsorbed >= shieldBefore);
    return EnemyAttackDamageResult(
      character: persisted,
      damageDealt: damageDealt,
      blocked: hit.blocked,
      reflectedDamage: hit.reflected,
      shieldAbsorbed: shieldAbsorbed,
      shieldBroke: shieldBefore > 0 && shieldAbsorbed >= shieldBefore,
    );
  }
}

class EnemyAttackDamageResult {
  final Character character;
  final int damageDealt;
  final bool blocked;
  // Damage Reflection owed to the attacker (ignores its armor and resist).
  final int reflectedDamage;
  // How much of the hit the player's shield soaked, and whether that used
  // the shield up (Hoarfrost Aegis, Shatterguard).
  final int shieldAbsorbed;
  final bool shieldBroke;

  EnemyAttackDamageResult({
    required this.character,
    required this.damageDealt,
    this.blocked = false,
    this.reflectedDamage = 0,
    this.shieldAbsorbed = 0,
    this.shieldBroke = false,
  });
}
