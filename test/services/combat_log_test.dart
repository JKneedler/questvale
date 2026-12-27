import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_log.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/helpers/shared_enums.dart';

const _you = 'char';

String _line(CombatEvent e) => combatLogLine(e,
    characterId: _you,
    nameOf: (id) =>
        {'rat': 'Field Rat', 'slime': 'Bog Slime', _you: 'You'}[id]!,
    skillName: (id) => {'firebolt': 'Firebolt', 'mirror': 'Mirror'}[id]!);

CombatEvent _e(CombatEventKind kind,
        {CombatEventCause? cause,
        String? actor,
        String? target,
        String? skill,
        int amount = 0,
        int absorbed = 0,
        DamageType? type,
        int flags = 0,
        int? detail}) =>
    CombatEvent(
        characterId: _you,
        at: DateTime(2026, 12, 27, 9),
        kind: kind,
        cause: cause,
        actorId: actor,
        targetId: target,
        skillId: skill,
        amount: amount,
        absorbed: absorbed,
        damageType: type?.index,
        flags: flags,
        detail: detail);

void main() {
  test('only developer mode sees the log while it is a playtest tool', () {
    expect(combatLogForEveryone, isFalse);
    expect(combatLogVisible(developerMode: false), isFalse);
    expect(combatLogVisible(developerMode: true), isTrue);
  });

  test('cast hits name the skill, crits, kills and executes', () {
    expect(
        _line(_e(CombatEventKind.damage,
            cause: CombatEventCause.cast,
            actor: _you,
            target: 'rat',
            skill: 'firebolt',
            amount: 52,
            type: DamageType.fire,
            flags: CombatEventFlag.crit | CombatEventFlag.killed)),
        'Firebolt hit Field Rat · Fire 52 · crit · killed');
  });

  test('hits on you, blocks, misses, ticks and absorbs', () {
    expect(
        _line(_e(CombatEventKind.damage,
            cause: CombatEventCause.enemyAttack,
            actor: 'rat',
            target: _you,
            amount: 7,
            absorbed: 5,
            type: DamageType.physical)),
        'Field Rat hit you · Physical 7 · 5 absorbed');
    expect(
        _line(_e(CombatEventKind.damage,
            cause: CombatEventCause.enemyAttack,
            actor: 'rat',
            target: _you,
            flags: CombatEventFlag.blocked)),
        'You blocked Field Rat');
    expect(_line(_e(CombatEventKind.miss, actor: 'slime', target: _you)),
        'Bog Slime missed you');
    expect(
        _line(_e(CombatEventKind.damage,
            cause: CombatEventCause.tick,
            target: 'rat',
            amount: 4,
            type: DamageType.fire,
            detail: StatusEffectType.burn.index)),
        'Burn ticked on Field Rat · Fire 4');
  });

  test('redirects, resources, statuses, markers and tricks', () {
    expect(
        _line(_e(CombatEventKind.damage,
            cause: CombatEventCause.redirect,
            actor: 'rat',
            target: 'slime',
            amount: 9,
            type: DamageType.physical)),
        "Field Rat's attack turned onto Bog Slime · Physical 9");
    expect(
        _line(_e(CombatEventKind.resource,
            amount: -40, detail: CombatResource.shadow.index)),
        '−40 Shadow');
    expect(
        _line(_e(CombatEventKind.statusGained,
            target: 'rat', amount: 3, detail: StatusEffectType.poison.index)),
        'Field Rat gained Poison ×3');
    expect(
        _line(_e(CombatEventKind.statusEnded,
            target: _you, detail: StatusEffectType.warCry.index)),
        'War Cry ended on you');
    expect(
        _line(_e(CombatEventKind.markerGained,
            target: 'rat', amount: 1, detail: CombatMarkerType.open.index)),
        'Field Rat: Open');
    expect(
        _line(_e(CombatEventKind.trickSprung,
            actor: 'rat', target: 'rat', detail: RogueTrick.tripwire.code)),
        'Tripwire sprung on Field Rat');
  });
}
