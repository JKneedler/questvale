import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';
import 'package:questvale/data/skills/mirror.dart';
import 'package:questvale/data/skills/shadowstep.dart';
import 'package:questvale/data/skills/snare.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/data/skills/vanish.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Rogue's event-driven rules (vault: Rogue skill tree):
// - Tricks: a Rigged enemy's next attack springs its trick, refilling +25
//   Shadow (plus Keen Eye's extra). Partial tricks (Tripwire half, Snare
//   75%) are already in the damage-reduction pool
//   (StatusEffectService.damageReductionSources); after the hit lands,
//   onPlayerHit clears the marker and does the rest (Tripwire's damage and
//   Caltrops, Snare's Exposed and Deadfall). Mirror turns the attack
//   instead (decideAttack): it hits a random other enemy, or fizzles onto
//   the Rogue with no Shadow when none is alive; Turncoat sends the hit
//   enemy's next attack back at the Mirrored one.
// - Self-buffs: Shadowstep (next hit −50%, next damaging cast +25% crit;
//   Fade gives Shadow when it softens a hit), Vanish (next hit −30%, or a
//   miss with Smoke and Mirrors, which Exposes the attacker), Miasma (each
//   enemy attack Poisons the attacker).
// - Dormant Toxin bursts on the Rogue's next cast hit (afterCastHit);
//   Ripe Venom adds Poison Weakness to a dose that ripened 4h or more.
// - Opportunist: +% on cast hits against enemies carrying a Rogue effect.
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

  BaseActiveSkill? _owned(String skillId) => ownedSkills[skillId];

  bool _mastered(String skillId) => _owned(skillId)?.isMastered ?? false;

  // The Shadow a sprung trick refills: +25, plus Keen Eye's extra.
  int get trickRefill =>
      ShadowService.trickRefill +
      playerCombatStats.statModifierStats.trickRefill.round();

  // A sprung trick's raw damage for [trick] (Tripwire only so far): its
  // multiplier times the Rogue's Physical attack power as self-firing
  // damage, with Trick Damage % (Cunning) in the pool. Uses the Rogue's
  // skill level and stats at spring time.
  double springDamage(RogueTrick trick, {bool targetIsEliteOrBoss = false}) {
    if (trick != RogueTrick.tripwire) return 0;
    final owned = _owned(Tripwire.skillId);
    final multiplier =
        owned is Tripwire ? owned.springMultiplier : Tripwire.defaultMultiplier;
    return multiplier *
        playerCombatStats.attackPowerWith(DamageType.physical,
            source: DamageSource.selfFiring,
            targetIsEliteOrBoss: targetIsEliteOrBoss,
            extraLines: [playerCombatStats.statModifierStats.trickDamage]);
  }

  Future<StatusEffectInstance?> _buff(
          StatusEffectService statuses, StatusEffectType type) =>
      statuses.statusEffectRepository.getInstance(character.id, type);

  // Whether Shadowstep's defensive part is still unused. Pure.
  static bool defenceUnused(StatusEffectInstance? buff) =>
      buff != null && buff.stacks >= Shadowstep.defenceUnused;

  Future<void> _gainShadow(StatusEffectService statuses, int amount) async {
    if (amount <= 0) return;
    await ShadowService(characterRepository: statuses.characterRepository)
        .gain(character.id, amount);
  }

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    var heal = 0;
    var changed = false;

    // Shadowstep softened this hit: its defensive part is used. Fade
    // (its Mastery) puts the Rogue back in the shadows.
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    if (defenceUnused(step)) {
      await _useShadowstepPart(statuses, step!, defence: true);
      if (_mastered(Shadowstep.skillId)) {
        await _gainShadow(statuses,
            _owned(Shadowstep.skillId)!.mastery.tokenStep(20, 40).round());
      }
    }
    // Vanish softened it.
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    if (vanish != null && vanish.stacks == Vanish.softens) {
      await statuses.removeEffect(character.id, StatusEffectType.vanish);
    }

    final attacker = event.attacker;
    final trick = await statuses.riggedTrick(attacker.id);
    if (trick != null && trick != RogueTrick.mirror) {
      await statuses.clearMarker(attacker.id, CombatMarkerType.rigged);
      final current = await combat.enemyRepository.getEnemyById(attacker.id);
      final alive = current.currentHealth > 0;
      switch (trick) {
        case RogueTrick.tripwire:
          final raw = springDamage(trick,
              targetIsEliteOrBoss:
                  combat.enemyDataFor(attacker)?.role.isEliteOrBoss ?? false);
          if (raw > 0 && alive) {
            final result = await combat.applySelfFiringDamage(
              raw: raw,
              damageType: DamageType.physical,
              playerCombatStats: playerCombatStats,
              enemyId: attacker.id,
            );
            heal += result.lifestealHeal;
            changed = true;
            // Caltrops (Tripwire's Mastery): the wire also Poisons.
            if (!result.didKill && _mastered(Tripwire.skillId)) {
              await BaseActiveSkill.poisonOn(
                  combat, playerCombatStats, current, event.encounterId,
                  stacks: _owned(Tripwire.skillId)!
                      .mastery
                      .tokenStep(3, 6)
                      .round());
            }
          }
          break;
        case RogueTrick.snare:
          if (alive) {
            await statuses.applyExposed(
                targetId: attacker.id,
                encounterId: event.encounterId,
                duration: Snare.exposedFor,
                durationMultiplier: playerCombatStats.statusDurationMultiplier);
            // Deadfall (Snare's Mastery): caught low, the next ambush on
            // it costs only the minimum.
            final snare = _owned(Snare.skillId);
            final maxHealth = combat.enemyDataFor(current)?.health ?? 0;
            if (snare is Snare &&
                snare.isMastered &&
                maxHealth > 0 &&
                current.currentHealth < maxHealth * snare.deadfallThreshold) {
              await statuses.setMarker(attacker.id, CombatMarkerType.deadfall);
            }
          }
          break;
        case RogueTrick.mirror:
          break;
      }
      await _gainShadow(statuses, trickRefill);
    }
    return PlayerHitOutcome(lifestealHeal: heal, enemiesChanged: changed);
  }

  // Miasma, Turncoat, Mirror and Smoke and Mirrors, before the attack
  // lands. Every outcome still counts as the attacker's attack.
  @override
  Future<EnemyAttackOutcome> decideAttack(CombatService combat,
      {required Enemy attacker,
      required EnemyAttackData attack,
      required List<Enemy> enemies,
      required String encounterId}) async {
    final statuses = combat.statusEffectService;

    // Miasma: every attack made inside the cloud Poisons the attacker.
    final miasma = await _buff(statuses, StatusEffectType.miasma);
    if (miasma != null && miasma.magnitude > 0) {
      await BaseActiveSkill.poisonOn(
          combat, playerCombatStats, attacker, encounterId,
          stacks: miasma.magnitude.round());
    }

    Future<void> redirect(Enemy target, {double share = 1}) =>
        combat.applyRedirectedAttack(
            attackerId: attacker.id,
            targetId: target.id,
            attack: attack,
            playerCombatStats: playerCombatStats,
            share: share);

    // Turncoat: this enemy was hit by a Mirrored attack, so this attack
    // goes back at the enemy that sent it (no Shadow: not a sprung trick).
    final turncoat =
        await statuses.getMarker(attacker.id, CombatMarkerType.turncoat);
    if (turncoat != null) {
      await statuses.clearMarker(attacker.id, CombatMarkerType.turncoat);
      final target = enemies.firstWhereOrNull((e) => e.id == turncoat.refId);
      final current = target == null
          ? null
          : await combat.enemyRepository.getEnemyById(target.id);
      if (current != null && current.currentHealth > 0) {
        await redirect(current, share: turncoat.stacks / 100);
        return EnemyAttackOutcome.redirected;
      }
    }

    // Mirror: the attack hits a random other living enemy instead; with
    // none left it fizzles (hits the Rogue, no Shadow).
    if (await statuses.riggedTrick(attacker.id) == RogueTrick.mirror) {
      await statuses.clearMarker(attacker.id, CombatMarkerType.rigged);
      final living = <Enemy>[
        for (final e in enemies) await combat.enemyRepository.getEnemyById(e.id)
      ];
      final target =
          CombatService.pickRedirectTarget(attacker, living, combat.random);
      if (target != null) {
        await redirect(target);
        await _gainShadow(statuses, trickRefill);
        final mirror = _owned(Mirror.skillId);
        if (mirror is Mirror && mirror.isMastered) {
          final hit = await combat.enemyRepository.getEnemyById(target.id);
          if (hit.currentHealth > 0) {
            await statuses.setMarker(hit.id, CombatMarkerType.turncoat,
                stacks: mirror.turncoatPercent, refId: attacker.id);
          }
        }
        return EnemyAttackOutcome.redirected;
      }
    }

    // Smoke and Mirrors (Vanish's Mastery): this attack misses, and the
    // attacker is Exposed.
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    if (vanish != null && vanish.stacks == Vanish.misses) {
      await statuses.removeEffect(character.id, StatusEffectType.vanish);
      final owned = _owned(Vanish.skillId);
      await statuses.applyExposed(
          targetId: attacker.id,
          encounterId: encounterId,
          duration: owned is Vanish
              ? owned.exposeAfterMiss
              : const Duration(hours: 2),
          durationMultiplier: playerCombatStats.statusDurationMultiplier);
      return EnemyAttackOutcome.missed;
    }
    return EnemyAttackOutcome.hit;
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

  // Shadowstep's defensive part (−50%) and Vanish's (−30% → 40%), pooled
  // with the other damage-reduction sources.
  @override
  Future<List<double>> playerDamageReductionSources(
      StatusEffectService statuses) async {
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    final vanish = await _buff(statuses, StatusEffectType.vanish);
    return [
      if (defenceUnused(step)) Shadowstep.damageReduction,
      if (vanish != null && vanish.stacks == Vanish.softens) vanish.magnitude,
    ];
  }

  // Shadowstep's other part: the next damaging cast's hits get +25% crit
  // chance. Rigging a trick isn't a hit, so it doesn't use it.
  @override
  Future<double> takeCastCritBonus(StatusEffectService statuses,
      String casterId, SkillData skillData) async {
    if (skillData.category == SkillCategory.trick) return 0;
    final step = await _buff(statuses, StatusEffectType.shadowstep);
    if (step == null || step.magnitude <= 0) return 0;
    final bonus = step.magnitude;
    await _useShadowstepPart(statuses, step, crit: true);
    return bonus;
  }

  // Whether [enemyId] carries any of the Rogue's effects (Opportunist).
  static Future<bool> carriesRogueEffect(
      StatusEffectService statuses, String enemyId) async {
    for (final type in const [
      StatusEffectType.poison,
      StatusEffectType.weaknessPoison,
      StatusEffectType.exposed,
    ]) {
      if (await statuses.statusEffectRepository.getInstance(enemyId, type) !=
          null) {
        return true;
      }
    }
    return await statuses.hasMarker(enemyId, CombatMarkerType.rigged) ||
        await statuses.hasMarker(enemyId, CombatMarkerType.dormantToxin);
  }

  @override
  Future<List<double>> castHitLines(
      StatusEffectService statuses, Enemy enemy, SkillData skillData) async {
    final opportunist = playerCombatStats.statModifierStats.opportunistDamage;
    if (opportunist <= 0) return const [];
    return [if (await carriesRogueEffect(statuses, enemy.id)) opportunist];
  }

  // A cast hit bursts the target's Dormant Toxin into Poison stacks.
  @override
  Future<void> afterCastHit(CombatService combat, Enemy enemy,
      SkillData skillData, String encounterId) async {
    final statuses = combat.statusEffectService;
    final dose =
        await statuses.getMarker(enemy.id, CombatMarkerType.dormantToxin);
    if (dose == null) return;
    await statuses.clearMarker(enemy.id, CombatMarkerType.dormantToxin);
    final now = Clock.now();
    final owned = _owned(DormantToxin.skillId);
    final toxin = owned is DormantToxin ? owned : null;
    await BaseActiveSkill.poisonOn(
        combat, playerCombatStats, enemy, encounterId,
        stacks: DormantToxin.ripened(dose, now),
        percentOfAttackPower: toxin?.percentPerStack ??
            BaseActiveSkill.poisonTickPercentOfAttackPower);
    // Ripe Venom (its Mastery): a dose that ripened 4h or more also
    // lowers Poison resist.
    if (toxin != null && toxin.isMastered && DormantToxin.isRipe(dose, now)) {
      await statuses.applyWeakness(
          targetId: enemy.id,
          encounterId: encounterId,
          damageType: DamageType.poison,
          amount: toxin.ripeWeakness,
          duration: DormantToxin.ripeWeaknessDuration,
          durationMultiplier: playerCombatStats.statusDurationMultiplier);
    }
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
