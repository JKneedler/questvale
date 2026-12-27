import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/helpers/shared_enums.dart';

const _you = 'char';
final _t0 = DateTime(2026, 12, 27, 8);
var _nextId = 1;

CombatEvent _e(
  CombatEventKind kind, {
  int minutes = 0,
  CombatEventCause? cause,
  String? actor,
  String? target,
  int amount = 0,
  int absorbed = 0,
  DamageType? type,
  int flags = 0,
  int? detail,
}) =>
    CombatEvent(
      id: _nextId++,
      characterId: _you,
      at: _t0.add(Duration(minutes: minutes)),
      kind: kind,
      cause: cause,
      actorId: actor,
      targetId: target,
      amount: amount,
      absorbed: absorbed,
      damageType: type?.index,
      flags: flags,
      detail: detail,
    );

String _name(String id) =>
    {'rat': 'Field Rat', 'slime': 'Bog Slime', _you: 'You'}[id] ?? 'Enemy';

void main() {
  test('nothing away: no recap', () {
    expect(AwayRecap.build(const [], characterId: _you, nameOf: _name), isNull);
  });

  test('totals what you took, by attacker, ticks, blocks and absorbs', () {
    final recap = AwayRecap.build([
      _e(CombatEventKind.damage,
          cause: CombatEventCause.enemyAttack,
          actor: 'rat',
          target: _you,
          amount: 10,
          type: DamageType.physical),
      _e(CombatEventKind.damage,
          minutes: 120,
          cause: CombatEventCause.enemyAttack,
          actor: 'rat',
          target: _you,
          amount: 12,
          absorbed: 5,
          type: DamageType.physical),
      _e(CombatEventKind.damage,
          minutes: 130,
          cause: CombatEventCause.enemyAttack,
          actor: 'slime',
          target: _you,
          flags: CombatEventFlag.blocked,
          type: DamageType.poison),
      for (var i = 0; i < 3; i++)
        _e(CombatEventKind.damage,
            minutes: 140 + i * 30,
            cause: CombatEventCause.tick,
            target: _you,
            amount: 2,
            type: DamageType.poison,
            detail: StatusEffectType.poison.index),
      _e(CombatEventKind.miss, minutes: 200, actor: 'slime', target: _you),
    ], characterId: _you, nameOf: _name)!;

    expect(recap.took, 28);
    expect(recap.tookLines, [
      'Field Rat ×2 · Physical 22',
      'Poison ×3 · 6',
      '1 blocked',
      '1 missed',
      'Shield absorbed 5',
    ]);
    expect(recap.to.difference(recap.from), const Duration(minutes: 200));
    expect(recap.eventIds.length, 7);
  });

  test('splits what you dealt by source and names kills', () {
    final recap = AwayRecap.build([
      _e(CombatEventKind.damage,
          cause: CombatEventCause.tick,
          target: 'rat',
          amount: 8,
          detail: StatusEffectType.burn.index),
      _e(CombatEventKind.damage,
          cause: CombatEventCause.tick,
          target: 'rat',
          amount: 8,
          detail: StatusEffectType.burn.index,
          flags: CombatEventFlag.killed),
      _e(CombatEventKind.damage,
          cause: CombatEventCause.retaliation,
          actor: _you,
          target: 'slime',
          amount: 15),
    ], characterId: _you, nameOf: _name)!;

    expect(recap.dealt, 31);
    expect(recap.dealtLines,
        ['Burn ticks 16', 'Retaliation 15', 'Killed Field Rat']);
  });

  test('lists changes: resources, heals, statuses, hiding bookkeeping', () {
    final recap = AwayRecap.build([
      _e(CombatEventKind.resource,
          amount: 25, detail: CombatResource.rage.index),
      _e(CombatEventKind.resource,
          amount: 15, detail: CombatResource.rage.index),
      _e(CombatEventKind.heal,
          cause: CombatEventCause.lifesteal, target: _you, amount: 6),
      _e(CombatEventKind.statusEnded,
          target: _you, detail: StatusEffectType.warCry.index),
      _e(CombatEventKind.markerGained,
          target: 'rat', detail: CombatMarkerType.open.index, amount: 1),
      _e(CombatEventKind.markerGained,
          target: 'rat', detail: CombatMarkerType.sprung.index, amount: 1),
    ], characterId: _you, nameOf: _name)!;

    expect(recap.changes, [
      '+6 health',
      '+40 Rage',
      'War Cry ended',
      'Field Rat: Open',
    ]);
  });

  group('cause of death', () {
    test('names the attacker and the hit', () {
      final events = [
        _e(CombatEventKind.damage,
            cause: CombatEventCause.enemyAttack,
            actor: 'rat',
            target: _you,
            amount: 5,
            type: DamageType.physical),
        _e(CombatEventKind.damage,
            cause: CombatEventCause.enemyAttack,
            actor: 'slime',
            target: _you,
            amount: 34,
            type: DamageType.fire,
            flags: CombatEventFlag.killed),
      ];
      expect(causeOfDeath(events, characterId: _you, nameOf: _name),
          'Killed by Bog Slime · Fire 34');
    });

    test('names a tick', () {
      final events = [
        _e(CombatEventKind.damage,
            cause: CombatEventCause.tick,
            target: _you,
            amount: 6,
            detail: StatusEffectType.burn.index,
            flags: CombatEventFlag.killed),
      ];
      expect(causeOfDeath(events, characterId: _you, nameOf: _name),
          'Killed by Burn · 6');
    });

    test('null when nothing recorded killed you', () {
      expect(causeOfDeath(const [], characterId: _you, nameOf: _name), isNull);
    });
  });
}
