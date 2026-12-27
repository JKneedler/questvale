import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/balance_data.dart';
import 'package:questvale/helpers/clock.dart';

// AP-per-difficulty and the daily earning cap are deliberately configurable
// (data/balance.json) — the vault's Tasks & Habits design doc leaves the
// exact numbers undecided, only that difficulty scales AP, habits earn
// somewhat less than tasks, and the daily cap should have a low soft cap and
// a very high hard cap. Streak-based AP scaling is explicitly flagged as
// "not yet decided" there too, so it isn't implemented here.
// What a completion actually put in the AP bank, and whether some of it was
// thrown away because the bank hit its hard cap.
class ApGrant {
  final int amount;
  final bool bankFull;

  const ApGrant(this.amount, {this.bankFull = false});

  static const none = ApGrant(0);
}

class ApRewardService {
  final GameData gameData;

  ApRewardService({required this.gameData});

  int apForCompletion(DifficultyLevel difficulty, bool isHabit) {
    final base = gameData.balance.apPerDifficulty[difficulty.index];
    if (!isHabit) return base;
    return (base * gameData.balance.habitApMultiplier).floor();
  }

  // How much of `character`'s dailyApEarned still counts, given it only
  // tracks a single day and resets whenever that day has passed.
  int currentDailyEarned(Character character) {
    final earnedDate = character.dailyApEarnedDate;
    if (earnedDate == null || !_isToday(earnedDate)) return 0;
    return character.dailyApEarned;
  }

  bool _isToday(DateTime date) {
    final now = Clock.now();
    return date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  // The AP holding cap (vault: Quests/Action Points.md). Applied after the
  // daily cap: `amount` is what the daily cap let through. Each band's
  // efficiency applies only to the part of the gain that lands in it, so a
  // gain that crosses a band is split. Anything past the hard cap is lost
  // (bankFull). AP already held above the hard cap is kept, but nothing
  // more is added.
  ApGrant applyHoldingCap(int held, int amount) => holdingCapGrant(
        held: held,
        amount: amount,
        softCaps: gameData.balance.apHoldingSoftCaps,
        hardCap: gameData.balance.apHoldingHardCap,
      );

  static ApGrant holdingCapGrant({
    required int held,
    required int amount,
    required List<ApHoldingSoftCap> softCaps,
    required int hardCap,
  }) {
    if (amount <= 0) return ApGrant.none;
    if (held >= hardCap) return const ApGrant(0, bankFull: true);

    // Bands of held AP, each with its efficiency: [0, first cap) at 100%,
    // then one band per soft cap, the last ending at the hard cap.
    final bounds = <int>[0, ...softCaps.map((c) => c.above), hardCap];
    final efficiencies = <double>[1.0, ...softCaps.map((c) => c.efficiency)];

    var position = held.toDouble();
    var rawLeft = amount.toDouble();
    for (var i = 0; i < efficiencies.length && rawLeft > 0; i++) {
      final top = bounds[i + 1].clamp(0, hardCap).toDouble();
      if (position >= top) continue;
      final efficiency = efficiencies[i];
      if (efficiency <= 0) break;
      final rawToFill = (top - position) / efficiency;
      if (rawLeft <= rawToFill) {
        position += rawLeft * efficiency;
        rawLeft = 0;
      } else {
        position = top;
        rawLeft -= rawToFill;
      }
    }
    // The epsilon keeps e.g. 12.9999999 from flooring to 12.
    final newHeld = (position + 1e-9).floor();
    return ApGrant(newHeld - held, bankFull: rawLeft > 1e-9);
  }

  // Separate from the in-quest AP holding cap (see Action Points.md) — this
  // governs how much AP can be *earned* per day from Tasks/Habits. Full
  // efficiency up to the soft cap, reduced efficiency between the soft and
  // hard cap, nothing beyond the hard cap. A single reward can straddle the
  // soft-cap boundary, so it's split rather than judged as all-or-nothing.
  int applyDailyCap(int alreadyEarnedToday, int rawAmount) {
    final softCap = gameData.balance.dailyApSoftCap;
    final hardCap = gameData.balance.dailyApHardCap;
    final efficiency = gameData.balance.dailyApSoftCapEfficiency;

    if (alreadyEarnedToday >= hardCap || rawAmount <= 0) return 0;

    final capacityBeforeHardCap = hardCap - alreadyEarnedToday;
    final rawCapped =
        rawAmount > capacityBeforeHardCap ? capacityBeforeHardCap : rawAmount;

    if (alreadyEarnedToday >= softCap) {
      return (rawCapped * efficiency).floor();
    }

    final capacityAtFullEfficiency = softCap - alreadyEarnedToday;
    if (rawCapped <= capacityAtFullEfficiency) {
      return rawCapped;
    }

    final reducedPortion = rawCapped - capacityAtFullEfficiency;
    return capacityAtFullEfficiency + (reducedPortion * efficiency).floor();
  }
}
