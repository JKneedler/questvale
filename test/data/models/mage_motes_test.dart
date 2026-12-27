import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/helpers/shared_enums.dart';

void main() {
  const characterId = 'character-1';

  group('generate', () {
    test('adds 1 mote of the given element', () {
      const motes = MageMotes(characterId: characterId);
      final result = motes.generate(MoteElement.fire, cap: 3);
      expect(result.fireMotes, 1);
      expect(result.iceMotes, 0);
    });

    test('fire and ice generation track independently', () {
      const motes = MageMotes(characterId: characterId);
      final result = motes
          .generate(MoteElement.fire, cap: 3)
          .generate(MoteElement.ice, cap: 3);
      expect(result.fireMotes, 1);
      expect(result.iceMotes, 1);
    });

    test('is a silent no-op once the shared cap is reached', () {
      var motes = const MageMotes(characterId: characterId);
      for (int i = 0; i < 3; i++) {
        motes = motes.generate(MoteElement.fire, cap: 3);
      }
      expect(motes.totalMotes, 3);

      final overflowed = motes.generate(MoteElement.ice, cap: 3);
      // The generated mote fizzles: no error, no auto-consumption of
      // existing motes to make room, state simply unchanged.
      expect(overflowed, motes);
      expect(overflowed.totalMotes, 3);
    });

    test('cap is shared across elements, not per-element', () {
      var motes = const MageMotes(characterId: characterId);
      motes = motes
          .generate(MoteElement.fire, cap: 3)
          .generate(MoteElement.fire, cap: 3);
      // 2 fire + would-be 2 ice exceeds the shared cap of 3.
      motes = motes
          .generate(MoteElement.ice, cap: 3)
          .generate(MoteElement.ice, cap: 3);
      expect(motes.totalMotes, 3);
      expect(motes.fireMotes, 2);
      expect(motes.iceMotes, 1);
    });
  });

  group('cap grows with the tiers unlocked (3/4/5/6/7 at 1/20/40/60/80)', () {
    test('steps at each tier level', () {
      expect(MageMotes.capForLevel(1), 3);
      expect(MageMotes.capForLevel(19), 3);
      expect(MageMotes.capForLevel(20), 4);
      expect(MageMotes.capForLevel(39), 4);
      expect(MageMotes.capForLevel(40), 5);
      expect(MageMotes.capForLevel(60), 6);
      expect(MageMotes.capForLevel(80), 7);
      expect(MageMotes.capForLevel(120), 7);
      expect(MageMotes.maxCap, 7);
    });

    test('a bigger cap banks more before fizzling', () {
      var motes = const MageMotes(characterId: characterId);
      for (int i = 0; i < 10; i++) {
        motes = motes.generate(MoteElement.fire, cap: 7);
      }
      expect(motes.totalMotes, 7);
    });
  });

  group('consume', () {
    test('spends up to what is banked', () {
      const motes = MageMotes(characterId: characterId, fireMotes: 2);
      expect(motes.consume(MoteElement.fire, 1).motes.fireMotes, 1);
      final all = motes.consume(MoteElement.fire, 5);
      expect(all.consumed, 2);
      expect(all.motes.fireMotes, 0);
    });
  });

  group('consumeAll', () {
    test('zeroes out the element and reports how many were consumed', () {
      const motes = MageMotes(characterId: characterId, fireMotes: 2);
      final result = motes.consumeAll(MoteElement.fire);
      expect(result.consumed, 2);
      expect(result.motes.fireMotes, 0);
    });

    test('consuming one element leaves the other untouched', () {
      const motes =
          MageMotes(characterId: characterId, fireMotes: 2, iceMotes: 1);
      final result = motes.consumeAll(MoteElement.fire);
      expect(result.motes.iceMotes, 1);
    });

    test('consuming an empty element is a valid 0-consumed no-op', () {
      const motes = MageMotes(characterId: characterId, iceMotes: 1);
      final result = motes.consumeAll(MoteElement.fire);
      expect(result.consumed, 0);
      expect(result.motes, motes);
    });
  });

  test('banked motes carry no derived value beyond the raw counts', () {
    // i.e. there's no idle/passive multiplier baked into the model itself —
    // totalMotes is a plain sum, nothing more.
    const motes =
        MageMotes(characterId: characterId, fireMotes: 1, iceMotes: 1);
    expect(motes.totalMotes, 2);
  });
}
