import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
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
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_resource_resolver.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

class DamageData {
  final double damageMultiplier;
  final SkillDamageType damageType;

  DamageData({required this.damageMultiplier, required this.damageType});
}

class DamageResult {
  final int damageDone;
  final bool didKill;
  final bool isCrit;

  DamageResult(
      {required this.damageDone, required this.didKill, this.isCrit = false});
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
enum SkillCastBlockReason { insufficientAp, onCooldown, noMotes }

class SkillCastResult {
  final bool wasCast;
  final SkillCastBlockReason? blockReason;

  const SkillCastResult._({required this.wasCast, this.blockReason});

  static const success = SkillCastResult._(wasCast: true);
  static const insufficientAp = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.insufficientAp);
  static const onCooldown = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.onCooldown);
  static const noMotes = SkillCastResult._(
      wasCast: false, blockReason: SkillCastBlockReason.noMotes);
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
  late CharacterRepository characterRepository;
  late EnemyRepository enemyRepository;
  late ScheduledTimerRepository scheduledTimerRepository;
  late StatusEffectService statusEffectService;

  CombatService({required this.db, this.questZone, Random? random})
      : random = random ?? Random() {
    characterRepository = CharacterRepository(db: db);
    enemyRepository = EnemyRepository(db: db);
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    statusEffectService = StatusEffectService(db: db);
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
  }) async {
    final skillData = skill.data;
    final apCost = skillData.apCost ?? 0;
    if (character.actionPoints < apCost) {
      return SkillCastResult.insufficientAp;
    }

    final ownerId = cooldownOwnerId(character.id, skillData.id);
    final now = DateTime.now();
    final existingCooldown = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.skillCooldown);
    if (!isSkillReady(existingCooldown, now)) {
      return SkillCastResult.onCooldown;
    }

    if (character.characterClass == CharacterClass.mage &&
        skillData.moteInteraction == MoteInteractionType.consume) {
      final motes = await characterRepository.getMageMotes(character.id);
      if (!MoteService.hasMotesFor(skillData, motes)) {
        return SkillCastResult.noMotes;
      }
    }

    final updatedCharacter = await characterRepository.updateCharacter(
        character.copyWith(actionPoints: character.actionPoints - apCost));

    final resolver = ClassResourceResolver.forCharacterClass(
        character.characterClass, characterRepository);
    final resourceResult = await resolver.resolve(skillData, character.id);

    ScheduledTimer? cooldownTimer;
    if ((skillData.cooldown ?? 0) > 0) {
      final timer = buildCooldownTimer(
        character: character,
        skillData: skillData,
        cooldownMultiplier: playerCombatStats.cooldownMultiplier,
        encounterId: encounterId,
        now: now,
        id: existingCooldown?.id ?? const Uuid().v4(),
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
    await skill.execute(this, playerCombatStats, targets, context);
    if (_pendingLifestealHeal > 0) {
      final current = await characterRepository.getCharacterById(character.id);
      await healCharacter(
          current, _pendingLifestealHeal, playerCombatStats.maxHealth);
    }
    _pendingLifestealHeal = 0;

    return SkillCastResult.success;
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
      currentRate: 1.0,
      nextTriggerAt: now.add(Duration(milliseconds: cooldownMs)),
      recurring: false,
    );
  }

  // A skill with no cooldown timer at all (nothing was ever armed, or
  // nothing exists yet for it) is always ready. Pure — no DB.
  static bool isSkillReady(ScheduledTimer? cooldownTimer, DateTime now) {
    if (cooldownTimer == null) return true;
    return cooldownTimer.isDueAt(now);
  }

  // The outgoing hit (player → enemy), steps 1–6 of the vault's Combat
  // Formulas: attack power for the skill's damage type (element bonus %
  // included) × the skill's multiplier, × crit on a crit, then the
  // target's Armor (Physical) or resist % (elemental), Freeze, and
  // rounding with a minimum of 1. [enemyData] null means no defenses.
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
  }) {
    final damageType = playerCombatStats.damageTypeFor(damageData.damageType);
    return DamageFormula.outgoingHit(
      attackPower: playerCombatStats.attackPowerFor(damageData.damageType),
      damageMultiplier: damageData.damageMultiplier,
      damageType: damageType,
      isCrit: isCrit,
      critMultiplier: playerCombatStats.critDamage,
      targetArmor: (enemyData?.armor ?? 0).toDouble(),
      targetResist: enemyData?.resistFor(damageType) ?? 0,
      zoneTier: zoneTier,
      targetFrozen: targetFrozen,
    );
  }

  // The clamp-against-current-HP/did-this-kill-it math, factored out as a
  // pure function so StatusEffectService's Burn tick resolution can share
  // it without needing a full CombatService instance — CombatService
  // itself owns a StatusEffectService (see the constructor above), so
  // StatusEffectService holding a CombatService back would be a circular
  // instantiation. Unit testable on its own (see combat_service_test.dart).
  static DamageResolution resolveDamageAgainstEnemy(int damage, Enemy enemy) {
    int damageDone = 0;
    bool didKill = false;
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

  EnemyData? enemyDataFor(Enemy enemy) =>
      questZone?.enemies.firstWhereOrNull((d) => d.id == enemy.enemyDataId);

  int get zoneTier => questZone?.tier ?? 1;

  // A player hit on one enemy: rolls crit, resolves the hit against the
  // enemy's defenses, lets an enemy shield soak it, and banks lifesteal
  // off the HP it removed (castSkill heals it once the cast is done).
  Future<DamageResult> applyDamage(DamageData damageData,
      PlayerCombatStats playerCombatStats, String enemyId) async {
    final enemy = await enemyRepository.getEnemyById(enemyId);
    final isCrit = random.nextDouble() < playerCombatStats.critChance;
    final damage = computeHitDamage(
      damageData,
      playerCombatStats,
      enemyData: enemyDataFor(enemy),
      zoneTier: zoneTier,
      isCrit: isCrit,
      targetFrozen: await statusEffectService.isFrozen(enemyId),
    );
    final afterShield = await statusEffectService.absorbDamage(enemyId, damage);
    final resolved = resolveDamageAgainstEnemy(afterShield, enemy);
    await enemyRepository.updateEnemy(resolved.updatedEnemy);
    _pendingLifestealHeal += DamageFormula.roundNoMinimum(
        resolved.result.damageDone * max(0, playerCombatStats.lifeSteal));
    return DamageResult(
      damageDone: resolved.result.damageDone,
      didKill: resolved.result.didKill,
      isCrit: isCrit,
    );
  }

  // Heals [character] by [amount] (lifesteal), never past max HP and never
  // from 0 HP. Returns the saved character.
  Future<Character> healCharacter(
      Character character, int amount, int maxHealth) async {
    final heal = DamageFormula.lifestealHeal(
      damageDone: amount,
      lifeSteal: 1,
      currentHealth: character.currentHealth,
      maxHealth: maxHealth,
    );
    if (heal <= 0) return character;
    return characterRepository.updateCharacter(
        character.copyWith(currentHealth: character.currentHealth + heal));
  }

  // Enemy -> player direction, fired when a ScheduledTimer resolves (see
  // EnemyAttackSchedulingService). The vault's incoming hit order: the
  // player's Armor (Physical) or resist % (elemental), then the block roll
  // (stops the whole hit), then the shield, then HP. Enemies never crit.
  // Reflection is worked out after the block, before the shield, and is
  // returned for the caller to apply to the attacker.
  Future<EnemyAttackDamageResult> applyEnemyAttackDamage(EnemyAttackData attack,
      Character character, PlayerCombatStats playerCombatStats,
      {int zoneTier = 1}) async {
    final hit = DamageFormula.incomingHit(
      damage: attack.damage,
      damageType: attack.damageType,
      playerArmor: playerCombatStats.armor,
      playerResist: playerCombatStats.resistFor(attack.damageType),
      zoneTier: zoneTier,
      blocked: random.nextDouble() < playerCombatStats.blockChance,
      reflection: playerCombatStats.damageReflection,
    );
    final mitigatedDamage =
        await statusEffectService.absorbDamage(character.id, hit.toShield);
    final newHealth = (character.currentHealth - mitigatedDamage)
        .clamp(0, playerCombatStats.maxHealth)
        .toInt();
    // The amount actually taken, not the raw attack stat — clamped at 0 HP
    // means a killing blow can deal less than its listed damage.
    final damageDealt = character.currentHealth - newHealth;
    final updated = character.copyWith(currentHealth: newHealth);
    final persisted = await characterRepository.updateCharacter(updated);
    return EnemyAttackDamageResult(
      character: persisted,
      damageDealt: damageDealt,
      blocked: hit.blocked,
      reflectedDamage: hit.reflected,
    );
  }
}

class EnemyAttackDamageResult {
  final Character character;
  final int damageDealt;
  final bool blocked;
  // Damage Reflection owed to the attacker (ignores its armor and resist).
  final int reflectedDamage;

  EnemyAttackDamageResult({
    required this.character,
    required this.damageDealt,
    this.blocked = false,
    this.reflectedDamage = 0,
  });
}
