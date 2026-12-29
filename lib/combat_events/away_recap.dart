// The "While you were away" recap (vault: Combat Feedback, "While You
// Were Away"): totals of what happened in a fight while the fight screen
// wasn't showing it. Built from combat events; pure.
import 'package:collection/collection.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/helpers/shared_enums.dart';

class AwayRecap {
  // When the first and last away events happened.
  final DateTime from;
  final DateTime to;
  final int took;
  // "Bog Rat ×2 · Fire 34", "Burn ×6 · 18", "1 blocked", …
  final List<String> tookLines;
  final int dealt;
  // "Burn ticks 120", "Retaliation 45", "Killed Field Rat", …
  final List<String> dealtLines;
  // "War Cry ended", "Field Rat: Open", "+40 Rage", "+30 health".
  final List<String> changes;
  // The events it covers, to mark seen when it closes.
  final List<int> eventIds;

  const AwayRecap({
    required this.from,
    required this.to,
    required this.took,
    required this.tookLines,
    required this.dealt,
    required this.dealtLines,
    required this.changes,
    required this.eventIds,
  });

  bool get isEmpty => eventIds.isEmpty;

  // The most change lines the sheet shows; the rest are "+N more".
  static const maxChanges = 10;

  static AwayRecap? build(
    List<CombatEvent> events, {
    required String characterId,
    required String Function(String id) nameOf,
  }) {
    if (events.isEmpty) return null;
    final sorted = [...events]..sort((a, b) => a.at.compareTo(b.at));
    bool onYou(CombatEvent e) => e.targetId == characterId;

    // You took.
    final hitsOnYou = sorted
        .where((e) =>
            e.kind == CombatEventKind.damage &&
            onYou(e) &&
            e.cause != CombatEventCause.selfDamage)
        .toList();
    final took = hitsOnYou.fold<int>(0, (sum, e) => sum + e.amount);
    final tookLines = <String>[];
    final attacks =
        hitsOnYou.where((e) => e.cause == CombatEventCause.enemyAttack);
    // A blocked attack is counted below, not as a 0 hit.
    final byAttacker = groupBy<CombatEvent, String>(
        attacks.where((e) => !e.blocked),
        (e) => '${e.actorId}|${e.damageType}');
    byAttacker.forEach((key, hits) {
      final first = hits.first;
      final total = hits.fold<int>(0, (sum, e) => sum + e.amount);
      final times = hits.length > 1 ? ' ×${hits.length}' : '';
      tookLines
          .add('${first.actorId == null ? 'Enemy' : nameOf(first.actorId!)}'
              '$times · ${damageTypeName(first.damageType)} $total');
    });
    final ticksOnYou = groupBy<CombatEvent, int?>(
        hitsOnYou.where((e) => e.cause == CombatEventCause.tick),
        (e) => e.detail);
    ticksOnYou.forEach((detail, ticks) {
      final total = ticks.fold<int>(0, (sum, e) => sum + e.amount);
      tookLines.add('${_statusName(detail)} ×${ticks.length} · $total');
    });
    final blocked = attacks.where((e) => e.blocked).length;
    if (blocked > 0) tookLines.add('$blocked blocked');
    final misses =
        sorted.where((e) => e.kind == CombatEventKind.miss && onYou(e)).length;
    if (misses > 0) tookLines.add('$misses missed');
    final absorbed = hitsOnYou.fold<int>(0, (sum, e) => sum + e.absorbed);
    if (absorbed > 0) tookLines.add('Shield absorbed $absorbed');

    // You dealt.
    final hitsOnEnemies = sorted
        .where((e) =>
            e.kind == CombatEventKind.damage && e.targetId != null && !onYou(e))
        .toList();
    final dealt = hitsOnEnemies.fold<int>(0, (sum, e) => sum + e.amount);
    final dealtLines = <String>[];
    final bySource = <String, int>{};
    for (final e in hitsOnEnemies) {
      final source = _sourceName(e);
      bySource[source] = (bySource[source] ?? 0) + e.amount;
    }
    bySource.forEach((source, total) => dealtLines.add('$source $total'));
    for (final e in hitsOnEnemies.where((e) => e.killed)) {
      dealtLines.add('Killed ${nameOf(e.targetId!)}');
    }

    // Changes.
    final changes = <String>[];
    final resources = <int, int>{};
    var healed = 0;
    for (final e in sorted) {
      switch (e.kind) {
        case CombatEventKind.resource:
          if (e.detail != null) {
            resources[e.detail!] = (resources[e.detail!] ?? 0) + e.amount;
          }
          break;
        case CombatEventKind.heal:
          // An enemy healing its side (C6) isn't your health.
          if (onYou(e)) healed += e.amount;
          break;
        case CombatEventKind.statusGained:
        case CombatEventKind.statusEnded:
          changes.add(
              _change(e, _statusName(e.detail), you: onYou(e), nameOf: nameOf));
          break;
        case CombatEventKind.markerGained:
        case CombatEventKind.markerEnded:
          if (_markerShown(e.detail)) {
            changes.add(_change(e, _markerName(e.detail),
                you: onYou(e), nameOf: nameOf));
          }
          break;
        case CombatEventKind.trickSprung:
          if (e.targetId != null) {
            changes.add('Trick sprung on ${nameOf(e.targetId!)}');
          }
          break;
        case CombatEventKind.fizzled:
          changes.add('A redirect fizzled');
          break;
        default:
          break;
      }
    }
    final resourceLines = [
      if (healed > 0) '+$healed health',
      for (final entry in resources.entries)
        if (entry.value != 0)
          '${entry.value > 0 ? '+' : '−'}${entry.value.abs()} '
              '${_resourceName(entry.key)}',
    ];
    final allChanges = [...resourceLines, ...changes];
    final shown = allChanges.length > maxChanges
        ? [
            ...allChanges.take(maxChanges),
            '+${allChanges.length - maxChanges} more',
          ]
        : allChanges;

    return AwayRecap(
      from: sorted.first.at,
      to: sorted.last.at,
      took: took,
      tookLines: tookLines,
      dealt: dealt,
      dealtLines: dealtLines,
      changes: shown,
      eventIds: [
        for (final e in sorted)
          if (e.id != null) e.id!
      ],
    );
  }
}

// What killed the player, for the quest summary: "Killed by Bog Rat ·
// Fire 34", "Killed by Burn · 6". Null when no recorded hit did. Pure.
String? causeOfDeath(List<CombatEvent> events,
    {required String characterId, required String Function(String id) nameOf}) {
  final killer = events.lastWhereOrNull((e) =>
      e.kind == CombatEventKind.damage &&
      e.targetId == characterId &&
      e.killed);
  if (killer == null) return null;
  if (killer.cause == CombatEventCause.tick) {
    return 'Killed by ${_statusName(killer.detail)} · ${killer.amount}';
  }
  if (killer.cause == CombatEventCause.zoneEvent) {
    return 'Killed by falling rocks · ${killer.amount}';
  }
  final by = killer.cause == CombatEventCause.selfDamage
      ? 'your own skill'
      : killer.actorId == null
          ? 'an enemy'
          : nameOf(killer.actorId!);
  return 'Killed by $by · ${damageTypeName(killer.damageType)} '
      '${killer.amount}';
}

String damageTypeName(int? index) {
  if (index == null || index < 0 || index >= DamageType.values.length) {
    return 'Physical';
  }
  final name = DamageType.values[index].name;
  return name[0].toUpperCase() + name.substring(1);
}

String _statusName(int? index) =>
    index == null || index < 0 || index >= StatusEffectType.values.length
        ? 'Status'
        : StatusEffectType.values[index].label;

String _markerName(int? index) =>
    index == null || index < 0 || index >= CombatMarkerType.values.length
        ? 'Marker'
        : CombatMarkerType.values[index].label;

// Bookkeeping markers the player never sees.
bool _markerShown(int? index) {
  if (index == null || index < 0 || index >= CombatMarkerType.values.length) {
    return false;
  }
  const hidden = {
    CombatMarkerType.sprung,
    CombatMarkerType.creeping,
    CombatMarkerType.rearmed,
    CombatMarkerType.plagued,
    CombatMarkerType.moveHistory,
    CombatMarkerType.dotCarry,
    CombatMarkerType.breaksFired,
    CombatMarkerType.nextMove,
    CombatMarkerType.castHits,
    CombatMarkerType.cauldronMark,
    CombatMarkerType.rockfall,
    CombatMarkerType.fallen,
    CombatMarkerType.summons,
    CombatMarkerType.tide,
    CombatMarkerType.tideMark,
    CombatMarkerType.regrowth,
    CombatMarkerType.lastHitType,
    CombatMarkerType.mirrored,
    CombatMarkerType.snowstorm,
    CombatMarkerType.rimeShell,
    CombatMarkerType.returned,
    CombatMarkerType.grave,
    CombatMarkerType.raises,
    CombatMarkerType.knelt,
    CombatMarkerType.abyss,
    CombatMarkerType.split,
    CombatMarkerType.heartbeat,
    CombatMarkerType.adaptTally,
  };
  return !hidden.contains(CombatMarkerType.values[index]);
}

String _change(CombatEvent e, String name,
    {required bool you, required String Function(String id) nameOf}) {
  final gained = e.kind == CombatEventKind.statusGained ||
      e.kind == CombatEventKind.markerGained;
  final who = you
      ? null
      : e.targetId == null
          ? null
          : nameOf(e.targetId!);
  if (gained) return who == null ? '$name on you' : '$who: $name';
  return who == null ? '$name ended' : '$who: $name ended';
}

String _sourceName(CombatEvent e) {
  switch (e.cause) {
    case CombatEventCause.tick:
      return '${_statusName(e.detail)} ticks';
    case CombatEventCause.retaliation:
    case CombatEventCause.reflection:
      return 'Retaliation';
    case CombatEventCause.trick:
      return 'Tricks';
    case CombatEventCause.redirect:
      return 'Redirected hits';
    case CombatEventCause.shatter:
      return 'Shatters';
    case CombatEventCause.field:
      return 'Fields';
    case CombatEventCause.reaction:
      return 'Reactions';
    case CombatEventCause.burst:
      return 'Bursts';
    case CombatEventCause.zoneEvent:
      return 'Rockfall';
    case CombatEventCause.cast:
      return 'Skills';
    default:
      return 'Other';
  }
}

String _resourceName(int index) {
  if (index < 0 || index >= CombatResource.values.length) return 'resource';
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
