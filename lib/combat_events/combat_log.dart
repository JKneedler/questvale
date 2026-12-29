// The combat log (vault: Combat Feedback, "Combat Events"): every event in
// this fight as a plain line, newest first. It's a playtest tool: shown in
// developer mode only, unless [combatLogForEveryone] is flipped. Removing
// it means deleting this file, combat_log_sheet.dart and the "Log" button;
// the events stay for the floating numbers and the recap.
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Opens the log to every player, not just developer mode.
const combatLogForEveryone = false;

bool combatLogVisible({required bool developerMode}) =>
    combatLogForEveryone || developerMode;

// One event as a line of the log. Pure. [nameOf] names a participant
// ("You" for the player); [skillName] names a skill by id.
String combatLogLine(
  CombatEvent e, {
  required String characterId,
  required String Function(String id) nameOf,
  required String Function(String skillId) skillName,
}) {
  String name(String? id) => id == null ? 'Someone' : nameOf(id);
  final onYou = e.targetId == characterId;
  final skill = e.skillId == null ? null : skillName(e.skillId!);
  switch (e.kind) {
    case CombatEventKind.damage:
      return _damageLine(e,
          onYou: onYou, name: name, skill: skill, characterId: characterId);
    case CombatEventKind.heal:
      final from = e.cause == CombatEventCause.lifesteal
          ? 'lifesteal'
          : e.cause == CombatEventCause.lastStand
              ? 'last stand'
              : e.cause == CombatEventCause.flask
                  ? 'Health Flask'
                  : skill ?? 'heal';
      // An enemy healing its side (C6).
      if (!onYou) return '${name(e.targetId)} +${e.amount} health';
      return '+${e.amount} health ($from)';
    case CombatEventKind.miss:
      return '${name(e.actorId)} missed you';
    case CombatEventKind.resource:
      final sign = e.amount >= 0 ? '+' : '−';
      final what = _resourceName(e.detail);
      return '$sign${e.amount.abs()} $what${skill == null ? '' : ' ($skill)'}';
    case CombatEventKind.statusGained:
      final stacks = e.amount > 1 ? ' ×${e.amount}' : '';
      return '${name(e.targetId)} gained ${_statusName(e.detail)}$stacks';
    case CombatEventKind.statusEnded:
      return '${_statusName(e.detail)} ended on ${_lower(name(e.targetId))}';
    case CombatEventKind.markerGained:
      final stacks = e.amount > 1 ? ' ×${e.amount}' : '';
      return '${name(e.targetId)}: ${_markerName(e.detail)}$stacks';
    case CombatEventKind.markerEnded:
      return '${_markerName(e.detail)} ended on ${_lower(name(e.targetId))}';
    case CombatEventKind.trickSprung:
      final trick =
          e.detail == null ? null : RogueTrick.fromStacks(e.detail!)?.label;
      return '${trick ?? 'Trick'} sprung on ${_lower(name(e.targetId))}'
          '${e.actorId == null || e.actorId == e.targetId ? '' : ' by ${_lower(name(e.actorId))}'}';
    case CombatEventKind.reaction:
      final element = e.amount >= 0 && e.amount < MoteElement.values.length
          ? _capitalized(MoteElement.values[e.amount].name)
          : 'a';
      return 'Thermal Shock on ${_lower(name(e.targetId))}: '
          '${_statusName(e.detail)} spent, '
          '${e.has(CombatEventFlag.fizzled) ? 'bank full' : '+1 $element mote'}';
    case CombatEventKind.fizzled:
      return 'A redirect had nowhere to go';
    case CombatEventKind.breakFired:
      return '${name(e.actorId)} broke';
  }
}

String _damageLine(CombatEvent e,
    {required bool onYou,
    required String Function(String? id) name,
    required String? skill,
    required String characterId}) {
  final type = damageTypeName(e.damageType);
  final target = onYou ? 'you' : name(e.targetId);
  String head;
  switch (e.cause) {
    case CombatEventCause.enemyAttack:
      head = e.blocked
          ? 'You blocked ${name(e.actorId)}'
          : '${name(e.actorId)} hit you';
      break;
    case CombatEventCause.tick:
      head = '${_statusName(e.detail)} ticked on ${_lower(target)}';
      break;
    case CombatEventCause.selfDamage:
      head = '${skill ?? 'A skill'} cost you';
      break;
    case CombatEventCause.redirect:
      head = "${name(e.actorId)}'s attack turned onto ${_lower(target)}";
      break;
    case CombatEventCause.cast:
      head = '${skill ?? 'A skill'} hit ${_lower(target)}';
      break;
    default:
      head = '${_causeName(e.cause)}${skill == null ? '' : ' ($skill)'} '
          'hit ${_lower(target)}';
  }
  if (e.blocked && e.cause == CombatEventCause.enemyAttack) return head;
  final parts = <String>['$head · $type ${e.amount}'];
  if (e.isCrit) parts.add('crit');
  if (e.absorbed > 0) parts.add('${e.absorbed} absorbed');
  if (e.executed) parts.add('executed');
  if (e.killed) parts.add(onYou ? 'you fell' : 'killed');
  return parts.join(' · ');
}

// The player is "You" at the start of a line, "you" inside one.
String _lower(String name) => name == 'You' ? 'you' : name;

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _statusName(int? index) =>
    index == null || index < 0 || index >= StatusEffectType.values.length
        ? 'Status'
        : StatusEffectType.values[index].label;

String _markerName(int? index) =>
    index == null || index < 0 || index >= CombatMarkerType.values.length
        ? 'Marker'
        : CombatMarkerType.values[index].label;

String _resourceName(int? index) {
  if (index == null || index < 0 || index >= CombatResource.values.length) {
    return 'resource';
  }
  switch (CombatResource.values[index]) {
    case CombatResource.rage:
      return 'Rage';
    case CombatResource.shadow:
      return 'Shadow';
    case CombatResource.fireMote:
      return 'Fire mote';
    case CombatResource.iceMote:
      return 'Ice mote';
  }
}

String _causeName(CombatEventCause? cause) {
  switch (cause) {
    case CombatEventCause.retaliation:
      return 'Retaliation';
    case CombatEventCause.reflection:
      return 'Reflection';
    case CombatEventCause.trick:
      return 'A trick';
    case CombatEventCause.shatter:
      return 'A shatter';
    case CombatEventCause.field:
      return 'A field';
    case CombatEventCause.reaction:
      return 'A reaction';
    case CombatEventCause.burst:
      return 'A burst';
    case CombatEventCause.zoneEvent:
      return 'Rockfall';
    default:
      return 'Damage';
  }
}
