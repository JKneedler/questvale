import 'package:collection/collection.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';

abstract class BasePassiveSkill {
  final String id;
  final SkillData data;
  final int level;

  BasePassiveSkill({
    required this.id,
    required this.data,
    required this.level,
  });

  // Shared 'x%' description-template formatter — mirrors
  // BaseActiveSkill.percentText exactly (a SkillEffectComponent's
  // baseValue is stored as a fraction, 1.5 == 150%).
  String percentText(double? value) => '${((value ?? 0) * 100).round()}%';

  // Generic default: substitutes the first statModifier-kind effect
  // component's value at this passive's level into the description
  // template — the same SkillEffectComponent.valueAtLevel statModifiers()
  // below applies, so the text can never show a different number.
  String get description => data.description.replaceAll('x%',
      percentText(data.statModifierEffects.firstOrNull?.valueAtLevel(level)));

  // Stat modifiers this passive contributes while invested — see
  // PlayerStatModifierStats.fromStatModifiers's passiveModifiers param.
  // Generic default: every statModifier-kind effect component that
  // declares a real StatModifierType becomes a PassiveStatModifier worth
  // that component's value at this skill's level. A component with a null
  // statModifierType contributes nothing. Override for a passive that
  // needs real conditional logic instead of a flat per-level value.
  List<PassiveStatModifier> statModifiers() {
    return data.statModifierEffects
        .where((e) => e.statModifierType != null)
        .map((e) => PassiveStatModifier(
            type: e.statModifierType!, value: e.valueAtLevel(level)))
        .toList();
  }
}
