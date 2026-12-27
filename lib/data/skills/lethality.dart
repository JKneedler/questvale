import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 3 passive (vault: Rogue skill tree): crit damage +10% → 25%, and the
// Rogue's Exposed lasts +2h (BaseActiveSkill.expose).
class Lethality extends BasePassiveSkill {
  static const skillId = 'rogue-3-lethality';

  Lethality({super.id = skillId, required super.data, required super.level});
}
