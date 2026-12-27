import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 5, the Pyromancer's capstone (vault: Mage skill tree). Requires ≥3
// Fire and spends every Fire mote to detonate every enemy's Burn at once:
// what each Burn had left lands, +x% per mote spent (its statusMagnitude),
// and the Burns end. Hearthfire counts the spent motes too (they were
// banked a moment ago), and Weakness lowers the resist each detonation
// lands through. Self-firing Fire damage, like Combust's.
//
// Cataclysm (Mastery): an enemy Pyroclasm kills explodes, dealing 25% →
// 50% (token steps) of what killed it to every other enemy. Explosions
// that kill explode in turn, so it can chain.
class Pyroclasm extends BaseActiveSkill {
  Pyroclasm({
    super.id = 'mage-5-pyroclasm',
    required super.data,
    required super.level,
  });

  double get bonusPerMote =>
      data.statusMagnitude(StatusEffectType.burn)?.valueAtLevel(level) ?? 0.25;

  double get cataclysmShare => mastery.tokenStep(0.25, 0.5);

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(bonusPerMote));

  // A detonation's raw damage for [remaining] Burn damage, [motes] spent,
  // and Hearthfire's [hearthfirePerMote]. Pure.
  static double detonation(int remaining, int motes, double bonusPerMote,
          {double hearthfirePerMote = 0}) =>
      remaining * (1 + (bonusPerMote + hearthfirePerMote) * motes);

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    final statuses = combatService.statusEffectService;
    final motes = context.moteResult.motesConsumed;
    final hearthfire = playerCombatStats.statModifierStats.hearthfirePerMote;

    // Every Burn is detonated before any lands, so an early kill can't
    // waste a later Burn.
    final detonations = <String, double>{};
    for (final enemy in targettedEnemies) {
      final burst = await statuses.detonateBurn(enemy.id);
      if (burst == null || burst.rawDamage <= 0) continue;
      detonations[enemy.id] = detonation(burst.rawDamage, motes, bonusPerMote,
          hearthfirePerMote: hearthfire);
    }

    final explosions = <double>[];
    for (final entry in detonations.entries) {
      final target =
          await combatService.enemyRepository.getEnemyById(entry.key);
      if (target.currentHealth <= 0) continue;
      final result = await combatService.applySelfFiringDamage(
        cause: CombatEventCause.burst,
        raw: entry.value,
        damageType: DamageType.fire,
        playerCombatStats: playerCombatStats,
        enemyId: entry.key,
      );
      if (result.didKill && isMastered) {
        explosions.add(entry.value * cataclysmShare);
      }
    }

    // Cataclysm: each explosion hits every enemy still standing; each kill
    // queues the next, smaller one.
    while (explosions.isNotEmpty) {
      final raw = explosions.removeAt(0);
      if (raw < 1) continue;
      final living = await combatService.livingEnemies(context.encounterId);
      for (final enemy in living) {
        final result = await combatService.applySelfFiringDamage(
          cause: CombatEventCause.burst,
          raw: raw,
          damageType: DamageType.fire,
          playerCombatStats: playerCombatStats,
          enemyId: enemy.id,
        );
        if (result.didKill) explosions.add(raw * cataclysmShare);
      }
    }
  }
}
