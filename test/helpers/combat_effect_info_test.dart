import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/cubits/world_tab/questing/combat/player_effects.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/helpers/combat_effect_info.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';

StatusEffectInstance _status(StatusEffectType type,
        {int stacks = 1, double magnitude = 0}) =>
    StatusEffectInstance(
        ownerId: 'c', effectType: type, stacks: stacks, magnitude: magnitude);

void main() {
  group('every status and marker can be explained', () {
    test('each status has a name and a description', () {
      for (final type in StatusEffectType.values) {
        expect(type.label, isNotEmpty, reason: '$type has no label');
        expect(statusDescription(type), isNotEmpty,
            reason: '$type has no description');
      }
    });

    test('each marker has a name and a description', () {
      for (final type in CombatMarkerType.values) {
        expect(type.label, isNotEmpty, reason: '$type has no label');
        expect(markerDescription(type), isNotEmpty,
            reason: '$type has no description');
      }
    });

    test('class buffs take their class colour', () {
      expect(
          statusSwatchColor(StatusEffectType.warCry), isNot(arcaneSwatchColor));
      expect(statusSwatchColor(StatusEffectType.shadowstep),
          isNot(arcaneSwatchColor));
      expect(statusSwatchColor(StatusEffectType.ascendance), arcaneSwatchColor);
      expect(statusSwatchColor(StatusEffectType.burn),
          StatusEffectType.burn.color);
    });

    test('bookkeeping markers have no swatch', () {
      expect(markerSwatchColor(CombatMarkerType.sprung), isNull);
      expect(markerSwatchColor(CombatMarkerType.open), isNotNull);
    });
  });

  test('a trick on the Rogue waits for the first attacker', () {
    for (final trick in RogueTrick.values) {
      final text = playerRiggedDescription(CombatMarker(
          ownerId: 'c',
          markerType: CombatMarkerType.rigged,
          stacks: trick.code));
      expect(text, startsWith('The first enemy to attack you'));
      expect(text, isNot(contains('its next attack')));
    }
  });

  group('player status labels', () {
    test('Shadowstep says which of its parts are left', () {
      expect(
          playerStatusLabel(
              _status(StatusEffectType.shadowstep, stacks: 2, magnitude: 0.25)),
          'Shadowstep: next hit −50%, +25% crit');
      expect(
          playerStatusLabel(
              _status(StatusEffectType.shadowstep, stacks: 1, magnitude: 0.25)),
          'Shadowstep: +25% crit');
    });

    test('Vanish says soften or miss', () {
      expect(playerStatusLabel(_status(StatusEffectType.vanish, stacks: 2)),
          'Vanish: next attack misses');
      expect(
          playerStatusLabel(
              _status(StatusEffectType.vanish, stacks: 1, magnitude: 0.5)),
          'Vanish: next hit −50%');
    });

    test('Cadence counts to 3; a Shield shows its size', () {
      expect(playerStatusLabel(_status(StatusEffectType.cadence, stacks: 2)),
          'Cadence 2/3');
      expect(playerStatusLabel(_status(StatusEffectType.shield, magnitude: 30)),
          'Shield 30');
    });

    test('enemy statuses on the player are told apart from buffs', () {
      expect(isEnemyStatusOnPlayer(StatusEffectType.burn), isTrue);
      expect(isEnemyStatusOnPlayer(StatusEffectType.weaknessFire), isTrue);
      expect(isEnemyStatusOnPlayer(StatusEffectType.warCry), isFalse);
    });
  });

  test('a DoT ends when its tick timer runs out; a buff at its expiry', () {
    final start = DateTime(2026, 12, 27, 10);
    final next = DateTime(2026, 12, 27, 10, 30);
    expect(
        statusEndFrom(
            nextTriggerAt: next,
            ticks: true,
            segmentStartedAt: start,
            remainingWorkMs: const Duration(hours: 3).inMilliseconds),
        DateTime(2026, 12, 27, 13));
    expect(
        statusEndFrom(
            nextTriggerAt: next,
            ticks: false,
            segmentStartedAt: start,
            remainingWorkMs: 0),
        next);
  });

  test('active passives list only what applies now', () {
    final stats = PlayerStatModifierStats.fromStatModifiers(const [],
        passiveModifiers: const [
          PassiveStatModifier(
              type: StatModifierType.lowHealthDamage, value: 0.2)
        ]);
    final now = DateTime(2026, 12, 27);
    expect(
        activePassives(
                stats: stats, currentHealth: 90, maxHealth: 100, now: now)
            .map((p) => p.label),
        isEmpty);
    expect(
        activePassives(
                stats: stats, currentHealth: 40, maxHealth: 100, now: now)
            .map((p) => p.label),
        ['Low health +20%']);
  });

  group('Shield on the health bar', () {
    test('sits after current health', () {
      final s = ShieldSegment.of(health: 50, shield: 20, maxHealth: 100)!;
      expect(s.start, closeTo(0.5, 1e-9));
      expect(s.end, closeTo(0.7, 1e-9));
    });

    test('runs in from the right end when it would overflow', () {
      final s = ShieldSegment.of(health: 90, shield: 30, maxHealth: 100)!;
      expect(s.start, closeTo(0.7, 1e-9));
      expect(s.end, closeTo(1.0, 1e-9));
    });

    test('none without a Shield; the text adds it', () {
      expect(ShieldSegment.of(health: 90, shield: 0, maxHealth: 100), isNull);
      expect(healthWithShield('82', 30), '82 +30');
      expect(healthWithShield('82', 0), '82');
      expect(shieldIn([_status(StatusEffectType.shield, magnitude: 12)]), 12);
    });
  });
}
