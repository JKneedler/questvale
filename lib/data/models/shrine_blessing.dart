// A Shrine's blessings (vault: Quests/Overview, "Shrine Room"; decided
// 2026-12-28, C6). A shrine offers two at random and the player picks one;
// it lasts their next [fights] fights (counted down as each is won, so it
// never runs out while they're away) and ends with the quest. Held as a
// CombatMarkerType.blessing marker on the player: refId = the blessing's
// name, stacks = fights left. Saved by name, so the order here is free.
enum ShrineBlessing {
  // +20% damage, in the +% damage pool.
  might('Might', '+20% damage'),
  // +15% damage reduction on enemy hits, in the step-0 pool (under its cap).
  warding('Warding', '+15% damage reduction'),
  // +20% cooldown reduction (under the 50% cap).
  haste('Haste', '+20% cooldown reduction'),
  // +25% gold and exp from fights.
  fortune('Fortune', '+25% gold and exp from fights');

  final String label;
  final String effect;

  const ShrineBlessing(this.label, this.effect);

  static const int fights = 3;

  static const double mightDamage = 0.20;
  static const double wardingReduction = 0.15;
  static const double hasteCooldownReduction = 0.20;
  static const double fortuneGain = 0.25;

  static ShrineBlessing? byName(String? name) {
    for (final blessing in values) {
      if (blessing.name == name) return blessing;
    }
    return null;
  }

  // The two blessings a shrine offers, fixed by its encounter id, so
  // reopening the room shows the same two (no re-rolling by closing the
  // app). A small string hash of our own: String.hashCode isn't promised
  // to be stable between runs.
  static List<ShrineBlessing> offerFor(String encounterId) {
    var hash = 17;
    for (final unit in encounterId.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final first = hash % values.length;
    final second = (first + 1 + (hash ~/ values.length) % (values.length - 1)) %
        values.length;
    return [values[first], values[second]];
  }
}
