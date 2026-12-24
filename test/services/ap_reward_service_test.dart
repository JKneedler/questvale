import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data_models/balance_data.dart';
import 'package:questvale/services/ap_reward_service.dart';

const _softCaps = [
  ApHoldingSoftCap(above: 10, efficiency: 0.75),
  ApHoldingSoftCap(above: 20, efficiency: 0.5),
];

ApGrant _grant(int held, int amount) => ApRewardService.holdingCapGrant(
    held: held, amount: amount, softCaps: _softCaps, hardCap: 30);

void main() {
  group('holdingCapGrant', () {
    test('full value below the first soft cap', () {
      final grant = _grant(2, 6);
      expect(grant.amount, 6);
      expect(grant.bankFull, isFalse);
    });

    test('75% above 10 held', () {
      expect(_grant(10, 4).amount, 3);
    });

    test('50% above 20 held', () {
      expect(_grant(20, 6).amount, 3);
    });

    test('a gain that crosses a soft cap is split', () {
      // 2 AP at full value takes 8 to 10; the other 4 land at 75% = 3.
      expect(_grant(8, 6).amount, 5);
    });

    test('a gain that crosses both soft caps is split across all three', () {
      // 5 at 100% (5 -> 10), 40/3 at 75% (10 -> 20), the last 5/3 at 50%.
      expect(_grant(5, 20).amount, 15);
    });

    test('rounds down what landed', () {
      // 3 at 75% = 2.25.
      expect(_grant(10, 3).amount, 2);
    });

    test('stops at the hard cap and reports the rest lost', () {
      final grant = _grant(28, 10);
      expect(grant.amount, 2);
      expect(grant.bankFull, isTrue);
    });

    test('nothing lands once the bank is full', () {
      final grant = _grant(30, 6);
      expect(grant.amount, 0);
      expect(grant.bankFull, isTrue);
    });

    test('AP held above the hard cap is kept, nothing more is added', () {
      final grant = _grant(34, 6);
      expect(grant.amount, 0);
      expect(grant.bankFull, isTrue);
    });

    test('filling the bank exactly is not reported as lost', () {
      // 20 -> 30 at 50% takes exactly 20 AP.
      final grant = _grant(20, 20);
      expect(grant.amount, 10);
      expect(grant.bankFull, isFalse);
    });

    test('no gain, no grant', () {
      expect(_grant(5, 0).amount, 0);
      expect(_grant(5, 0).bankFull, isFalse);
    });
  });
}
