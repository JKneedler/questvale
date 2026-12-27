import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/cubits/world_tab/questing/combat/floating_numbers.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Which floating number each combat event shows (vault: Combat Feedback,
// "Floating Numbers").
void main() {
  final at = DateTime(2026, 12, 27, 12);
  CombatEvent event(CombatEventKind kind,
          {CombatEventCause? cause,
          String? targetId = 'e1',
          int amount = 0,
          int absorbed = 0,
          DamageType? type,
          int flags = 0,
          int? detail}) =>
      CombatEvent(
          characterId: 'me',
          at: at,
          kind: kind,
          cause: cause,
          targetId: targetId,
          amount: amount,
          absorbed: absorbed,
          damageType: type?.index,
          flags: flags,
          detail: detail);
  FloatingNumber? number(CombatEvent e) => floatingNumberFor(e, 'me');

  test('a hit: its amount at body size, in its type colour, on the enemy', () {
    final n = number(event(CombatEventKind.damage,
        cause: CombatEventCause.cast, amount: 34, type: DamageType.fire))!;
    expect(n.anchor, 'e1');
    expect(n.text, '34');
    expect(n.size, FloatingSize.body);
    expect(n.color, DamageType.fire.color);
    expect(n.extra, isNull);
  });

  test('a crit is "52!" at title size; a killing hit is title size', () {
    final crit = number(event(CombatEventKind.damage,
        amount: 52, type: DamageType.ice, flags: CombatEventFlag.crit))!;
    expect(crit.text, '52!');
    expect(crit.size, FloatingSize.title);
    final kill = number(event(CombatEventKind.damage,
        amount: 9, type: DamageType.ice, flags: CombatEventFlag.killed))!;
    expect(kill.text, '9');
    expect(kill.size, FloatingSize.title);
  });

  test('a tick is small', () {
    final n = number(event(CombatEventKind.damage,
        cause: CombatEventCause.tick, amount: 6, type: DamageType.poison))!;
    expect(n.size, FloatingSize.small);
    expect(n.color, DamageType.poison.color);
  });

  test('a hit on the player rises over the player, with the shield part', () {
    final n = number(event(CombatEventKind.damage,
        cause: CombatEventCause.enemyAttack,
        targetId: 'me',
        amount: 20,
        absorbed: 12,
        type: DamageType.physical))!;
    expect(n.anchor, playerAnchor);
    expect(n.extra, '(12)');
    expect(n.extraColor, shieldColor);
  });

  test('wholly absorbed, blocked, missed, executed', () {
    expect(
        number(event(CombatEventKind.damage, targetId: 'me', absorbed: 8))!
            .text,
        '(8)');
    expect(
        number(event(CombatEventKind.damage,
                targetId: 'me', flags: CombatEventFlag.blocked))!
            .text,
        'Blocked');
    expect(number(event(CombatEventKind.miss, targetId: 'me'))!.anchor,
        playerAnchor);
    expect(
        number(event(CombatEventKind.damage,
                amount: 40,
                flags: CombatEventFlag.executed | CombatEventFlag.killed))!
            .text,
        'Execute');
    expect(number(event(CombatEventKind.damage)), isNull);
  });

  test('heals are green; resource gains pop, spends do not', () {
    final heal =
        number(event(CombatEventKind.heal, targetId: 'me', amount: 12))!;
    expect(heal.text, '+12');
    expect(heal.color, healColor);
    final shadow = number(event(CombatEventKind.resource,
        targetId: 'me', amount: 25, detail: CombatResource.shadow.index))!;
    expect(shadow.text, '+25 Shadow');
    expect(shadow.color, SHADOW_COLOR);
    expect(
        number(event(CombatEventKind.resource,
            amount: -40, detail: CombatResource.rage.index)),
        isNull);
  });

  test('statuses and markers show no number', () {
    expect(
        number(event(CombatEventKind.statusGained,
            detail: StatusEffectType.burn.index)),
        isNull);
  });

  test('only recent events are live', () {
    final e = event(CombatEventKind.heal, amount: 1);
    expect(isLiveEvent(e, at.add(const Duration(seconds: 5))), isTrue);
    expect(isLiveEvent(e, at.add(const Duration(minutes: 5))), isFalse);
  });
}
