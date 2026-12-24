// One band of the AP holding cap: every AP gained while holding more than
// `above` lands at `efficiency` (vault: Quests/Action Points.md).
class ApHoldingSoftCap {
  final int above;
  final double efficiency;

  const ApHoldingSoftCap({required this.above, required this.efficiency});
}

class BalanceData {
  // Indexed by DifficultyLevel.index (trivial, easy, medium, hard).
  final List<int> apPerDifficulty;
  final double habitApMultiplier;
  final int dailyApSoftCap;
  final double dailyApSoftCapEfficiency;
  final int dailyApHardCap;
  // Sorted by `above`, lowest first.
  final List<ApHoldingSoftCap> apHoldingSoftCaps;
  final int apHoldingHardCap;

  BalanceData({
    required this.apPerDifficulty,
    required this.habitApMultiplier,
    required this.dailyApSoftCap,
    required this.dailyApSoftCapEfficiency,
    required this.dailyApHardCap,
    this.apHoldingSoftCaps = const [],
    this.apHoldingHardCap = 30,
  });
}
