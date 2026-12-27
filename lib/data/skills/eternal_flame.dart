import 'package:collection/collection.dart';
import 'package:questvale/data/skills/base_passive_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Tier 5 Pyromancer passive (vault: Mage skill tree): Burn's stack cap
// rises from 10 to 15. Its stat line (burnStackCapBonus, flat stacks) is
// read through PlayerCombatStats.burnStackCap by every Mage Burn.
class EternalFlame extends BasePassiveSkill {
  EternalFlame({
    super.id = 'mage-5-eternal_flame',
    required super.data,
    required super.level,
  });

  int get bonusStacks =>
      (data.statModifierEffects.firstOrNull?.valueAtLevel(level) ?? 0).round();

  @override
  String get description => data.description
      .replaceAll('N', '${StatusEffectType.burn.stackCap + bonusStacks}');
}
