import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:questvale/services/zone_reward_budget.dart';

// The result of rolling an exp gain into a (possibly multi-step) level-up —
// see the Skills UI ticket's subtask 1. Pure value holder, no DB access;
// LevelingService.applyExp computes one of these and the caller is
// responsible for persisting it onto Character.
class LevelUpResult extends Equatable {
  final int level;
  final int currentExp;
  final int skillPointsGained;

  const LevelUpResult({
    required this.level,
    required this.currentExp,
    required this.skillPointsGained,
  });

  bool get leveledUp => skillPointsGained > 0;

  @override
  List<Object?> get props => [level, currentExp, skillPointsGained];
}

// Deliberately not a DB-touching service (no constructor params, no
// repository) — same "pure static logic" split used by ApRewardService and
// CombatService's static methods, so the level-up math is unit-testable
// without a database and callers stay in control of when/how the result is
// persisted.
class LevelingService {
  // The level cap — the top of the last zone (vault: Level Base Values).
  static const int maxLevel = 120;

  // A normal day's AP — the pacing unit the curve is built from.
  static const int normalDayAp = 25;

  // Days of normal play a level takes: 0.25, 0.5 and 0.75 for levels 1–3,
  // then 1 + 0.075 × L.
  static double daysForLevel(int level) {
    if (level <= 3) return 0.25 * level.clamp(1, 3);
    return 1 + 0.075 * level;
  }

  // The zone (1–12) a level-L player should be in.
  static int zoneForLevel(int level) => min(12, level ~/ 10 + 1);

  // Exp needed to go from `level` to `level + 1`:
  // round(25 × d(L) × r(z), to the nearest 10), r(z) being the zone's exp
  // per AP (ZoneRewardBudget). Vault:
  // 07_Balance_and_Formulas/Level Base Values.md.
  static int expForLevel(int level) {
    final exp = normalDayAp *
        daysForLevel(level) *
        ZoneRewardBudget.expPerAp(zoneForLevel(level));
    return _roundHalfToEven(exp / 10) * 10;
  }

  // Exact halves (L60's 742.5, L80's 1417.5) go to the even neighbour, the
  // way the vault's table was computed; anything else rounds normally.
  static int _roundHalfToEven(double value) {
    final floor = value.floor();
    if (((value - floor) - 0.5).abs() < 1e-9) {
      return floor.isEven ? floor : floor + 1;
    }
    return value.round();
  }

  // Rolls `expGained` into `currentExp`, applying as many level-ups as the
  // gain covers in one pass (a single large reward — e.g. a chest — can
  // cross more than one threshold) rather than getting stuck mid-level.
  // Leftover exp past a threshold carries into the next level rather than
  // being discarded. Stops at maxLevel; exp past the cap is clamped so the
  // bar reads full rather than growing forever.
  static LevelUpResult applyExp({
    required int level,
    required int currentExp,
    required int expGained,
  }) {
    var newLevel = level;
    var newExp = currentExp + expGained;
    var skillPointsGained = 0;

    while (newLevel < maxLevel && newExp >= expForLevel(newLevel)) {
      newExp -= expForLevel(newLevel);
      newLevel += 1;
      skillPointsGained += 1;
    }
    if (newLevel >= maxLevel) {
      newExp = min(newExp, expForLevel(newLevel));
    }

    return LevelUpResult(
      level: newLevel,
      currentExp: newExp,
      skillPointsGained: skillPointsGained,
    );
  }
}
