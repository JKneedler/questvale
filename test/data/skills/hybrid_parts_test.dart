import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

class _Hybrid extends BaseActiveSkill {
  _Hybrid(SkillData data) : super(id: data.id, data: data, level: 3);

  @override
  String get description => '';

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {}
}

void main() {
  test('a hybrid skill splits into a Fire part and an Ice part', () {
    final skill = _Hybrid(const SkillData(
      id: 'spark',
      characterClass: CharacterClass.mage,
      tier: 2,
      name: 'Spark',
      description: '',
      iconPath: '',
      type: SkillType.active,
      buttonColor: SkillButtonColor.arcanePurple,
      effects: [
        SkillEffectComponent(
            kind: SkillEffectKind.damage,
            baseValue: 1.0,
            valueScaler: 0.25,
            damageType: SkillDamageType.fire),
        SkillEffectComponent(
            kind: SkillEffectKind.damage,
            baseValue: 0.8,
            valueScaler: 0.2,
            damageType: SkillDamageType.ice),
      ],
    ));
    final parts = skill.hybridParts(scale: 2);
    expect(parts.map((p) => p.damageType),
        [SkillDamageType.fire, SkillDamageType.ice]);
    expect(parts[0].damageMultiplier, closeTo(3.0, 1e-9)); // 1.5 × 2
    expect(parts[1].damageMultiplier, closeTo(2.4, 1e-9)); // 1.2 × 2
  });
}
