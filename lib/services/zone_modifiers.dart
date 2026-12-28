import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/status_effect_service.dart';

// Each zone modifier's rule (vault: Zone Design, "Zone modifiers (one hook
// each)"), keyed by the id in the zone's "modifier". The engine asks these;
// zones without a modifier get the defaults.
class ZoneModifiers {
  // Verdant Hollow: every enemy hit that damages your health heals the
  // attacker 2; Burning or Poisoned enemies can't be healed by anything.
  static const livingWood = 'living-wood';
  static const livingWoodHeal = 2;

  // What an enemy heals when its attack took the player's health.
  static int healOnHit(String? modifierId) =>
      modifierId == livingWood ? livingWoodHeal : 0;

  // Whether [enemyId] can be healed now.
  static Future<bool> canHeal(
      String? modifierId, StatusEffectService statuses, String enemyId) async {
    if (modifierId != livingWood) return true;
    return !await statuses.has(enemyId, StatusEffectType.burn) &&
        !await statuses.has(enemyId, StatusEffectType.poison);
  }

  // Ember Caverns: Heat. Every Burn ticks 50% harder, yours and the
  // enemies' (sized when it's applied, like any tick), and a Frozen enemy
  // takes 25% more damage instead of 25% less.
  static const heat = 'heat';
  static const heatBurnTicks = 1.5;
  static const heatFrozenTaken = 1.25;

  static double burnTickMultiplier(String? modifierId) =>
      modifierId == heat ? heatBurnTicks : 1.0;

  static double frozenTaken(String? modifierId) => modifierId == heat
      ? heatFrozenTaken
      : DamageFormula.freezeDamageTakenMultiplier;

  // Cragspire Foothills: Rockfall. Every 6h rocks fall: you take 7
  // Physical (Armor applies; never Blocked) and every Staggered or Frozen
  // enemy takes 10% of its max health (5% for a boss or mini-boss). The
  // clock starts with the quest's first fight and runs between fights, but
  // rocks fall only in one: at most one fall per reconcile, after the
  // enemies' attacks. Not an enemy attack (no Rage, Openings, retaliation,
  // tricks or lifesteal; it doesn't chip Stone skin).
  static const rockfall = 'rockfall';
  static const rockfallEvery = Duration(hours: 6);
  static const rockfallDamage = 7;
  static const rockfallShare = 0.10;
  static const rockfallBossShare = 0.05;

  static List<int>? _clock(CombatMarker? marker) {
    final parts = marker?.refId?.split(';');
    if (parts == null || parts.length != 2) return null;
    final start = int.tryParse(parts[0]);
    final falls = int.tryParse(parts[1]);
    if (start == null || falls == null) return null;
    return [start, falls];
  }

  static int _fallsBy(int startMs, DateTime at) => max(
      0, (at.millisecondsSinceEpoch - startMs) ~/ rockfallEvery.inMilliseconds);

  // Starts the clock on the quest's first fight; a later fight counts the
  // falls that came due between fights as passed (they fell on no one).
  static Future<void> _startRockfall(
      StatusEffectService statuses, String characterId, DateTime at) async {
    final clock = _clock(
        await statuses.getMarker(characterId, CombatMarkerType.rockfall));
    final start = clock?[0] ?? at.millisecondsSinceEpoch;
    await statuses.setMarker(characterId, CombatMarkerType.rockfall,
        refId: '$start;${_fallsBy(start, at)}');
  }

  // When rocks fall now, if they're due: the latest fall time not yet
  // counted (several missed collapse into one). Counts it.
  static Future<DateTime?> dueRockfall(
      StatusEffectService statuses, String characterId, DateTime now) async {
    final clock = _clock(
        await statuses.getMarker(characterId, CombatMarkerType.rockfall));
    if (clock == null) return null;
    final falls = _fallsBy(clock[0], now);
    if (falls <= clock[1]) return null;
    await statuses.setMarker(characterId, CombatMarkerType.rockfall,
        refId: '${clock[0]};$falls');
    return DateTime.fromMillisecondsSinceEpoch(
        clock[0] + falls * rockfallEvery.inMilliseconds);
  }

  // When the next rocks fall (the modifier chip's countdown), from the
  // player's markers; null before the clock starts.
  static DateTime? nextRockfall(Iterable<CombatMarker> playerMarkers) {
    final clock = _clock(playerMarkers
        .firstWhereOrNull((m) => m.markerType == CombatMarkerType.rockfall));
    if (clock == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(
        clock[0] + (clock[1] + 1) * rockfallEvery.inMilliseconds);
  }

  // Ashfen Marsh: Sucking mud. Every enemy present when the fight starts
  // is Stuck: Slowed (charged) until its first attack, which lunges out at
  // +50%. Summons aren't Stuck; a Freeze overrides the Slow as usual and
  // the first attack still lunges; enemy cleanses leave the Stuck Slow.
  static const suckingMud = 'sucking-mud';
  static const stuckLunge = 1.5;
  // Long enough to outlast any first attack; the attack ends it.
  static const stuckSlow = Duration(hours: 48);

  // The fight's opening state for every enemy in it (after their first
  // attacks are armed, so the Slow slows them).
  static Future<void> onFightStart(String? modifierId,
      StatusEffectService statuses, List<Enemy> enemies, String encounterId,
      {String? characterId, DateTime? now}) async {
    final at = now ?? Clock.now();
    if (modifierId == rockfall && characterId != null) {
      await _startRockfall(statuses, characterId, at);
    }
    if (modifierId == tide && characterId != null) {
      await _startTide(statuses, characterId, at);
    }
    if (modifierId == snowstorm && characterId != null) {
      await _startSnowstorm(statuses, characterId, at);
    }
    if (modifierId == abyssalPull && characterId != null) {
      await _startAbyss(statuses, characterId, at);
    }
    if (modifierId != suckingMud) return;
    for (final enemy in enemies) {
      if (enemy.currentHealth <= 0) continue;
      await statuses.applySlow(
          targetId: enemy.id,
          encounterId: encounterId,
          affectedTimerKind: ScheduledTimerKind.enemyMove,
          duration: stuckSlow,
          now: at);
      final expiry = await _slowExpiry(statuses, enemy.id);
      if (expiry == null) continue;
      await statuses.setMarker(enemy.id, CombatMarkerType.stuck, setAt: expiry);
    }
  }

  static Future<DateTime?> _slowExpiry(
          StatusEffectService statuses, String enemyId) async =>
      (await statuses.scheduledTimerRepository.getTimerForOwner(
              StatusEffectService.timerOwnerId(enemyId, StatusEffectType.slow),
              ScheduledTimerKind.statusEffectExpiry))
          ?.nextTriggerAt;

  // Whether [enemyId]'s Slow is still the one Stuck gave it (not one the
  // player has put on it since).
  static Future<bool> isStuckSlow(
      StatusEffectService statuses, String enemyId) async {
    final stuck = await statuses.getMarker(enemyId, CombatMarkerType.stuck);
    if (stuck?.setAt == null) return false;
    final expiry = await _slowExpiry(statuses, enemyId);
    return expiry != null &&
        expiry.difference(stuck!.setAt!).inSeconds.abs() < 60;
  }

  // [attack] lunging out of the mud, if [enemyId] is still Stuck.
  static Future<EnemyAttackData> lunge(StatusEffectService statuses,
      String enemyId, EnemyAttackData attack) async {
    if (!await statuses.hasMarker(enemyId, CombatMarkerType.stuck)) {
      return attack;
    }
    return attack.copyWith(damage: (attack.damage * stuckLunge).round());
  }

  // Its first attack frees it: the Stuck Slow ends (a Slow the player
  // applied since stays).
  static Future<void> endStuck(
      StatusEffectService statuses, String enemyId) async {
    if (!await statuses.hasMarker(enemyId, CombatMarkerType.stuck)) return;
    if (await isStuckSlow(statuses, enemyId)) {
      await statuses.removeEffect(enemyId, StatusEffectType.slow);
    }
    await statuses.clearMarker(enemyId, CombatMarkerType.stuck);
  }

  // Howling Steppe: Howling wind. Every enemy base timer ×0.8 (before
  // Slow, Freeze and an Elite's ×2), and an enemy that hits you is off
  // balance until its next attack: retaliation, reflection and redirects
  // against it deal +25%. Cast hits get nothing.
  static const howlingWind = 'howling-wind';
  static const howlingTimer = 0.8;
  static const offBalanceTaken = 1.25;

  // What a move's base timer is multiplied by here.
  static double timerMultiplier(String? modifierId) =>
      modifierId == howlingWind ? howlingTimer : 1.0;

  // The enemy's attack landed on you (not Blocked): it's off balance.
  static Future<void> markOffBalance(
      String? modifierId, StatusEffectService statuses, String enemyId) async {
    if (modifierId != howlingWind) return;
    await statuses.setMarker(enemyId, CombatMarkerType.offBalance);
  }

  // Its next attack, however it turns out, puts it back on its feet.
  static Future<void> clearOffBalance(
      String? modifierId, StatusEffectService statuses, String enemyId) async {
    if (modifierId != howlingWind) return;
    await statuses.clearMarker(enemyId, CombatMarkerType.offBalance);
  }

  // [damage] of retaliation, reflection or a redirect against [enemyId]:
  // +25% while it's off balance.
  static Future<int> offBalanceDamage(String? modifierId,
      StatusEffectService statuses, String enemyId, int damage) async {
    if (modifierId != howlingWind || damage <= 0) return damage;
    if (!await statuses.hasMarker(enemyId, CombatMarkerType.offBalance)) {
      return damage;
    }
    return DamageFormula.roundHit(damage * offBalanceTaken);
  }

  // Shattered Coast: Tide. The tide turns every 6h, starting at high tide
  // with the quest's first fight and running between fights. At high tide
  // every enemy holds a tide Shield of 25% of its max health until the
  // turn (one that arrives mid-tide gets it too); the tide Shield never
  // stacks, and what's left of it goes out at the turn. At low tide every
  // enemy is Exposed until the turn. Kept in step on each fight-rules pass
  // ([keepTide]), so it lands when the fight is next looked at.
  static const tide = 'tide';
  static const tideTurns = Duration(hours: 6);
  static const tideShieldShare = 0.25;

  static Future<void> _startTide(
      StatusEffectService statuses, String characterId, DateTime at) async {
    if (await statuses.hasMarker(characterId, CombatMarkerType.tide)) return;
    await statuses.setMarker(characterId, CombatMarkerType.tide,
        refId: '${at.millisecondsSinceEpoch}');
  }

  // The tide at [at] from its clock marker; null before it starts.
  static TideState? tideFrom(CombatMarker? marker, DateTime at) {
    final start = int.tryParse(marker?.refId ?? '');
    if (start == null) return null;
    final phase =
        max(0, (at.millisecondsSinceEpoch - start) ~/ tideTurns.inMilliseconds);
    final since = DateTime.fromMillisecondsSinceEpoch(
        start + phase * tideTurns.inMilliseconds);
    return TideState(phase: phase, since: since, turnsAt: since.add(tideTurns));
  }

  // The tide from the player's markers (the modifier chip).
  static TideState? tideOf(Iterable<CombatMarker> playerMarkers, DateTime at) =>
      tideFrom(
          playerMarkers
              .firstWhereOrNull((m) => m.markerType == CombatMarkerType.tide),
          at);

  // Whether the tide is out for [characterId] at [at] (never outside the
  // Coast).
  static Future<bool> isLowTide(String? modifierId,
      StatusEffectService statuses, String? characterId, DateTime at) async {
    if (modifierId != tide || characterId == null) return false;
    final state = tideFrom(
        await statuses.getMarker(characterId, CombatMarkerType.tide), at);
    return state != null && !state.high;
  }

  // Gives every living enemy the current tide's due, once per tide: the
  // tide Shield's leftover goes out, then high tide Shields it 25% of its
  // max health and low tide Exposes it, both until the turn. Returns
  // whether anything changed.
  static Future<bool> keepTide(
      String? modifierId,
      StatusEffectService statuses,
      List<Enemy> enemies,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      String encounterId,
      String characterId,
      DateTime at) async {
    if (modifierId != tide) return false;
    final state = tideFrom(
        await statuses.getMarker(characterId, CombatMarkerType.tide), at);
    if (state == null) return false;
    var changed = false;
    for (final enemy in enemies) {
      final data = enemyDataFor(enemy);
      if (data == null || enemy.currentHealth <= 0) continue;
      final mark =
          (await statuses.getMarker(enemy.id, CombatMarkerType.tideMark))
              ?.refId
              ?.split(';');
      final markedPhase = int.tryParse(mark?.first ?? '');
      if (markedPhase == state.phase) continue;
      // What's left of the last tide Shield goes out with it (a hit eats
      // the tide's share first).
      final leftover =
          mark == null || mark.length < 2 ? 0 : int.tryParse(mark[1]) ?? 0;
      await statuses.stripShield(enemy.id, leftover);
      final untilTurn = state.turnsAt.difference(at);
      var given = 0;
      if (state.high) {
        given = DamageFormula.roundHit(data.health * tideShieldShare);
        final timer = await statuses.scheduledTimerRepository.getTimerForOwner(
            StatusEffectService.timerOwnerId(enemy.id, StatusEffectType.shield),
            ScheduledTimerKind.statusEffectExpiry);
        final held = timer?.remainingAt(at) ?? Duration.zero;
        await statuses.applyShield(
            targetId: enemy.id,
            encounterId: encounterId,
            magnitude: given,
            // Never cuts short a Shield the enemy already had.
            duration: held > untilTurn ? held : untilTurn,
            maxMagnitude: data.health,
            now: at);
      } else {
        await statuses.applyExposed(
            targetId: enemy.id,
            encounterId: encounterId,
            duration: untilTurn,
            now: at);
      }
      await statuses.setMarker(enemy.id, CombatMarkerType.tideMark,
          refId: '${state.phase};$given');
      changed = true;
    }
    return changed;
  }

  // The tide's share of [enemyId]'s Shield after [absorbed] of a hit went
  // into it: the tide part goes first.
  static Future<void> tideShieldHit(
      StatusEffectService statuses, String enemyId, int absorbed) async {
    if (absorbed <= 0) return;
    final mark = (await statuses.getMarker(enemyId, CombatMarkerType.tideMark))
        ?.refId
        ?.split(';');
    if (mark == null || mark.length < 2) return;
    final given = int.tryParse(mark[1]) ?? 0;
    if (given <= 0) return;
    await statuses.setMarker(enemyId, CombatMarkerType.tideMark,
        refId: '${mark[0]};${max(0, given - absorbed)}');
  }

  // Obsidian Depths: Resonance. An elemental cast hit (Fire, Ice, Poison)
  // of the same type as the last cast hit on that enemy adds 1 Resonance
  // (max 3); each makes its next attack +15% (added to any Enrage), and
  // that attack spends them. A cast hit of a different type than the last
  // (Physical included) deals +25%, a line in the player's +% pool. The
  // first cast hit on an enemy only records its type. Ticks and
  // self-firing damage neither set nor read it.
  static const resonance = 'resonance';
  static const resonanceSwitch = 0.25;
  static const resonancePercent = 15;

  // Records [type] as the last cast hit on [enemyId] and returns the hit's
  // +% line (the switch bonus, or 0).
  static Future<double> resonate(String? modifierId,
      StatusEffectService statuses, String enemyId, DamageType type) async {
    if (modifierId != resonance) return 0;
    final last = int.tryParse(
        (await statuses.getMarker(enemyId, CombatMarkerType.lastHitType))
                ?.refId ??
            '');
    await statuses.setMarker(enemyId, CombatMarkerType.lastHitType,
        refId: '${type.index}');
    if (last == null) return 0;
    if (last != type.index) return resonanceSwitch;
    if (type == DamageType.physical) return 0;
    final held = (await statuses.getMarker(enemyId, CombatMarkerType.resonance))
            ?.stacks ??
        0;
    await statuses.setMarker(enemyId, CombatMarkerType.resonance,
        stacks: min(CombatMarkerType.resonance.maxStacks, held + 1));
    return 0;
  }

  // The % [enemyId]'s next attack gains from its Resonance.
  static Future<int> resonanceBonus(
      String? modifierId, StatusEffectService statuses, String enemyId) async {
    if (modifierId != resonance) return 0;
    final held = (await statuses.getMarker(enemyId, CombatMarkerType.resonance))
            ?.stacks ??
        0;
    return held * resonancePercent;
  }

  // Frostbound Expanse: Snowstorm. Every 6h, starting 3h into the quest
  // (its first fight), a snowstorm blows for 2h: the player is Slowed for
  // it (the usual Slow, applied when the fight is next looked at, for
  // what's left of the storm), and while it blows the player's Fire cast
  // hits deal +50% (a +% line) and Burns they apply are sized +50%. The
  // clock runs between fights; a storm only touches a fight in progress.
  static const snowstorm = 'snowstorm';
  static const stormEvery = Duration(hours: 6);
  static const stormFirst = Duration(hours: 3);
  static const stormLasts = Duration(hours: 2);
  static const stormFire = 1.5;

  static Future<void> _startSnowstorm(
      StatusEffectService statuses, String characterId, DateTime at) async {
    if (await statuses.hasMarker(characterId, CombatMarkerType.snowstorm)) {
      return;
    }
    await statuses.setMarker(characterId, CombatMarkerType.snowstorm,
        refId: '${at.millisecondsSinceEpoch};0');
  }

  // The storm at [at] from its clock marker; null before it starts.
  static StormState? stormFrom(CombatMarker? marker, DateTime at) {
    final clock = _clock(marker);
    if (clock == null) return null;
    final first = clock[0] + stormFirst.inMilliseconds;
    final now = at.millisecondsSinceEpoch;
    if (now < first) {
      return StormState(
          index: -1,
          blowing: false,
          counted: clock[1],
          changesAt: DateTime.fromMillisecondsSinceEpoch(first));
    }
    final index = (now - first) ~/ stormEvery.inMilliseconds;
    final start = first + index * stormEvery.inMilliseconds;
    final blowing = now < start + stormLasts.inMilliseconds;
    return StormState(
        index: index,
        blowing: blowing,
        counted: clock[1],
        changesAt: DateTime.fromMillisecondsSinceEpoch(blowing
            ? start + stormLasts.inMilliseconds
            : start + stormEvery.inMilliseconds));
  }

  static StormState? stormOf(
          Iterable<CombatMarker> playerMarkers, DateTime at) =>
      stormFrom(
          playerMarkers.firstWhereOrNull(
              (m) => m.markerType == CombatMarkerType.snowstorm),
          at);

  // Whether a snowstorm is blowing for [characterId] at [at].
  static Future<bool> inSnowstorm(String? modifierId,
      StatusEffectService statuses, String? characterId, DateTime at) async {
    if (modifierId != snowstorm || characterId == null) return false;
    return stormFrom(
                await statuses.getMarker(
                    characterId, CombatMarkerType.snowstorm),
                at)
            ?.blowing ??
        false;
  }

  // A storm blowing that hasn't Slowed the player yet does, for what's
  // left of it (once per storm). Returns whether it did.
  static Future<bool> keepSnowstorm(
      String? modifierId,
      StatusEffectService statuses,
      String characterId,
      String encounterId,
      DateTime at) async {
    if (modifierId != snowstorm) return false;
    final marker =
        await statuses.getMarker(characterId, CombatMarkerType.snowstorm);
    final storm = stormFrom(marker, at);
    if (storm == null || !storm.blowing || storm.index + 1 <= storm.counted) {
      return false;
    }
    await statuses.setMarker(characterId, CombatMarkerType.snowstorm,
        refId: '${_clock(marker)![0]};${storm.index + 1}');
    await statuses.applySlow(
        targetId: characterId,
        encounterId: encounterId,
        affectedTimerKind: ScheduledTimerKind.skillCooldown,
        duration: storm.changesAt.difference(at),
        now: at);
    return true;
  }

  // Heart of the Abyss's Abyssal pull (B11): a 12h clock on wall time
  // from the quest's first fight (first pull 6h in), running between
  // fights too. At each pull every living enemy's next attack is pulled to
  // land 10 minutes after it (EnemyAttackSchedulingService
  // .resolveFightRules; never an Ultimate, never a Frozen enemy; a pull
  // between fights does nothing), and for 3h after it every enemy takes
  // +50% from the player's cast hits (a +% line).
  static const abyssalPull = 'abyssal-pull';
  static const pullEvery = Duration(hours: 12);
  static const pullFirst = Duration(hours: 6);
  static const pullLands = Duration(minutes: 10);
  static const pullWindow = Duration(hours: 3);
  static const pullWindowBonus = 0.5;

  static Future<void> _startAbyss(
      StatusEffectService statuses, String characterId, DateTime at) async {
    if (await statuses.hasMarker(characterId, CombatMarkerType.abyss)) return;
    await statuses.setMarker(characterId, CombatMarkerType.abyss,
        refId: '${at.millisecondsSinceEpoch};0');
  }

  // The abyss at [at] from its clock marker; null before it starts.
  static AbyssState? abyssFrom(CombatMarker? marker, DateTime at) {
    final clock = _clock(marker);
    if (clock == null) return null;
    final first = clock[0] + pullFirst.inMilliseconds;
    final now = at.millisecondsSinceEpoch;
    if (now < first) {
      return AbyssState(
          index: -1,
          counted: clock[1],
          lastPull: null,
          nextPull: DateTime.fromMillisecondsSinceEpoch(first));
    }
    final index = (now - first) ~/ pullEvery.inMilliseconds;
    final last = first + index * pullEvery.inMilliseconds;
    return AbyssState(
        index: index,
        counted: clock[1],
        lastPull: DateTime.fromMillisecondsSinceEpoch(last),
        nextPull: DateTime.fromMillisecondsSinceEpoch(
            last + pullEvery.inMilliseconds));
  }

  static AbyssState? abyssOf(
          Iterable<CombatMarker> playerMarkers, DateTime at) =>
      abyssFrom(
          playerMarkers
              .firstWhereOrNull((m) => m.markerType == CombatMarkerType.abyss),
          at);

  // The pull not yet answered at [at], if any, and marks it answered.
  static Future<AbyssState?> takePull(String? modifierId,
      StatusEffectService statuses, String characterId, DateTime at) async {
    if (modifierId != abyssalPull) return null;
    final marker =
        await statuses.getMarker(characterId, CombatMarkerType.abyss);
    final state = abyssFrom(marker, at);
    if (state == null || state.index < 0 || state.index + 1 <= state.counted) {
      return null;
    }
    await statuses.setMarker(characterId, CombatMarkerType.abyss,
        refId: '${_clock(marker)![0]};${state.index + 1}');
    return state;
  }

  // The +% line on the player's cast hits while the abyss is open.
  static Future<double> abyssBonus(String? modifierId,
      StatusEffectService statuses, String? characterId, DateTime at) async {
    if (modifierId != abyssalPull || characterId == null) return 0;
    final state = abyssFrom(
        await statuses.getMarker(characterId, CombatMarkerType.abyss), at);
    return state != null && state.open(at) ? pullWindowBonus : 0;
  }

  // Tomb of Whispers' Mindless dead (B11): every normal enemy (an Elite
  // too, as an Elite) that dies rises once, at 25% of its max health,
  // with a fresh timer and nothing on it: the rise pass in
  // EnemyAttackSchedulingService.resolveFightRules. It pays only the
  // first time (a fight pays per enemy, once). Redirected enemy attacks
  // deal +50%. Rises count in the zone's fight health (×1.25), which sizes
  // its boss rooms; rewards are paid on first lives only
  // (ZoneRewardBudget).
  static const mindlessDead = 'mindless-dead';
  static const riseShare = 0.25;
  static const mindlessRedirect = 0.5;

  static bool raisesTheDead(String? zoneModifierId) =>
      zoneModifierId == mindlessDead;

  // A normal fight's health, rises included, over its paid health.
  static double fightHealthMultiplier(String? zoneModifierId) =>
      zoneModifierId == mindlessDead ? 1 + riseShare : 1;

  // The zone's bonus to redirected enemy attacks (a +% added to gear's).
  static double redirectBonus(String? zoneModifierId) =>
      zoneModifierId == mindlessDead ? mindlessRedirect : 0;

  // Eclipsed Citadel's Eclipse (B11): every heal is +50%, the player's
  // and the enemies' alike (enemy heal effects; lifesteal, skill heals
  // and the Health Flask). Shields and Shield refills aren't heals.
  // Applied when the heal resolves, rounded half to even.
  static const eclipse = 'eclipse';
  static const eclipseHeal = 1.5;

  static double healMultiplier(String? zoneModifierId) =>
      zoneModifierId == eclipse ? eclipseHeal : 1;
}

// The tide at a moment: which turn it is (even = high), when it came in,
// and when it turns.
class TideState {
  final int phase;
  final DateTime since;
  final DateTime turnsAt;
  const TideState(
      {required this.phase, required this.since, required this.turnsAt});
  bool get high => phase.isEven;
}

// The snowstorm at a moment: which storm (-1 before the first), whether
// it's blowing, how many have Slowed the player so far, and when it next
// starts or stops.
class StormState {
  final int index;
  final bool blowing;
  final int counted;
  final DateTime changesAt;
  const StormState(
      {required this.index,
      required this.blowing,
      required this.counted,
      required this.changesAt});
}

// The Abyssal pull at a moment: the latest pull (-1 before the first),
// how many pulls have been answered, and when the last and next are.
class AbyssState {
  final int index;
  final int counted;
  final DateTime? lastPull;
  final DateTime nextPull;
  const AbyssState(
      {required this.index,
      required this.counted,
      required this.lastPull,
      required this.nextPull});
  // The 3h +50% window after a pull.
  bool open(DateTime at) =>
      lastPull != null && at.isBefore(lastPull!.add(ZoneModifiers.pullWindow));
  DateTime? get windowEnds => lastPull?.add(ZoneModifiers.pullWindow);
}
