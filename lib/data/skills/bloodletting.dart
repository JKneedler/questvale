import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';

// Tier 2 (vault: Warrior skill tree): lose 15% of current HP (never below
// 1) and gain Rage as if hit for that amount (Hot-Blooded counts). Not an
// enemy attack: no Opening, no retaliation, no Rising Fury, and it can't
// kill, so it never uses Unyielding. Mastery, Sanguine Rush: lifesteal is
// doubled for 3h → 6h.
class Bloodletting extends BaseActiveSkill {
  static const skillId = 'warrior-2-bloodletting';
  static const hpShare = 0.15;

  Bloodletting({super.id = skillId, required super.data, required super.level});

  Duration get rushDuration =>
      Duration(minutes: (mastery.tokenStep(3, 6) * 60).round());

  // HP lost from [currentHealth]: 15%, never leaving less than 1. Pure.
  static int hpLost(int currentHealth) =>
      max(0, min((currentHealth * hpShare).round(), currentHealth - 1));

  @override
  String get description => data.description;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final repo = combatService.characterRepository;
    final caster = await repo.getCharacterById(context.caster.id);
    final lost = hpLost(caster.currentHealth);
    if (lost > 0) {
      await repo.updateCharacter(
          caster.copyWith(currentHealth: caster.currentHealth - lost));
      CombatEvents.damage(
          cause: CombatEventCause.selfDamage,
          actorId: caster.id,
          targetId: caster.id,
          skillId: data.id,
          amount: lost,
          damageType: DamageType.physical);
      final rage = RageService.rageFromHit(
          lost, RageService.baseMaxHealthFor(caster),
          multiplier: 1 + playerCombatStats.statModifierStats.rageGain);
      await WarriorCombatHooks.gainRage(combatService.statusEffectService,
          characterId: caster.id,
          encounterId: context.encounterId,
          amount: rage,
          frenzyPerStack: playerCombatStats.statModifierStats.frenzyPerStack);
    }
    if (isMastered) {
      await combatService.statusEffectService.applySelfBuff(
        targetId: caster.id,
        encounterId: context.encounterId,
        buff: StatusEffectType.sanguineRush,
        duration: rushDuration,
      );
    }
  }
}
