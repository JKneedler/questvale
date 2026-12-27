import 'dart:math';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/frost_shard.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/helpers/clock.dart';

// The Mage's event-driven Masteries (vault: Mage skill tree, Tier 1 and
// Tier 2 Masteries):
// - Firestorm (Flame Surge): an enemy that dies while Burning passes its
//   Burn to another enemy — overnight too, when a tick kills it.
// - Hoarfrost Aegis (Hoarfrost Burst): while the self-buff is up, an enemy
//   whose hit lands on your shield is Slowed.
// - Hearthfire / Winter's Heart (Tier 4 passives): banked Fire motes make
//   Burn ticks harder; banked Ice motes cut damage taken.
// - Shatterguard (Frost Armor): when your shield breaks it shatters for Ice
//   damage to every enemy, scaled by Frost Armor's shield size. Self-firing
//   damage, so it never reacts.
class MageCombatHooks extends ClassCombatHooks {
  static const flameSurgeId = 'mage-2-flame_surge';
  static const hoarfrostBurstId = 'mage-1-hoarfrost_burst';
  static const frostArmorId = 'mage-1-frost_armor';

  final Character character;
  final PlayerCombatStats playerCombatStats;
  // The caster's owned active skills by id, with level and Mastery.
  final Map<String, BaseActiveSkill> ownedSkills;
  final Random random;

  MageCombatHooks({
    required this.character,
    required this.playerCombatStats,
    required this.ownedSkills,
    Random? random,
  }) : random = random ?? Random();

  BaseActiveSkill? _mastered(String id) {
    final skill = ownedSkills[id];
    return skill != null && skill.isMastered ? skill : null;
  }

  // Firestorm: how many of [stacks] pass on at [share] (50% → 100% with
  // tokens); at least 1 of a Burn that had any. Pure.
  static int firestormStacks(int stacks, double share) =>
      stacks <= 0 ? 0 : max(1, (stacks * share).round());

  // Shatterguard: the raw Ice damage when a shield worth [shieldSize]
  // breaks, at [share] (50% → 100% with tokens). Pure.
  static double shatterguardRaw(int shieldSize, double share) =>
      max(0, shieldSize) * share;

  @override
  Future<void> onEnemyKilled(StatusEffectService statuses, Enemy dead) async {
    final flameSurge = _mastered(flameSurgeId);
    if (flameSurge == null) return;
    final burn = await statuses.statusEffectRepository
        .getInstance(dead.id, StatusEffectType.burn);
    if (burn == null || burn.stacks <= 0) return;
    final timer = await statuses.scheduledTimerRepository.getTimerForOwner(
        StatusEffectService.timerOwnerId(dead.id, StatusEffectType.burn),
        ScheduledTimerKind.statusEffectTick);
    final now = Clock.now();
    final remaining = timer?.remainingAt(now) ?? BaseActiveSkill.burnDuration;
    if (remaining <= Duration.zero) return;
    final living = (await statuses.enemyRepository
            .getEnemiesByEncounterId(dead.encounterId))
        .where((e) => e.currentHealth > 0)
        .toList();
    final heir = CombatService.pickOtherLiving(living, {dead.id}, random);
    if (heir == null) return;
    await statuses.applyBurn(
      targetId: heir.id,
      encounterId: dead.encounterId,
      tickDamage: burn.magnitude.round(),
      applicationDuration: remaining,
      stacks:
          firestormStacks(burn.stacks, flameSurge.mastery.tokenStep(0.5, 1.0)),
      stackCap: playerCombatStats.burnStackCap,
      now: now,
    );
  }

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    var heal = 0;
    var enemiesChanged = false;

    if (event.shieldAbsorbed > 0 &&
        _mastered(hoarfrostBurstId) != null &&
        await statuses.has(character.id, StatusEffectType.hoarfrostAegis) &&
        event.attacker.currentHealth > 0) {
      await statuses.applySlow(
        targetId: event.attacker.id,
        encounterId: event.encounterId,
        affectedTimerKind: ScheduledTimerKind.enemyMove,
        duration: FrostShard.slowDuration,
        durationMultiplier: playerCombatStats.statusDurationMultiplier,
      );
      enemiesChanged = true;
    }

    final frostArmor = _mastered(frostArmorId);
    if (event.shieldBroke && frostArmor != null) {
      final raw = shatterguardRaw(
          frostArmor.realShieldAmount(playerCombatStats),
          frostArmor.mastery.tokenStep(0.5, 1.0));
      for (final enemy in await combat.livingEnemies(event.encounterId)) {
        final result = await combat.applySelfFiringDamage(
          raw: raw,
          damageType: DamageType.ice,
          playerCombatStats: playerCombatStats,
          enemyId: enemy.id,
        );
        heal += result.lifestealHeal;
        if (result.didKill) {
          await onEnemyKilled(
              statuses, await combat.enemyRepository.getEnemyById(enemy.id));
        }
      }
      enemiesChanged = true;
    }
    return PlayerHitOutcome(
        lifestealHeal: heal, enemiesChanged: enemiesChanged);
  }

  Future<MageMotes> _motes(StatusEffectService statuses) =>
      CharacterRepository(db: statuses.db).getMageMotes(character.id);

  // Hearthfire: Burn ticks +x% per banked Fire mote. Pure.
  static double hearthfireBonus(int fireMotes, double perMote) =>
      max(0, fireMotes) * perMote;

  // Winter's Heart: damage reduction per banked Ice mote. Pure.
  static double wintersHeartReduction(int iceMotes, double perMote) =>
      max(0, iceMotes) * perMote;

  @override
  Future<double> enemyDotBonus(
      StatusEffectService statuses, StatusEffectType type) async {
    final perMote = playerCombatStats.statModifierStats.hearthfirePerMote;
    if (type != StatusEffectType.burn || perMote <= 0) return 0;
    return hearthfireBonus((await _motes(statuses)).fireMotes, perMote);
  }

  @override
  Future<List<double>> playerDamageReductionSources(
      StatusEffectService statuses) async {
    final perMote = playerCombatStats.statModifierStats.wintersHeartPerMote;
    if (perMote <= 0) return const [];
    final reduction =
        wintersHeartReduction((await _motes(statuses)).iceMotes, perMote);
    return [if (reduction > 0) reduction];
  }
}
