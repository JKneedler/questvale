import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/helpers/data_formatters.dart';

// Why a skill can't be cast right now, in the words the combat screen
// uses (vault: Combat Feedback, "Why a Skill Can't Be Cast"), or null when
// it can. Checked in the order the cast checks them, so the first thing
// in the way is named. Pure: callers pass the settled numbers.
String? skillBlockReason({
  required SkillData skill,
  required int apCost,
  required int actionPoints,
  Duration? cooldownLeft,
  MageMotes? motes,
  int? rage,
  int? shadow,
  bool gateMet = true,
}) {
  if (cooldownLeft != null && cooldownLeft > Duration.zero) {
    return 'Ready in ${DataFormatters.formatCountdown(cooldownLeft)}';
  }
  if (actionPoints < apCost) {
    return 'Needs $apCost AP · you have $actionPoints';
  }
  final motesNeeded = skill.moteRequirement;
  if (motes != null && !motesNeeded.isNone) {
    if (motes.fireMotes < motesNeeded.fire) {
      return _motes(motesNeeded.fire, 'Fire', motes.fireMotes);
    }
    if (motes.iceMotes < motesNeeded.ice) {
      return _motes(motesNeeded.ice, 'Ice', motes.iceMotes);
    }
  }
  final rageCost = skill.rageCost;
  if (rage != null && !rageCost.isNone && rage < rageCost.minimum) {
    return 'Needs ${rageCost.minimum} Rage · you have $rage';
  }
  final shadowCost = skill.shadowCost;
  if (shadow != null && !shadowCost.isNone && shadow < shadowCost.minimum) {
    return shadowCost.minimum >= RogueShadow.cap
        ? 'Needs a full Shadow bar'
        : 'Needs ${shadowCost.minimum} Shadow · you have $shadow';
  }
  if (!gateMet && skill.gate != SkillGate.none) return skill.gate.needs;
  return null;
}

String _motes(int needed, String element, int held) =>
    'Needs $needed $element mote${needed == 1 ? '' : 's'} · you have $held';
