import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/combat/enemy_sheet.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/status_effect_service.dart';

// B10's charged / spent property, markers, and Freeze's lockdown limits
// (vault: Status Effects).

void main() {
  group('charged / spent', () {
    test('Burn, Slow and Freeze carry charges; nothing else does', () {
      expect(StatusEffectType.burn.chargeable, isTrue);
      expect(StatusEffectType.slow.chargeable, isTrue);
      expect(StatusEffectType.freeze.chargeable, isTrue);
      expect(StatusEffectType.poison.chargeable, isFalse);
      expect(StatusEffectType.shield.chargeable, isFalse);
    });

    test('one charge per application; reapplying recharges a spent status', () {
      expect(
          StatusEffectService.rechargedCharges(StatusEffectType.burn,
              existing: 0, applied: 1),
          1);
      // Twin Brand gives two.
      expect(
          StatusEffectService.rechargedCharges(StatusEffectType.burn,
              existing: 0, applied: 2),
          2);
      // A plain reapply never takes a Twin Brand charge away.
      expect(
          StatusEffectService.rechargedCharges(StatusEffectType.burn,
              existing: 2, applied: 1),
          2);
      expect(
          StatusEffectService.rechargedCharges(StatusEffectType.poison,
              existing: 0, applied: 1),
          0);
    });

    test('a spent status keeps working: only its charge count changes', () {
      const burn = StatusEffectInstance(
          ownerId: 'e',
          effectType: StatusEffectType.burn,
          stacks: 4,
          magnitude: 3,
          charges: 1);
      final spent = burn.copyWith(charges: 0);
      expect(burn.isCharged, isTrue);
      expect(spent.isCharged, isFalse);
      expect(spent.stacks, 4);
      expect(spent.magnitude, 3);
    });

    test('charges are saved with the status', () {
      const slow = StatusEffectInstance(
          ownerId: 'e',
          effectType: StatusEffectType.slow,
          stacks: 1,
          magnitude: 0.5,
          charges: 1);
      expect(slow.toMap()[StatusEffectInstance.chargesColumnName], 1);
    });
  });

  group('Freeze lockdown', () {
    final start = DateTime(2026, 12, 27, 8);

    test('a fresh Freeze lasts its duration', () {
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: start,
              now: start,
              currentRemainingMs: 0,
              addMs: const Duration(hours: 4).inMilliseconds),
          const Duration(hours: 4).inMilliseconds);
    });

    test('extensions add, but never past 12h from the first application', () {
      // 4h in, 4h left, +6h → 10h left would end at 14h; capped to 8h left.
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: start,
              now: start.add(const Duration(hours: 4)),
              currentRemainingMs: const Duration(hours: 4).inMilliseconds,
              addMs: const Duration(hours: 6).inMilliseconds),
          const Duration(hours: 8).inMilliseconds);
      // At the cap, extra time is lost.
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: start,
              now: start.add(const Duration(hours: 12)),
              currentRemainingMs: 0,
              addMs: const Duration(hours: 2).inMilliseconds),
          0);
    });

    test('a long Status Duration Freeze is still bounded by the cap', () {
      final scaled = StatusEffectService.scaledDuration(
          const Duration(hours: 10), StatusEffectType.freeze, 1.5);
      expect(
          StatusEffectService.freezeRemainingMs(
              firstAppliedAt: start,
              now: start,
              currentRemainingMs: 0,
              addMs: scaled.inMilliseconds),
          StatusEffectService.freezeTotalCap.inMilliseconds);
    });

    test('Freeze halts the timer and overrides Slow', () {
      expect(StatusEffectService.strongestRate(frozen: true, slowed: true), 0);
    });
  });

  group('markers', () {
    test('Staggered and Thawed end when their holder attacks', () {
      expect(CombatMarkerType.staggered.clearedByOwnAttack, isTrue);
      expect(CombatMarkerType.thawed.clearedByOwnAttack, isTrue);
      expect(CombatMarkerType.open.clearedByOwnAttack, isFalse);
      expect(CombatMarkerType.rigged.clearedByOwnAttack, isFalse);
      expect(CombatMarkerType.dormantToxin.clearedByOwnAttack, isFalse);
    });

    test('Open and Rigged work on the charged idea', () {
      expect(CombatMarkerType.open.isChargeLike, isTrue);
      expect(CombatMarkerType.rigged.isChargeLike, isTrue);
      expect(CombatMarkerType.thawed.isChargeLike, isFalse);
    });

    test('stacks add up to a cap: Dormant Toxin ripens to 8', () {
      expect(CombatMarkerType.dormantToxin.maxStacks, 8);
      // Open holds up to 3 (Ironclad Opening, Master of the Field).
      expect(CombatMarkerType.open.maxStacks, 3);
      expect(
          StatusEffectService.addedMarkerStacks(
              existing: 7, add: 3, maxStacks: 8),
          8);
      // Open at Warrior Tier 5 passes its own cap (2–3).
      expect(
          StatusEffectService.addedMarkerStacks(
              existing: 1, add: 1, maxStacks: 3),
          2);
    });

    test('markers save and load by type index', () {
      const marker = CombatMarker(
          ownerId: 'e', markerType: CombatMarkerType.thawed, stacks: 1);
      expect(CombatMarker.fromMap(marker.toMap()), marker);
      expect(CombatMarkerType.open.index, 0);
      expect(CombatMarkerType.dormantToxin.index, 4);
    });

    test('chip labels', () {
      expect(
          markerChipLabel(const CombatMarker(
              ownerId: 'e', markerType: CombatMarkerType.open, stacks: 2)),
          'Open x2');
      expect(
          markerChipLabel(const CombatMarker(
              ownerId: 'e', markerType: CombatMarkerType.thawed)),
          'Thawed');
    });
  });
}
