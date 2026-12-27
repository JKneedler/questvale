import 'package:questvale/data/skills/base_passive_skill.dart';

// Tier 5 passive (vault: Rogue skill tree): the Rogue can rig themselves
// (tap yourself while aiming a single-target trick). One trick on the
// Rogue at a time, sprung by whichever enemy attacks first.
class MasterOfTricks extends BasePassiveSkill {
  static const skillId = 'rogue-5-master_of_tricks';

  MasterOfTricks(
      {super.id = skillId, required super.data, required super.level});

  @override
  String get description => data.description;
}
