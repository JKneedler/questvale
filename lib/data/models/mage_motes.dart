import 'package:equatable/equatable.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Mage's resource, per the vault's Mage skill tree Mote system design.
// Separate from Character for the same reason CharacterStats is — a
// class-specific resource shouldn't bloat the core RPG-identity model or
// its migrations, and other classes (Warrior's Rage, Rogue's Focus) will
// each get their own analogous table rather than sharing this one, since
// their shapes don't actually overlap (a flat pool vs. a capped bag of two
// typed counters).
class MageMotes extends Equatable {
  static const mageMotesTableName = 'MageMotes';

  static const characterIdColumnName = 'characterId';
  static const fireMotesColumnName = 'fireMotes';
  static const iceMotesColumnName = 'iceMotes';
  // MoteElement index of the most recently banked mote, or NULL (v26).
  static const lastBankedColumnName = 'lastBanked';

  static const createTableSQL = '''
    CREATE TABLE $mageMotesTableName(
      $characterIdColumnName VARCHAR PRIMARY KEY,
      $fireMotesColumnName INTEGER NOT NULL DEFAULT 0,
      $iceMotesColumnName INTEGER NOT NULL DEFAULT 0,
      $lastBankedColumnName INTEGER
    );
  ''';

  final String characterId;
  final int fireMotes;
  final int iceMotes;
  // The element of the most recently banked mote (Attuned Bolt reads it);
  // null on an empty, fresh bank. Spending doesn't change it; a fizzled
  // mote wasn't banked, so it doesn't either.
  final MoteElement? lastBanked;

  const MageMotes({
    required this.characterId,
    this.fireMotes = 0,
    this.iceMotes = 0,
    this.lastBanked,
  });

  int get totalMotes => fireMotes + iceMotes;

  // The bank's cap grows with the skill tiers unlocked (vault: Mage skill
  // tree, decided 2026-12-25): 3 at Tier 1, then +1 at each tier's level
  // (20, 40, 60, 80), so 7 from level 80. Artifacts (+1) come later.
  static int capForLevel(int level) =>
      MOTE_CAP_BASE + (level.clamp(1, 80) ~/ 20);

  // The most a bank can ever show, for laying out the pips.
  static const maxCap = MOTE_CAP_BASE + 4;

  // Whether the bank meets a hard require-gate.
  bool meets(int fireNeeded, int iceNeeded) =>
      fireMotes >= fireNeeded && iceMotes >= iceNeeded;

  int countOf(MoteElement element) {
    switch (element) {
      case MoteElement.fire:
        return fireMotes;
      case MoteElement.ice:
        return iceMotes;
    }
  }

  // Generates 1 mote of [element], deterministic per the design (no RNG).
  // At [cap] (see capForLevel) this is a silent no-op — the mote fizzles
  // rather than erroring or auto-consuming something to make room.
  MageMotes generate(MoteElement element, {required int cap}) {
    if (totalMotes >= cap) return this;
    switch (element) {
      case MoteElement.fire:
        return copyWith(fireMotes: fireMotes + 1, lastBanked: element);
      case MoteElement.ice:
        return copyWith(iceMotes: iceMotes + 1, lastBanked: element);
    }
  }

  // Spends every currently-banked mote of [element]. Returns the new state
  // plus how many were consumed, so the calling skill can scale its effect
  // by that count — 0 consumed (state unchanged) is a valid, normal result
  // when the bank is already empty for that element.
  MoteConsumptionResult consumeAll(MoteElement element) {
    final consumed = countOf(element);
    if (consumed == 0) return MoteConsumptionResult(motes: this, consumed: 0);
    switch (element) {
      case MoteElement.fire:
        return MoteConsumptionResult(
            motes: copyWith(fireMotes: 0), consumed: consumed);
      case MoteElement.ice:
        return MoteConsumptionResult(
            motes: copyWith(iceMotes: 0), consumed: consumed);
    }
  }

  // Spends [count] motes of [element] (at most what's banked).
  MoteConsumptionResult consume(MoteElement element, int count) {
    final consumed = count.clamp(0, countOf(element)).toInt();
    switch (element) {
      case MoteElement.fire:
        return MoteConsumptionResult(
            motes: copyWith(fireMotes: fireMotes - consumed),
            consumed: consumed);
      case MoteElement.ice:
        return MoteConsumptionResult(
            motes: copyWith(iceMotes: iceMotes - consumed), consumed: consumed);
    }
  }

  Map<String, Object?> toMap() {
    return {
      characterIdColumnName: characterId,
      fireMotesColumnName: fireMotes,
      iceMotesColumnName: iceMotes,
      lastBankedColumnName: lastBanked?.index,
    };
  }

  MageMotes copyWith({
    int? fireMotes,
    int? iceMotes,
    MoteElement? lastBanked,
  }) {
    return MageMotes(
      characterId: characterId,
      fireMotes: fireMotes ?? this.fireMotes,
      iceMotes: iceMotes ?? this.iceMotes,
      lastBanked: lastBanked ?? this.lastBanked,
    );
  }

  @override
  List<Object?> get props => [characterId, fireMotes, iceMotes, lastBanked];

  @override
  String toString() =>
      'MageMotes(characterId: $characterId, fireMotes: $fireMotes, iceMotes: $iceMotes, lastBanked: $lastBanked)';
}

class MoteConsumptionResult {
  final MageMotes motes;
  final int consumed;

  const MoteConsumptionResult({required this.motes, required this.consumed});
}
