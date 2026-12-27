import 'dart:math';

import 'package:questvale/data/providers/game_data_models/quest_zone.dart';

// Each zone's reward budget per AP spent there (vault:
// 07_Balance_and_Formulas/Level Base Values.md, Zone Rewards). Fieldlands is
// the anchor; every zone after it is ×√1.5, so ×1.5 per tier — the same step
// as gear's tier scaling. The level curve (LevelingService.expForLevel)
// reads expPerAp too, so both stay on one formula.
//
// Kept in code rather than data/balance.json: the level curve is pure static
// math with no GameData to hand, and the numbers are design constants, not
// tuning knobs that change without a vault decision.
class ZoneRewardBudget {
  static const double baseExpPerAp = 16;
  static const double baseGoldPerAp = 6;
  static const double stepPerTier = 1.5;

  // Fieldlands' run AP, the anchor for run length and the forge's Q.
  static const int fieldlandsApPerRun = 15;

  // Share of a run's budget paid as the quest completion bonus, set by
  // Fieldlands' bonus (120 exp, 40–60 gold) over its 15-AP run (vault:
  // Level Base Values, "Completion bonus per zone"). Every zone keeps this
  // share of its own run's budget, however long the run; its enemies (and
  // chests, for gold) pay the rest.
  static const double completionExpShare = 120 / (16 * 15);
  static const double completionGoldShare = 50 / (6 * 15);

  // Runs get longer as zones go up (vault: Combat Formulas, AP per Run): a
  // fight costs about the same AP at every level, so a run's AP follows its
  // room count. Fieldlands' fieldlandsApPerRun over its 6 rooms sets the rate.
  static const double apPerRoom = 2.5;

  // The AP a typical full run of [zone] costs: its average rooms × apPerRoom.
  static double expectedApPerRun(QuestZone zone) {
    final floors = (zone.minFloors + zone.maxFloors) / 2;
    final roomsPerFloor =
        (zone.minEncountersPerFloor + zone.maxEncountersPerFloor) / 2;
    return floors * roomsPerFloor * apPerRoom;
  }

  // ×1.5 per tier, two zones per tier. `zone` is 1-based (Fieldlands = 1).
  static double zoneMultiplier(int zone) =>
      pow(stepPerTier, (zone - 1) / 2).toDouble();

  static double expPerAp(int zone) => baseExpPerAp * zoneMultiplier(zone);
  static double goldPerAp(int zone) => baseGoldPerAp * zoneMultiplier(zone);

  // A run's whole budget for [zone] (1-based) when it costs [apPerRun] AP.
  static double expPerRun(int zone, double apPerRun) =>
      expPerAp(zone) * apPerRun;
  static double goldPerRun(int zone, double apPerRun) =>
      goldPerAp(zone) * apPerRun;

  // What a full run's enemies should pay: the run's budget minus the
  // completion bonus. Enemy gold also covers chest gold.
  static double enemyExpPerRun(int zone, double apPerRun) =>
      expPerRun(zone, apPerRun) * (1 - completionExpShare);
  static double enemyGoldPerRun(int zone, double apPerRun) =>
      goldPerRun(zone, apPerRun) * (1 - completionGoldShare);
}
