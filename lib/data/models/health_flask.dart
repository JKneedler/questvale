import '../../services/boss_traits.dart' show roundHalfToEven;

// The Health Flask (vault: Potions/Overview, "Health Flask"; decided
// 2026-12-29, C3). Every character carries one from level 1. It's drunk by
// hand only, for no AP, in any room of a quest; each charge heals a share
// of max health (times Flask Potency) and can't go past it. It starts every
// quest full and refills at a Campfire. There's no auto-use: surviving the
// night stays a build problem, and the flask fights attrition.
//
// Six tiers, one per zone tier, upgraded at the Lab. The tier is saved on
// the character (Characters.flaskTier); the charges a quest has used are
// saved on the quest (Quests.flaskChargesUsed), so a new quest starts full.
class HealthFlask {
  final int tier;
  // Share of max health one charge heals, before Flask Potency.
  final double heal;
  final int charges;

  const HealthFlask._(this.tier, this.heal, this.charges);

  /// The flask's 24px art at this tier (QUES-15), following the gear tier
  /// rule.
  String get artPath => 'images/potions/health-flask-$tier.png';

  static const int maxTier = 6;

  static const List<HealthFlask> tiers = [
    HealthFlask._(1, 0.25, 2),
    HealthFlask._(2, 0.25, 3),
    HealthFlask._(3, 0.30, 3),
    HealthFlask._(4, 0.30, 4),
    HealthFlask._(5, 0.35, 4),
    HealthFlask._(6, 0.35, 5),
  ];

  static HealthFlask ofTier(int tier) => tiers[tier.clamp(1, maxTier) - 1];

  static const List<String> _numerals = ['I', 'II', 'III', 'IV', 'V', 'VI'];

  String get tierNumeral => _numerals[tier - 1];

  // "25%", "30%"…
  String get healLabel => '${(heal * 100).round()}%';

  // One charge's heal for [maxHealth], with [potency] (Flask Potency, added
  // up across gear and runes) multiplying the sip, rounded half to even.
  // Zone heal modifiers are applied later, by CombatService.healCharacter.
  int sipFor(int maxHealth, {double potency = 0}) =>
      roundHalfToEven(maxHealth * heal * (1 + potency));
}
