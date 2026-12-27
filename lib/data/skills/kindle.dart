import 'dart:math';

import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 2, the Pyromancer's engine (vault: Mage skill tree): spends every
// banked Fire mote to put Burn stacks on one enemy instead of dealing
// damage (2 per mote). Each stack burns for this skill's own per-stack
// size (its statusMagnitude), which grows with level.
class Kindle extends BaseActiveSkill {
  static const stacksPerMote = 2;

  Kindle({
    super.id = 'mage-2-kindle',
    required super.data,
    required super.level,
  });

  double get percentPerStack =>
      data.statusMagnitude(StatusEffectType.burn)?.valueAtLevel(level) ??
      BaseActiveSkill.burnTickPercentOfAttackPower;

  @override
  String get description =>
      data.description.replaceAll('x%', percentText(percentPerStack));

  @override
  String combatDescription(PlayerCombatStats playerCombatStats) =>
      data.description.replaceAll('x% of attack power',
          '${max(1, (percentPerStack * playerCombatStats.fireAttackPower).round())}');

  // The stacks a cast spending [motes] Fire motes puts on. Pure.
  static int stacksFor(int motes) => max(0, motes) * stacksPerMote;

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final target = targettedEnemies.first;
    final stacks = stacksFor(context.moteResult.motesConsumed);
    final before = await _stacksOn(combatService, target.id);
    await BaseActiveSkill.burn(
        combatService, playerCombatStats, target, context,
        stacks: stacks, percentOfAttackPower: percentPerStack);
    if (!isMastered) return;

    // Bonfire (Mastery): stacks past Burn's cap spill onto 1 → 3 other
    // enemies (token steps) instead of being lost.
    var spill = overflow(before, stacks, StatusEffectType.burn.stackCap);
    final exclude = {target.id};
    final living = await combatService.livingEnemies(context.encounterId);
    for (var i = 0; i < spillTargets && spill > 0; i++) {
      final next = CombatService.pickOtherLiving(living, exclude, _random);
      if (next == null) return;
      exclude.add(next.id);
      final room = max(
          0,
          StatusEffectType.burn.stackCap -
              await _stacksOn(combatService, next.id));
      final given = min(room, spill);
      if (given <= 0) continue;
      await BaseActiveSkill.burn(
          combatService, playerCombatStats, next, context,
          stacks: given, percentOfAttackPower: percentPerStack);
      spill -= given;
    }
  }

  final Random _random = Random();

  int get spillTargets => mastery.tokenStep(1, 3).round();

  // Stacks past [cap] when adding [adding] to [existing]. Pure.
  static int overflow(int existing, int adding, int cap) =>
      max(0, existing + adding - cap);

  static Future<int> _stacksOn(CombatService combatService, String id) async =>
      (await combatService.statusEffectService.statusEffectRepository
              .getInstance(id, StatusEffectType.burn))
          ?.stacks ??
      0;
}
