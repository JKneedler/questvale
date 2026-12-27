import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Warrior skill tree): Openings stack. An enemy that
// hits while already Open gains another charge, max 2 (3 with Ironclad
// Opening); its attack no longer clears the Opening (masterOfTheField).
class MasterOfTheField extends BasePassiveSkill {
  static const skillId = 'warrior-5-master_of_the_field';

  MasterOfTheField(
      {super.id = skillId, required super.data, required super.level});
}
