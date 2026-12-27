import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/battle_sense.dart';
import 'package:questvale/data/skills/brace.dart';
import 'package:questvale/data/skills/challenge.dart';
import 'package:questvale/data/skills/retaliate.dart';
import 'package:questvale/data/skills/slash.dart';
import 'package:questvale/data/skills/war_cry.dart';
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
// - Retaliation (strikeBack): Physical self-firing hits back at enemies —
//   Retaliate (and Wrath), and Spiked Guard on Brace's shield.
// - Masteries that fire on events: Counter Slash, Spiked Guard, Rising
//   Fury, Challenger's Mark, Wrath.
// - Unyielding: once per quest, a killing blow leaves the Warrior at 1 HP.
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
  // basic attack, unless Slash is Mastered (Counter Slash). Pure.
  static bool spendsOpenings(SkillData skillData,
          {bool counterSlash = false}) =>
      skillData.id != Slash.skillId || counterSlash;

  bool _mastered(String skillId) => ownedSkills[skillId]?.isMastered ?? false;

  BaseActiveSkill? _owned(String skillId) => ownedSkills[skillId];

  // Counter Slash: Slash's counter bonus is 50% → 100% of the normal one.
  double get counterSlashShare =>
      _owned(Slash.skillId)?.mastery.tokenStep(0.5, 1.0) ?? 0;

  // Spiked Guard: share of the damage Brace's shield absorbed that strikes
  // back, 30% → 60%.
  double get spikedGuardShare =>
      _owned(Brace.skillId)?.mastery.tokenStep(0.3, 0.6) ?? 0;

  // Every Rage bonus on a direct hit: Hot-Blooded, Brace when the hit
  // lands on its shield and Deadline's synced hits add together; Frenzied
  // Rampage then doubles the lot. Pure.
  static double hitMultiplier(
          {double hotBlooded = 0,
          bool onBracedShield = false,
          double deadline = 0,
          bool frenzied = false}) =>
      (1 + hotBlooded + (onBracedShield ? Brace.rageBonus : 0) + deadline) *
      (frenzied ? 2 : 1);

  // Deadline's Rage bonus on [attackerId]'s hit (0 without the marker) and
  // whether Frenzied Rampage is on.
  Future<double> _deadline(
      StatusEffectService statuses, String? attackerId) async {
    if (attackerId == null) return 0;
    final marker =
        await statuses.getMarker(attackerId, CombatMarkerType.deadline);
    return (marker?.stacks ?? 0) / 100;
  }

  Future<bool> _frenzied(StatusEffectService statuses, String id) async =>
      await statuses.statusEffectRepository
          .getInstance(id, StatusEffectType.frenziedRampage) !=
      null;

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
            onBracedShield: braced && event.shieldAbsorbed > 0,
            deadline: await _deadline(statuses, event.attacker.id),
            frenzied: await _frenzied(statuses, id)));
    if (rage > 0) {
      await RageService(characterRepository: combat.characterRepository)
          .gain(id, rage);
    }
    // The attacker is left Open until its next attack (reconcile cleared
    // any old Opening as this attack started).
    if (openingsOn) {
      await statuses.setMarker(event.attacker.id, CombatMarkerType.open);
    }
    await _risingFury(statuses, id);
    await _challengersMark(statuses, event);

    var heal = 0;
    var changed = false;
    Future<void> strike(String targetId, double raw) async {
      if (raw <= 0) return;
      final result = await strikeBack(combat,
          targetId: targetId,
          raw: raw,
          currentHealth: event.character.currentHealth);
      heal += result.lifestealHeal;
      changed = true;
    }

    // Spiked Guard (Brace's Mastery): hits on Brace's shield strike back
    // for a share of what the shield absorbed.
    if (braced && event.shieldAbsorbed > 0 && _mastered(Brace.skillId)) {
      await strike(event.attacker.id, event.shieldAbsorbed * spikedGuardShare);
    }
    // Retaliate: a share of the raw hit back at the attacker, and with
    // Wrath a share of that at every other enemy.
    final retaliate = await statuses.statusEffectRepository
        .getInstance(id, StatusEffectType.retaliate);
    if (retaliate != null) {
      final raw = event.rawDamage * retaliate.magnitude;
      await strike(event.attacker.id, raw);
      final wrath = (_owned(Retaliate.skillId) as Retaliate?)?.wrathShare ?? 0;
      if (wrath > 0) {
        for (final other in await combat.livingEnemies(event.encounterId)) {
          if (other.id != event.attacker.id) {
            await strike(other.id, raw * wrath);
          }
        }
      }
    }

    // Brace's bonus lasts as long as its shield.
    if (braced && event.shieldBroke) {
      await statuses.removeEffect(id, StatusEffectType.braced);
    }
    return PlayerHitOutcome(lifestealHeal: heal, enemiesChanged: changed);
  }

  // Rising Fury (War Cry's Mastery): each direct attack while War Cry
  // lasts adds +3% to it, up to the cap. The buff's stacks − 1 count the
  // attacks so far.
  Future<void> _risingFury(StatusEffectService statuses, String id) async {
    final warCry = _owned(WarCry.skillId);
    if (warCry is! WarCry || !warCry.isMastered) return;
    final buff = await statuses.statusEffectRepository
        .getInstance(id, StatusEffectType.warCry);
    if (buff == null) return;
    final counted = buff.stacks - 1;
    if ((counted + 1) * WarCry.furyPerHit > warCry.furyCap + 1e-9) return;
    await statuses.statusEffectRepository.upsertInstance(buff.copyWith(
        stacks: buff.stacks + 1,
        magnitude: buff.magnitude + WarCry.furyPerHit));
  }

  // Challenger's Mark (Challenge's Mastery): the Marked enemy's hit landed.
  Future<void> _challengersMark(
      StatusEffectService statuses, PlayerHitEvent event) async {
    final mark = await statuses.getMarker(
        event.attacker.id, CombatMarkerType.challengerMark);
    if (mark == null) return;
    await statuses.applySelfBuff(
      targetId: event.character.id,
      encounterId: event.encounterId,
      buff: StatusEffectType.challengersMark,
      duration: Challenge.markDuration,
      magnitude: mark.stacks / 100,
    );
  }

  // Unyielding: once per quest, a killing blow leaves the Warrior at 1 HP,
  // healed by a share of max HP. The flag resets with the Rage bar.
  @override
  Future<Character?> saveFromDeath(
      StatusEffectService statuses, Character downed) async {
    final heal = playerCombatStats.statModifierStats.unyieldingHeal;
    if (heal <= 0) return null;
    final rage = RageService(characterRepository: statuses.characterRepository);
    if ((await rage.rageOf(downed.id)).unyieldingUsed) return null;
    await rage.markUnyieldingUsed(downed.id);
    return statuses.characterRepository.updateCharacter(downed.copyWith(
        currentHealth: unyieldingHealth(playerCombatStats.maxHealth, heal)));
  }

  // The HP Unyielding leaves: 1, plus [heal] of [maxHealth]. Pure.
  static int unyieldingHealth(int maxHealth, double heal) =>
      (1 + (maxHealth * heal).round()).clamp(1, maxHealth).toInt();

  @override
  Future<double> castHitMultiplier(
      StatusEffectService statuses, Enemy enemy, SkillData skillData) async {
    final counterSlash = _mastered(Slash.skillId);
    if (!openingsOn || !spendsOpenings(skillData, counterSlash: counterSlash)) {
      return 1;
    }
    if (!await statuses.spendMarker(enemy.id, CombatMarkerType.open)) return 1;
    await _momentum(statuses, enemy.encounterId);
    final share = skillData.id == Slash.skillId ? counterSlashShare : 1.0;
    return 1 + counterBonus * share;
  }

  static const momentumMaxStacks = 5;
  static const momentumDuration = Duration(hours: 12);

  // Momentum (Tier 3 passive): each Opening spent adds a stack of +x%
  // damage, up to 5; a new stack refreshes the 12h. It joins the pool from
  // the next cast on.
  Future<void> _momentum(
      StatusEffectService statuses, String encounterId) async {
    final perStack = playerCombatStats.statModifierStats.momentumPerStack;
    if (perStack <= 0) return;
    final buff = await statuses.statusEffectRepository
        .getInstance(character.id, StatusEffectType.momentum);
    final stacks =
        ((buff?.stacks ?? 0) + 1).clamp(1, momentumMaxStacks).toInt();
    await statuses.applySelfBuff(
      targetId: character.id,
      encounterId: encounterId,
      buff: StatusEffectType.momentum,
      duration: momentumDuration,
      stacks: stacks,
      magnitude: perStack * stacks,
    );
  }

  // Retaliation and the Warrior's other strike-backs (Retaliate, Spiked
  // Guard, Wrath): [raw] Physical damage at [targetId] before the +% pool,
  // which it gets (Physical %, self-buffs, Low-Health Damage %, Bloodlust).
  // Self-firing: ignores Armor, never crits, never spends or makes
  // Openings, and heals through lifesteal (doubled by Sanguine Rush),
  // returned in the result for the caller to apply. [currentHealth] is the
  // Warrior's HP now, for the HP-based lines.
  Future<DamageResult> strikeBack(CombatService combat,
      {required String targetId,
      required double raw,
      required int currentHealth}) async {
    final statuses = combat.statusEffectService;
    final stats = playerCombatStats.statModifierStats;
    final shielded = ((await statuses.statusEffectRepository
                    .getInstance(character.id, StatusEffectType.shield))
                ?.magnitude ??
            0) >
        0;
    final lines = <double>[
      await statuses.selfBuffDamageBonus(character.id),
      ...CombatService.healthLines(
          currentHealth, playerCombatStats.maxHealth, stats),
      // Fortress: retaliation hits harder while the Warrior holds a Shield.
      if (shielded) stats.fortressRetaliation,
    ].where((l) => l > 0);
    final pooled = raw *
        DamageFormula.damageBonusMultiplier(playerCombatStats.damageBonusLines(
            DamageType.physical,
            source: DamageSource.selfFiring,
            extraLines: lines));
    final result = await combat.applySelfFiringDamage(
      raw: pooled,
      damageType: DamageType.physical,
      playerCombatStats: playerCombatStats,
      enemyId: targetId,
      ignoreArmor: true,
    );
    // Lifesteal as the Warrior has it now (Bloodthirst, Sanguine Rush).
    final heal = DamageFormula.lifestealFor(
        result.damageDone,
        await combat.lifeStealFor(
            character.id, currentHealth, playerCombatStats),
        source: DamageSource.selfFiring);
    if (heal == result.lifestealHeal) return result;
    return DamageResult(
        damageDone: result.damageDone,
        didKill: result.didKill,
        lifestealHeal: heal,
        overkill: result.overkill);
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
      StatusEffectService statuses, String characterId, int rawDamage,
      {String? attackerId}) async {
    final shield = await statuses.statusEffectRepository
        .getInstance(characterId, StatusEffectType.shield);
    final onBraced =
        (shield?.magnitude ?? 0) > 0 && await _braced(statuses, characterId);
    return RageService.rageFromHit(rawDamage, _baseMaxHealth,
        multiplier: hitMultiplier(
            hotBlooded: _hotBlooded,
            onBracedShield: onBraced,
            deadline: await _deadline(statuses, attackerId),
            frenzied: await _frenzied(statuses, characterId)));
  }
}
