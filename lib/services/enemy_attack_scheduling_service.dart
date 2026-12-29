import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'dart:math';

import 'package:collection/collection.dart';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:questvale/helpers/clock.dart';

// The result of reconciling an encounter's overdue enemy-attack timers: the
// character after every overdue attack has been applied, each living
// enemy's now-current (or freshly (re)armed) timer keyed by Enemy.id, and
// the total HP actually lost across every attack resolved by this call (0
// when nothing was due) — callers use that to show a damage-taken toast.
class ReconciliationResult {
  final Character character;
  final Map<String, ScheduledTimer> attackTimersByEnemyId;
  final int totalDamageDealt;

  ReconciliationResult(
      {required this.character,
      required this.attackTimersByEnemyId,
      this.totalDamageDealt = 0});
}

// How an enemy's attack turned out (vault: Status Effects, Instant
// Effects). Whatever the outcome, it still counts as that enemy's attack:
// Staggered and Thawed end and its timer resets.
enum EnemyAttackOutcome {
  // The attack lands on the player as usual.
  hit,
  // Evasion (Smoke and Mirrors): it happens but deals nothing — no
  // reflection, no retaliation, no Rage.
  missed,
  // Turned onto another enemy or the attacker itself (Mirror, Backfire…);
  // the decider has already landed it (CombatService.applyRedirectedAttack).
  redirected,
}

// Lets a class decide an attack's outcome just before it lands (the
// Rogue's tricks). Returns hit when nothing intervenes.
typedef EnemyAttackDecider = Future<EnemyAttackOutcome> Function(
    Enemy attacker, EnemyAttackData attack);

// Builds and replays ScheduledTimers (kind: enemyMove) for enemy attacks —
// the concrete engine described in the vault's "Time-Based Scheduling
// Engine" note, scoped to enemy attacks only. Pure scheduling/segment math
// lives in top-level functions/static methods so it can be unit tested
// without a database; scheduleNextMove/reconcile are the DB-touching
// wrappers around that math.
class EnemyAttackSchedulingService {
  // Copy isn't the point for this pass (per the ticket) — generic content,
  // enemy name included since it's already on hand. Not user-configurable
  // yet; a settings UI for lead time is explicitly out of scope.
  static const attackWarningLeadTime = Duration(minutes: 15);
  // Pull forward (Provoke, Challenge, Call to Arms): the next attack moves
  // to no sooner than ~5 minutes from now (B10).
  static const pullForwardFloor = Duration(minutes: 5);

  final Database db;
  // The fight's zone modifier (ZoneModifiers), set by reconcile and
  // resolveFightRules; null outside a zone with one.
  String? zoneModifierId;
  // The fight's player, for zone clocks read by traits (the Kraken checks
  // the Tide); set by reconcile and resolveFightRules.
  String? characterId;

  // Optional class hook deciding each attack's outcome (see
  // EnemyAttackDecider). Null: every attack hits.
  final EnemyAttackDecider? decideAttack;
  late final ScheduledTimerRepository scheduledTimerRepository;
  late final CombatService combatService;

  EnemyAttackSchedulingService({required this.db, this.decideAttack}) {
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    combatService = CombatService(db: db);
  }

  // Weighted-random pick from an enemy's moveset using EnemyAttackData's
  // existing (previously unconsumed) `weight` field. Falls back to a
  // uniform pick if every weight is zero/negative, so a bad data entry
  // can't make move selection dead-end with no move chosen.
  //
  // [recent] is the enemy's last attacks, most recent first: an attack with
  // a gap can't be picked within that many attacks of its last use (vault:
  // Combat Overview, "Move choice"). If the gaps rule out everything, the
  // whole moveset is back in.
  static EnemyAttackData selectMove(
      List<EnemyAttackData> attacks, Random random,
      {List<String> recent = const []}) {
    if (attacks.isEmpty) {
      throw ArgumentError('Cannot select a move from an empty attack list');
    }
    final allowed = attacks.where((a) {
      if (a.gap <= 0) return true;
      final since = recent.indexOf(a.name);
      return since < 0 || since >= a.gap;
    }).toList();
    if (allowed.isNotEmpty) attacks = allowed;
    final totalWeight = attacks.fold<double>(0, (sum, a) => sum + a.weight);
    if (totalWeight <= 0) {
      return attacks[random.nextInt(attacks.length)];
    }
    // A weight-0 move (Old Tusk's Charge) is never picked: only a trait or
    // break queues it.
    final weighted = attacks.where((a) => a.weight > 0).toList();
    var roll = random.nextDouble() * totalWeight;
    for (final attack in weighted) {
      roll -= attack.weight;
      if (roll <= 0) return attack;
    }
    return weighted.last;
  }

  // Builds a fresh, unpersisted timer for `move` starting at `now`, at
  // 1.0x rate (no rate modifier producer exists yet). EnemyAttackData's
  // `cooldown` is in hours, matching the hours-scale cadence already
  // assumed by combat_status_card.dart's (placeholder) countdown display.
  static ScheduledTimer buildInitialTimer({
    required Enemy enemy,
    required String encounterId,
    required EnemyAttackData move,
    required DateTime now,
    required String id,
    Duration? lands,
  }) {
    // [lands] overrides the move's cooldown for this one attack (an Enemy
    // Ambush's first strike at 30s).
    final remainingWorkMs = lands?.inMilliseconds ??
        (move.cooldown * Duration.millisecondsPerHour).round();
    return ScheduledTimer(
      id: id,
      ownerId: enemy.id,
      encounterId: encounterId,
      kind: ScheduledTimerKind.enemyMove,
      payload: move.name,
      remainingWorkMs: remainingWorkMs,
      segmentStartedAt: now,
      currentRate: 1.0,
      nextTriggerAt: now.add(Duration(milliseconds: remainingWorkMs)),
      recurring: false,
    );
  }

  // Closes the timer's current segment as of `at` (progress made under its
  // existing currentRate) and opens a new one under `newRate`, recomputing
  // nextTriggerAt from there. Nothing in production calls this with a rate
  // other than 1.0 yet (no Slow/Freeze producer exists), but the math is
  // written generically per the architecture note so a future rate-modifier
  // producer can plug in without touching this engine's core.
  static ScheduledTimer recomputeSegment({
    required ScheduledTimer timer,
    required double newRate,
    required DateTime at,
  }) {
    final elapsedInSegmentMs =
        at.difference(timer.segmentStartedAt).inMilliseconds;
    final consumedMs = (elapsedInSegmentMs * timer.currentRate).round();
    final remainingWorkMs = max(0, timer.remainingWorkMs - consumedMs);
    // A rate of 0 (e.g. a future Freeze) halts the timer entirely rather
    // than firing it — represented as an effectively-unreachable deadline
    // rather than dividing by zero.
    final wallClockForRemainder = newRate <= 0
        ? const Duration(days: 3650)
        : Duration(milliseconds: (remainingWorkMs / newRate).round());
    return timer.copyWith(
      remainingWorkMs: remainingWorkMs,
      segmentStartedAt: at,
      currentRate: newRate,
      nextTriggerAt: at.add(wallClockForRemainder),
    );
  }

  // Pull forward: the attack moves to [floor] from [now] — sooner, never
  // later. Null when there's nothing to do: the attack is already due by
  // then, or the timer is halted (a Frozen enemy can't be pulled). Keeps
  // the timer's rate, so a Slowed enemy's pulled attack still lands
  // [floor] from now on the wall clock. Pure.
  static ScheduledTimer? pulledForward(ScheduledTimer timer, DateTime now,
      {Duration floor = pullForwardFloor}) {
    if (timer.currentRate <= 0) return null;
    final target = now.add(floor);
    if (!timer.nextTriggerAt.isAfter(target)) return null;
    return timer.copyWith(
      remainingWorkMs: (floor.inMilliseconds * timer.currentRate).round(),
      segmentStartedAt: now,
      nextTriggerAt: target,
    );
  }

  // Pull forward by [amount]: the attack lands that much sooner, never
  // sooner than [floor] from now (Challenge). Works at the timer's rate,
  // like a push. Null when it can't move (halted, or already inside the
  // floor). Pure.
  static ScheduledTimer? pulledBy(
      ScheduledTimer timer, DateTime now, Duration amount,
      {Duration floor = pullForwardFloor}) {
    if (timer.currentRate <= 0) return null;
    final closed =
        recomputeSegment(timer: timer, newRate: timer.currentRate, at: now);
    final floorWork = (floor.inMilliseconds * timer.currentRate).round();
    if (closed.remainingWorkMs <= floorWork) return null;
    final remaining =
        max(floorWork, closed.remainingWorkMs - amount.inMilliseconds);
    return recomputeSegment(
      timer: closed.copyWith(remainingWorkMs: remaining),
      newRate: timer.currentRate,
      at: now,
    );
  }

  // A pull that makes the attack land within [within] of [now] on the
  // wall clock (B11's timer pulls: Rally, Stoop). Null when it already
  // would, or the timer is stopped (Frozen). Pure.
  static ScheduledTimer? pulledWithin(
      ScheduledTimer timer, DateTime now, Duration within) {
    if (timer.currentRate <= 0) return null;
    final closed =
        recomputeSegment(timer: timer, newRate: timer.currentRate, at: now);
    final target = (within.inMilliseconds * timer.currentRate).round();
    if (closed.remainingWorkMs <= target) return null;
    return recomputeSegment(
      timer: closed.copyWith(remainingWorkMs: target),
      newRate: timer.currentRate,
      at: now,
    );
  }

  // Push back: adds [delay] to the time the attack still needs, at the
  // timer's current rate (a Slowed enemy's push lasts longer on the wall
  // clock; a Frozen one banks it for after the Freeze). Pure.
  static ScheduledTimer pushedBack(
      ScheduledTimer timer, DateTime now, Duration delay) {
    final closed =
        recomputeSegment(timer: timer, newRate: timer.currentRate, at: now);
    return recomputeSegment(
      timer: closed.copyWith(
          remainingWorkMs: closed.remainingWorkMs + delay.inMilliseconds),
      newRate: timer.currentRate,
      at: now,
    );
  }

  // The damage an attack would do to the player if it landed now, with no
  // block: step 0, then Armor or resist (after Weakness). Pure.
  static int predictedIncomingDamage({
    required EnemyAttackData attack,
    required double damageReduction,
    required double playerArmor,
    required double playerResist,
    required int zoneTier,
  }) =>
      DamageFormula.incomingHit(
        damage: attack.damage,
        damageType: attack.damageType,
        playerArmor: playerArmor,
        playerResist: playerResist,
        zoneTier: zoneTier,
        blocked: false,
        reflection: 0,
        damageReduction: damageReduction,
      ).afterMitigation;

  // Attack warnings (B10): only when the next hit could kill the player
  // (it would take HP plus shield to 0), or it's a boss Ultimate. Normal
  // hits are silent. Pure.
  static bool shouldWarn({
    required int predictedDamage,
    required int currentHealth,
    required int shield,
    required bool isUltimate,
  }) =>
      isUltimate || predictedDamage >= currentHealth + shield;

  // Finds the single soonest overdue timer (nextTriggerAt <= now) across
  // `timers`, or null if nothing is due. The core of the chronological
  // replay requirement — reconcile() calls this once per iteration rather
  // than resolving every overdue timer against a single elapsed-time
  // subtraction, so multiple overdue events always process oldest-first.
  static ScheduledTimer? nextDueTimer(
      List<ScheduledTimer> timers, DateTime now) {
    final due = timers.where((t) => !t.nextTriggerAt.isAfter(now)).toList()
      ..sort((a, b) => a.nextTriggerAt.compareTo(b.nextTriggerAt));
    return due.isEmpty ? null : due.first;
  }

  // Step 0 of an enemy attack on the player: every damage-reduction source
  // on the attacker and the player, pooled and capped at [cap] (the
  // player's cap: 75%, raised only by Artifacts).
  // [venomPotency] is the player's Venom Potency %, growing the weakening
  // of Poison they put on the attacker.
  //
  // [controlledReduction] is Crystal Skin's (the player's
  // controlledDamageReduction): it joins the pool while any of
  // [livingEnemyIds] is Slowed or Frozen.
  Future<double> attackDamageReduction({
    required String attackerId,
    required String defenderId,
    required double cap,
    double venomPotency = 0,
    double controlledReduction = 0,
    Iterable<String> livingEnemyIds = const [],
    ClassCombatHooks hooks = ClassCombatHooks.none,
    EnemyAttackData? attack,
  }) async {
    // Heartstop skips the pool entirely.
    if (attack != null &&
        attack.effects
            .any((e) => e.kind == EnemyAttackEffectKind.ignoreReduction)) {
      return 0;
    }
    final statuses = combatService.statusEffectService;
    final controlled = controlledReduction > 0 &&
        ((await statuses.idsWith(livingEnemyIds, StatusEffectType.slow))
                .isNotEmpty ||
            (await statuses.idsWith(livingEnemyIds, StatusEffectType.freeze))
                .isNotEmpty);
    // Total Eclipse: the player's cap drops to 50% while it lasts.
    final darkened = StatusEffectService.timedMarkerActive(
        await statuses.getMarker(defenderId, CombatMarkerType.eclipsed),
        Clock.now());
    return DamageFormula.pooledDamageReduction([
      ...await statuses.damageReductionSources(
          attackerId: attackerId,
          defenderId: defenderId,
          venomPotency: venomPotency),
      if (controlled) controlledReduction,
      ...await hooks.playerDamageReductionSources(statuses),
    ], cap: darkened ? min(cap, totalEclipseCap) : cap);
  }

  // The number each enemy's nameplate shows for its next attack: the
  // attack after step 0 (damage reduction), before the player's Armor or
  // resist (B10). Keyed by Enemy.id; enemies with no timer or unknown
  // attack are left out.
  Future<Map<String, int>> nextAttackFigures({
    required Map<String, ScheduledTimer> attackTimersByEnemyId,
    required List<Enemy> enemies,
    required String characterId,
    required PlayerCombatStats playerCombatStats,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final figures = <String, int>{};
    for (final enemy in enemies) {
      final timer = attackTimersByEnemyId[enemy.id];
      if (timer == null || enemy.currentHealth <= 0) continue;
      final data = enemyDataFor(enemy);
      final base =
          data?.attacks.firstWhereOrNull((a) => a.name == timer.payload);
      if (base == null) continue;
      final attack = await withEnrage(enemy.id, base, data: data);
      figures[enemy.id] = DamageFormula.reducedAttack(
          attack.damage,
          await attackDamageReduction(
              attack: attack,
              attackerId: enemy.id,
              defenderId: characterId,
              cap: playerCombatStats.damageReductionCap,
              venomPotency: playerCombatStats.venomPotency,
              controlledReduction:
                  playerCombatStats.statModifierStats.controlledDamageReduction,
              livingEnemyIds:
                  enemies.where((e) => e.currentHealth > 0).map((e) => e.id)));
    }
    return figures;
  }

  // What each living enemy's next attack would give the player's class
  // resource (the Warrior's "+N Rage" on the nameplate): its raw size,
  // through the class hooks. Keyed by Enemy.id; empty for a class with
  // nothing to show.
  Future<Map<String, int>> nextAttackResource({
    required Map<String, ScheduledTimer> attackTimersByEnemyId,
    required List<Enemy> enemies,
    required String characterId,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    required ClassCombatHooks hooks,
  }) async {
    final previews = <String, int>{};
    for (final enemy in enemies) {
      final timer = attackTimersByEnemyId[enemy.id];
      if (timer == null || enemy.currentHealth <= 0) continue;
      final data = enemyDataFor(enemy);
      final base =
          data?.attacks.firstWhereOrNull((a) => a.name == timer.payload);
      if (base == null) continue;
      final attack = await withEnrage(enemy.id, base, data: data);
      final preview = await hooks.resourcePreviewForAttack(
          combatService.statusEffectService, characterId, attack.damage,
          attackerId: enemy.id);
      if (preview != null) previews[enemy.id] = preview;
    }
    return previews;
  }

  // Picks a move for `enemy` and persists a fresh timer for it, replacing
  // any stale one that owner already had (e.g. re-arming after an attack).
  // Also (re)schedules the attack-incoming notification for this timer —
  // this is the single choke point used for both initial spawn scheduling
  // and every re-arm, so timer and notification lifecycles always match.
  Future<ScheduledTimer> scheduleNextMove({
    required Enemy enemy,
    required EnemyData enemyData,
    required Encounter encounter,
    DateTime? from,
    Random? random,
    Duration? lands,
    String? move,
  }) async {
    // A forced move ([move], or one a break or trait queued in the
    // nextMove marker) wins over the pick.
    final queued = move ??
        (await combatService.statusEffectService
                .getMarker(enemy.id, CombatMarkerType.nextMove))
            ?.refId;
    if (move == null && queued != null) {
      await combatService.statusEffectService
          .clearMarker(enemy.id, CombatMarkerType.nextMove);
    }
    final forced = queued == null
        ? null
        : enemyData.attacks.firstWhereOrNull((a) => a.name == queued);
    final chosen = forced ??
        selectMove(enemyData.attacks, random ?? Random(),
            recent: await recentMoves(enemy.id));
    // Its trait may set the countdown (the Heart's Heartbeat), and a zone
    // may quicken every base timer (Howling wind, ×0.8).
    final shaper = BossTraits.timerShapers[enemyData.traitId];
    final hours = shaper == null
        ? chosen.cooldown
        : await shaper(
            combatService.statusEffectService, enemy.id, enemyData, chosen);
    final quicken = ZoneModifiers.timerMultiplier(zoneModifierId);
    final timer = buildInitialTimer(
      enemy: enemy,
      encounterId: encounter.id,
      move: chosen,
      now: from ?? Clock.now(),
      id: Uuid().v4(),
      lands: lands ??
          (quicken == 1 && hours == chosen.cooldown
              ? null
              : Duration(
                  milliseconds: (hours * quicken * Duration.millisecondsPerHour)
                      .round())),
    );
    final existing = await scheduledTimerRepository.getTimerForOwner(
        enemy.id, ScheduledTimerKind.enemyMove);
    final ScheduledTimer persisted;
    if (existing != null) {
      persisted = timer.copyWith(id: existing.id);
      await scheduledTimerRepository.updateTimer(persisted);
    } else {
      persisted = timer;
      await scheduledTimerRepository.insertTimer(persisted);
    }
    return persisted;
  }

  // Pull [enemyId]'s next attack forward (see pulledForward). Returns
  // whether anything moved.
  Future<bool> pullForward(String enemyId, {DateTime? now}) async {
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer == null) return false;
    final pulled = pulledForward(timer, now ?? Clock.now());
    if (pulled == null) return false;
    await scheduledTimerRepository.updateTimer(pulled);
    return true;
  }

  // Pull [enemyId]'s next attack [amount] sooner (never inside the pull
  // floor). No use limit, like pullForward. Returns whether it moved.
  Future<bool> pullBy(String enemyId, Duration amount, {DateTime? now}) async {
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer == null) return false;
    final pulled = pulledBy(timer, now ?? Clock.now(), amount);
    if (pulled == null) return false;
    await scheduledTimerRepository.updateTimer(pulled);
    return true;
  }

  // Pulls [enemyId]'s next attack to land within [within] (an enemy's own
  // pull effect). A pull clears Stagger. Returns the moved timer, or null.
  Future<ScheduledTimer?> pullWithin(String enemyId, Duration within,
      {DateTime? now}) async {
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer == null) return null;
    final pulled = pulledWithin(timer, now ?? Clock.now(), within);
    if (pulled == null) return null;
    await scheduledTimerRepository.updateTimer(pulled);
    await combatService.statusEffectService
        .clearMarker(enemyId, CombatMarkerType.staggered);
    await NotificationService().cancelEnemyAttackWarning(timer.id);
    return pulled;
  }

  // [enemy]'s fragment [into] stands up in its place (or the first free
  // one), a paying enemy with its own first attack. Returns whether it did.
  Future<bool> _split(
      Enemy enemy,
      String into,
      Encounter encounter,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      Random random,
      DateTime at) async {
    final repository = combatService.enemyRepository;
    final present = await repository.getEnemiesByEncounterId(encounter.id);
    final taken = present.any((e) =>
        e.id != enemy.id &&
        e.currentHealth > 0 &&
        e.position == enemy.position);
    final position = taken ? freePosition(present) : enemy.position;
    if (position == null) return false;
    final probe = Enemy(
        id: const Uuid().v4(),
        enemyDataId: into,
        encounterId: encounter.id,
        currentHealth: 0,
        position: position);
    final data = enemyDataFor(probe);
    if (data == null) return false;
    final fragment = probe.copyWith(currentHealth: data.health);
    await repository.insertEnemy(fragment);
    if (data.attacks.isNotEmpty) {
      await scheduleNextMove(
          enemy: fragment,
          enemyData: data,
          encounter: encounter,
          from: at,
          random: random);
    }
    return true;
  }

  // The Abyssal pull: every living enemy's next attack pulled to land at
  // [lands] (or at once if that's past), never an Ultimate's and never a
  // Frozen enemy's. A pull clears Stagger. Returns whether any moved.
  Future<bool> _abyssPull(
      Encounter encounter,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      DateTime lands,
      DateTime at) async {
    final statuses = combatService.statusEffectService;
    var moved = false;
    for (final enemy in await combatService.enemyRepository
        .getEnemiesByEncounterId(encounter.id)) {
      if (enemy.currentHealth <= 0 || await statuses.isFrozen(enemy.id)) {
        continue;
      }
      final timer = await scheduledTimerRepository.getTimerForOwner(
          enemy.id, ScheduledTimerKind.enemyMove);
      final attack = enemyDataFor(enemy)
          ?.attacks
          .firstWhereOrNull((a) => a.name == timer?.payload);
      if (timer == null || attack == null || attack.isUltimate) continue;
      final within = lands.isAfter(at) ? lands.difference(at) : Duration.zero;
      if (await pullWithin(enemy.id, within, now: at) != null) moved = true;
    }
    return moved;
  }

  // Push [enemyId]'s next attack back by [delay]: once per attack (B10) —
  // it leaves the enemy Staggered until it attacks, and a Staggered enemy
  // can't be pushed again. Returns whether it landed.
  Future<bool> pushBack(String enemyId, Duration delay, {DateTime? now}) async {
    final statuses = combatService.statusEffectService;
    if (await statuses.hasMarker(enemyId, CombatMarkerType.staggered)) {
      return false;
    }
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer == null) return false;
    await scheduledTimerRepository
        .updateTimer(pushedBack(timer, now ?? Clock.now(), delay));
    await statuses.setMarker(enemyId, CombatMarkerType.staggered);
    return true;
  }

  // Forces [enemyId] to attack now (Spring): its timer comes due, and the
  // next reconcile resolves the attack like any other. A Frozen enemy
  // can't be forced. Returns whether it worked.
  Future<bool> forceAttackNow(String enemyId, {DateTime? now}) async {
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer == null || timer.currentRate <= 0) return false;
    final at = now ?? Clock.now();
    await scheduledTimerRepository.updateTimer(timer.copyWith(
        remainingWorkMs: 0, segmentStartedAt: at, nextTriggerAt: at));
    return true;
  }

  // Everything that follows an enemy's attack, however it turned out
  // (B10: a redirected, missed or forced attack still counts): Staggered
  // and Thawed end, and the next attack is armed from [from]. Returns the
  // new timer.
  //
  // [attack] is the attack it just made: an Enrage from before counts
  // down, the attack joins the move history (for gaps), and its effects on
  // the enemy itself (Shield, Enrage) land, whether it hit, missed or was
  // redirected.
  Future<ScheduledTimer> completeAttack({
    required Enemy enemy,
    required EnemyData enemyData,
    required Encounter encounter,
    EnemyAttackData? attack,
    EnemyData? Function(Enemy enemy)? enemyDataFor,
    DateTime? from,
    Random? random,
    Set<String> conditions = const {},
  }) async {
    final statuses = combatService.statusEffectService;
    // Its first attack frees a Stuck enemy (Sucking mud).
    await ZoneModifiers.endStuck(statuses, enemy.id);
    await statuses.onEnemyAttacked(enemy.id);
    if (attack != null) {
      await statuses.spendMarker(enemy.id, CombatMarkerType.enraged);
      await _rememberMove(enemy.id, attack.name, enemyData);
      await _applySelfEffects(attack, enemy, enemyData, encounter,
          random ?? Random(), from ?? Clock.now(),
          enemyDataFor: enemyDataFor, conditions: conditions);
      final after = BossTraits.afterAttackHooks[enemyData.traitId];
      if (after != null) {
        await after(
            BossTraitContext(
                engine: this,
                enemy: enemy,
                enemyData: enemyData,
                encounter: encounter,
                enemies: await combatService.enemyRepository
                    .getEnemiesByEncounterId(encounter.id),
                enemyDataFor: enemyDataFor ?? combatService.enemyDataFor,
                random: random ?? Random(),
                at: from ?? Clock.now()),
            attack);
      }
    }
    final next = await scheduleNextMove(
      enemy: enemy,
      enemyData: enemyData,
      encounter: encounter,
      from: from,
      random: random,
    );
    // A pull on itself (Skyrend's Stoop) moves the attack just armed.
    final selfPull = attack?.effects.firstWhereOrNull(
        (e) => e.kind == EnemyAttackEffectKind.pull && e.target == 'self');
    if (selfPull != null) {
      return await pullWithin(enemy.id, selfPull.duration,
              now: from ?? Clock.now()) ??
          next;
    }
    return next;
  }

  // [enemyId]'s last attacks, most recent first (the moveHistory marker).
  Future<List<String>> recentMoves(String enemyId) async {
    final refId = (await combatService.statusEffectService
            .getMarker(enemyId, CombatMarkerType.moveHistory))
        ?.refId;
    if (refId == null || refId.isEmpty) return const [];
    return refId.split(moveHistorySeparator);
  }

  static const moveHistorySeparator = '\u001f';

  // Keeps as many recent attacks as the enemy's longest gap needs (none
  // when it has no gaps).
  Future<void> _rememberMove(
      String enemyId, String name, EnemyData enemyData) async {
    final keep = enemyData.attacks.fold<int>(0, (m, a) => max(m, a.gap));
    if (keep <= 0) return;
    final recent = [name, ...await recentMoves(enemyId)].take(keep).toList();
    await combatService.statusEffectService.setMarker(
        enemyId, CombatMarkerType.moveHistory,
        refId: recent.join(moveHistorySeparator));
  }

  // [attack] as [enemyId] would land it now: an Enrage adds its % to the
  // hit (vault: Combat Overview, "Attack effects").
  //
  // Before the Enrage: the enemy's trait may reshape it (the Bog Hag's
  // Witch's Brew reads her Cauldron; needs [data]), and a Stuck enemy's
  // first attack lunges out of the mud at +50% (Sucking mud).
  Future<EnemyAttackData> withEnrage(String enemyId, EnemyAttackData attack,
      {EnemyData? data}) async {
    final shaper = BossTraits.attackShapers[data?.traitId];
    if (shaper != null) attack = await shaper(this, enemyId, data!, attack);
    attack = await ZoneModifiers.lunge(
        combatService.statusEffectService, enemyId, attack);
    final marker = await combatService.statusEffectService
        .getMarker(enemyId, CombatMarkerType.enraged);
    final enraged = int.tryParse(marker?.refId ?? '') ?? 0;
    // Resonance adds to the Enrage rather than multiplying it.
    final percent =
        (marker == null || marker.stacks <= 0 || enraged <= 0 ? 0 : enraged) +
            await ZoneModifiers.resonanceBonus(
                zoneModifierId, combatService.statusEffectService, enemyId);
    if (percent <= 0) return attack;
    return attack.copyWith(
        damage: (attack.damage * (100 + percent) / 100).round());
  }

  // Whether an effect with [chance] happens this time.
  static bool _rolls(EnemyAttackEffect effect, Random random) =>
      effect.chance >= 1 || random.nextDouble() < effect.chance;

  // The most living enemies a fight holds, summons and boss companions
  // included (vault: Combat Overview, "Attack effects"; B11): a summon
  // past it doesn't come. Only the living count, and a summon takes a
  // fallen enemy's place on the battlefield (its position).
  static const maxEnemiesInFight = 3;

  // The battlefield place a new enemy takes: the first of the
  // [maxEnemiesInFight] places no living enemy holds, or null when all are
  // taken. A fallen enemy's place is free. Pure.
  static int? freePosition(Iterable<Enemy> present) {
    final taken = {
      for (final e in present)
        if (e.currentHealth > 0) e.position,
    };
    for (var p = 0; p < maxEnemiesInFight; p++) {
      if (!taken.contains(p)) return p;
    }
    return null;
  }

  // The player's statuses a boss's cleanse removes, first to last.
  // Total Eclipse's damage-reduction cap on the player.
  static const totalEclipseCap = 0.5;

  static const cleansable = [
    StatusEffectType.burn,
    StatusEffectType.poison,
    StatusEffectType.weaknessPhysical,
    StatusEffectType.weaknessFire,
    StatusEffectType.weaknessPoison,
    StatusEffectType.weaknessIce,
    StatusEffectType.slow,
    StatusEffectType.exposed,
  ];

  // The attacker's effects on itself and its side: Shield (capped at its
  // max health), Enrage (replacing any Enrage it still had), heal, summon
  // and (bosses only) cleanse. Heal and summon need [enemyDataFor].
  Future<void> _applySelfEffects(EnemyAttackData attack, Enemy enemy,
      EnemyData enemyData, Encounter encounter, Random random, DateTime at,
      {EnemyData? Function(Enemy enemy)? enemyDataFor,
      Set<String> conditions = const {}}) async {
    final statuses = combatService.statusEffectService;
    for (final effect in attack.effects) {
      if (effect.kind.onPlayer || !_rolls(effect, random)) continue;
      if (effect.condition != null && !conditions.contains(effect.condition)) {
        continue;
      }
      switch (effect.kind) {
        case EnemyAttackEffectKind.shield:
          // Every living enemy ("all", the Kiln Keeper's Stoke), every
          // other one ("others", Close Ranks), or itself; only zone enemy
          // `enemy` if given (The Oath's Kingsguard). With `strength`, each
          // gets that share of its own max health.
          final shielded = effect.shieldTarget == 'self'
              ? [enemy]
              : [
                  for (final ally in await combatService.enemyRepository
                      .getEnemiesByEncounterId(encounter.id))
                    if (ally.currentHealth > 0 &&
                        (effect.shieldTarget != 'others' ||
                            ally.id != enemy.id) &&
                        (effect.enemy == null ||
                            ally.enemyDataId == effect.enemy))
                      ally
                ];
          for (final ally in shielded) {
            final allyData =
                ally.id == enemy.id ? enemyData : enemyDataFor?.call(ally);
            final size = effect.strength > 0
                ? roundHalfToEven(
                    (allyData?.health ?? enemyData.health) * effect.strength)
                : effect.amount;
            await statuses.applyShield(
                targetId: ally.id,
                encounterId: encounter.id,
                magnitude: size,
                duration: effect.duration,
                maxMagnitude: allyData?.health ?? enemyData.health,
                now: at);
          }
          break;
        case EnemyAttackEffectKind.enrage:
          if (effect.attacks <= 0 || effect.strength <= 0) break;
          // Itself, or ("others") every other living enemy (the Siren's
          // Song of Wrath).
          final enraged = effect.target == 'others'
              ? [
                  for (final ally in await combatService.enemyRepository
                      .getEnemiesByEncounterId(encounter.id))
                    if (ally.id != enemy.id && ally.currentHealth > 0) ally.id
                ]
              : [enemy.id];
          for (final id in enraged) {
            await statuses.setMarker(id, CombatMarkerType.enraged,
                stacks: effect.attacks,
                refId: '${(effect.strength * 100).round()}');
          }
          break;
        case EnemyAttackEffectKind.heal:
          if (enemyDataFor != null) {
            await healSide(enemy, encounter, effect.amount, enemyDataFor,
                target: effect.healTarget, share: effect.strength);
          }
          break;
        case EnemyAttackEffectKind.veil:
          await statuses.setMarker(enemy.id, CombatMarkerType.veil);
          break;
        case EnemyAttackEffectKind.devour:
          // Eats a living [effect.enemy] beside it (paying nothing), then
          // Enrages; with none, just the hit.
          final meal = (await combatService.enemyRepository
                  .getEnemiesByEncounterId(encounter.id))
              .firstWhereOrNull((e) =>
                  e.id != enemy.id &&
                  e.currentHealth > 0 &&
                  e.enemyDataId == effect.enemy);
          if (meal == null) break;
          await combatService.enemyRepository
              .updateEnemy(meal.copyWith(currentHealth: 0));
          await scheduledTimerRepository.deleteTimersByOwnerId(meal.id);
          if (effect.attacks > 0 && effect.strength > 0) {
            await statuses.setMarker(enemy.id, CombatMarkerType.enraged,
                stacks: effect.attacks,
                refId: '${(effect.strength * 100).round()}');
          }
          break;
        case EnemyAttackEffectKind.summon:
          if (enemyDataFor != null && effect.enemy != null) {
            // A limit counts every summon this enemy has made this fight
            // (Greymane's Howl: 2).
            final made = effect.limit > 0
                ? (await statuses.getMarker(enemy.id, CombatMarkerType.summons))
                        ?.stacks ??
                    0
                : 0;
            final count = effect.limit > 0
                ? min(effect.count, effect.limit - made)
                : effect.count;
            if (count <= 0) break;
            final called = await summon(
                effect.enemy!, count, encounter, enemyDataFor, random, at);
            if (effect.limit > 0 && called > 0) {
              await statuses.setMarker(enemy.id, CombatMarkerType.summons,
                  stacks: made + called);
            }
          }
          break;
        case EnemyAttackEffectKind.raise:
          if (enemyDataFor == null) break;
          final raised =
              await raise(enemy, effect, encounter, enemyDataFor, random, at);
          // Nothing to raise: it Shields itself instead (the Grave Priest).
          if (raised == 0 && effect.amount > 0) {
            await statuses.applyShield(
                targetId: enemy.id,
                encounterId: encounter.id,
                magnitude: effect.amount,
                duration: effect.duration,
                maxMagnitude: enemyData.health,
                now: at);
          }
          break;
        case EnemyAttackEffectKind.cleanse:
          if (!enemyData.role.isBoss) break;
          if (effect.target == 'everything') {
            await _purge(enemy.id, at);
          } else {
            await _cleanse(enemy.id, effect.count, at);
          }
          break;
        case EnemyAttackEffectKind.pull:
          if (effect.target == 'self') break;
          for (final ally in await combatService.enemyRepository
              .getEnemiesByEncounterId(encounter.id)) {
            if (ally.id == enemy.id || ally.currentHealth <= 0) continue;
            if (effect.enemy != null && ally.enemyDataId != effect.enemy) {
              continue;
            }
            if (await statuses.isFrozen(ally.id)) continue;
            await pullWithin(ally.id, effect.duration, now: at);
          }
          break;
        default:
          break;
      }
    }
  }

  // Falling rocks: 7 Physical on the player through Armor and Shield (no
  // Block, no damage-reduction pool: not an enemy's attack), and a share of
  // max health on every Staggered or Frozen enemy. Returns the player.
  Future<Character> _landRockfall(
      Character character,
      PlayerCombatStats playerCombatStats,
      Encounter encounter,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      int zoneTier) async {
    final statuses = combatService.statusEffectService;
    final armor = StatusEffectService.effectiveArmor(playerCombatStats.armor,
        await statuses.weaknessAmount(character.id, DamageType.physical));
    final hit = DamageFormula.roundHit(DamageFormula.mitigate(
        ZoneModifiers.rockfallDamage.toDouble(), DamageType.physical,
        armor: armor, resist: 0, zoneTier: zoneTier));
    final throughShield = await statuses.absorbDamage(character.id, hit);
    final health = max(0, character.currentHealth - throughShield);
    final hurt = character.copyWith(currentHealth: health);
    await combatService.characterRepository.updateCharacter(hurt);
    CombatEvents.damage(
        cause: CombatEventCause.zoneEvent,
        targetId: character.id,
        amount: character.currentHealth - health,
        absorbed: hit - throughShield,
        damageType: DamageType.physical,
        killed: health <= 0);
    for (final enemy in await combatService.enemyRepository
        .getEnemiesByEncounterId(encounter.id)) {
      final data = enemyDataFor(enemy);
      if (data == null || enemy.currentHealth <= 0) continue;
      if (!await statuses.hasMarker(enemy.id, CombatMarkerType.staggered) &&
          !await statuses.isFrozen(enemy.id)) {
        continue;
      }
      final share = data.role.isBoss
          ? ZoneModifiers.rockfallBossShare
          : ZoneModifiers.rockfallShare;
      final damage = await statuses.absorbDamage(
          enemy.id,
          await statuses.takenBy(
              enemy.id, DamageFormula.roundHit(data.health * share)));
      final resolved = CombatService.resolveDamageAgainstEnemy(damage, enemy,
          floor: await statuses.healthFloor(enemy, data));
      await combatService.enemyRepository.updateEnemy(resolved.updatedEnemy);
      await statuses.noteDamage(
          enemy, data, DamageType.physical, resolved.result.damageDone);
      CombatEvents.damage(
          cause: CombatEventCause.zoneEvent,
          targetId: enemy.id,
          amount: resolved.result.damageDone,
          damageType: DamageType.physical,
          killed: resolved.result.didKill);
      if (resolved.result.didKill) {
        final timer = await scheduledTimerRepository.getTimerForOwner(
            enemy.id, ScheduledTimerKind.enemyMove);
        if (timer != null) {
          await NotificationService().cancelEnemyAttackWarning(timer.id);
        }
        await scheduledTimerRepository.deleteTimersByOwnerId(enemy.id);
      }
    }
    return hurt;
  }

  // [amount] of health for [target] ("all": every living enemy in the
  // fight; "self": the healer; "boss": the fight's final boss), each up to
  // its max health. A modifier may block it (Living wood).
  Future<void> healSide(Enemy healer, Encounter encounter, int amount,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      {String target = 'all', double share = 0}) async {
    if (amount <= 0 && share <= 0) return;
    final repository = combatService.enemyRepository;
    final fight = await repository.getEnemiesByEncounterId(encounter.id);
    // "mostHurt": the other living enemy missing the most of its health
    // (by share), healed [share] of its max health (the Yeti's Mend).
    Enemy? mostHurt;
    if (target == 'mostHurt') {
      var lowest = 1.0;
      for (final ally in fight) {
        final data = enemyDataFor(ally);
        // Never a boss or mini-boss (the Witness's priest never heals the
        // Inquisitor).
        if (ally.id == healer.id ||
            ally.currentHealth <= 0 ||
            data == null ||
            data.role.isBoss) {
          continue;
        }
        final left = ally.currentHealth / data.health;
        if (left < lowest) {
          lowest = left;
          mostHurt = ally;
        }
      }
      if (mostHurt == null) return;
    }
    for (final ally in fight) {
      final data = enemyDataFor(ally);
      if (ally.currentHealth <= 0 || data == null) continue;
      if (target == 'mostHurt' && ally.id != mostHurt!.id) continue;
      if (target == 'self' && ally.id != healer.id) continue;
      if (target == 'boss' && data.role != EnemyRole.boss) continue;
      if (!await ZoneModifiers.canHeal(
          zoneModifierId, combatService.statusEffectService, ally.id)) {
        continue;
      }
      // Eclipse (the Citadel): every heal +50%.
      final gain = roundHalfToEven((share > 0 ? data.health * share : amount) *
          ZoneModifiers.healMultiplier(zoneModifierId));
      final healed = min(data.health, ally.currentHealth + gain);
      if (healed <= ally.currentHealth) continue;
      await repository.updateEnemy(ally.copyWith(currentHealth: healed));
      CombatEvents.record(CombatEventKind.heal,
          actorId: healer.id,
          targetId: ally.id,
          amount: healed - ally.currentHealth);
    }
  }

  // [count] of the zone's [enemyDataId] join the fight, each with its own
  // first attack armed from [at]. Never past maxEnemiesInFight.
  Future<int> summon(
      String enemyDataId,
      int count,
      Encounter encounter,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      Random random,
      DateTime at) async {
    final repository = combatService.enemyRepository;
    var called = 0;
    for (var i = 0; i < count; i++) {
      final present = await repository.getEnemiesByEncounterId(encounter.id);
      final position = freePosition(present);
      if (position == null) return called;
      final probe = Enemy(
          id: const Uuid().v4(),
          enemyDataId: enemyDataId,
          encounterId: encounter.id,
          currentHealth: 0,
          position: position,
          isSummoned: true);
      final data = enemyDataFor(probe);
      if (data == null) return called;
      final add = probe.copyWith(currentHealth: data.health);
      await repository.insertEnemy(add);
      called++;
      if (data.attacks.isNotEmpty) {
        await scheduleNextMove(
            enemy: add,
            enemyData: data,
            encounter: encounter,
            from: at,
            random: random);
      }
    }
    return called;
  }

  // Brings a fallen [enemy] back from death (B11, "Return from death"):
  // at [share] of its max health (at least 1), in its own place if no
  // living enemy took it, otherwise the first free one (none: it stays
  // down). It comes back with nothing on it (statuses, rigged tricks,
  // every marker) and a fresh attack timer, as itself (an Elite stays an
  // Elite), shown Risen. [oneReturn] marks it, so it never returns again
  // this fight. It pays nothing the second time: a fight pays per enemy,
  // once. Returns whether it came back.
  Future<bool> returnFromDeath(Enemy enemy, EnemyData data, Encounter encounter,
      Random random, DateTime at,
      {required double share, bool oneReturn = true}) async {
    final repository = combatService.enemyRepository;
    final statuses = combatService.statusEffectService;
    final current = await repository.getEnemyById(enemy.id);
    if (current.currentHealth > 0) return false;
    final others = [
      for (final e in await repository.getEnemiesByEncounterId(encounter.id))
        if (e.id != enemy.id) e
    ];
    final ownPlaceTaken = others
        .any((e) => e.currentHealth > 0 && e.position == current.position);
    final position = ownPlaceTaken ? freePosition(others) : current.position;
    if (position == null) return false;
    for (final effect in await statuses.statusEffectRepository
        .getInstancesForOwner(enemy.id)) {
      await statuses.removeEffect(enemy.id, effect.effectType, now: at);
    }
    final returned = oneReturn ||
        await statuses.hasMarker(enemy.id, CombatMarkerType.returned);
    await statuses.combatMarkerRepository.deleteAllMarkersForOwner(enemy.id);
    if (returned) {
      await statuses.setMarker(enemy.id, CombatMarkerType.returned);
    }
    await statuses.setMarker(enemy.id, CombatMarkerType.risen);
    final back = current.copyWith(
        currentHealth: max(1, DamageFormula.roundHit(data.health * share)),
        position: position);
    await repository.updateEnemy(back);
    await scheduledTimerRepository.deleteTimersByOwnerId(enemy.id);
    if (data.attacks.isNotEmpty) {
      await scheduleNextMove(
          enemy: back,
          enemyData: data,
          encounter: encounter,
          from: at,
          random: random);
    }
    // (Its Risen marker records the event the log and recap show.)
    return true;
  }

  // A raise effect from [raiser] (Tomb of Whispers): up to [effect.count]
  // fallen enemies come back at [effect.strength]. With [effect.enemy],
  // only that zone enemy, outside the one-return rule, at most
  // [effect.limit] a fight (Raise Dead; a break's raise has no limit).
  // Without, the most recently fallen that haven't returned yet (the Grave
  // Priest's Raise, Toll the Bell). Returns how many came back.
  Future<int> raise(
      Enemy raiser,
      EnemyAttackEffect effect,
      Encounter encounter,
      EnemyData? Function(Enemy enemy) enemyDataFor,
      Random random,
      DateTime at) async {
    final statuses = combatService.statusEffectService;
    final named = effect.enemy;
    final made = effect.limit > 0
        ? (await statuses.getMarker(raiser.id, CombatMarkerType.raises))
                ?.stacks ??
            0
        : 0;
    final wanted = effect.limit > 0
        ? min(effect.count, effect.limit - made)
        : effect.count;
    if (wanted <= 0) return 0;
    final fallen = <Enemy, DateTime>{};
    for (final e in await combatService.enemyRepository
        .getEnemiesByEncounterId(encounter.id)) {
      if (e.id == raiser.id || e.currentHealth > 0) continue;
      if (named != null) {
        if (e.enemyDataId != named) continue;
      } else if (await statuses.hasMarker(e.id, CombatMarkerType.returned)) {
        continue;
      }
      fallen[e] =
          (await statuses.getMarker(e.id, CombatMarkerType.grave))?.setAt ?? at;
    }
    // The most recently fallen first.
    final order = fallen.keys.toList()
      ..sort((a, b) => fallen[b]!.compareTo(fallen[a]!));
    var raised = 0;
    for (final e in order) {
      if (raised >= wanted) break;
      final data = enemyDataFor(e);
      if (data == null) continue;
      if (await returnFromDeath(e, data, encounter, random, at,
          share: effect.strength, oneReturn: named == null)) {
        raised++;
      }
    }
    if (effect.limit > 0 && raised > 0) {
      await statuses.setMarker(raiser.id, CombatMarkerType.raises,
          stacks: made + raised);
    }
    return raised;
  }

  // The player's markers on an enemy that a Purge removes: everything a
  // build prepares on it (Openings, tricks, toxins, marks, stances' marks).
  static const purgeableMarkers = [
    CombatMarkerType.open,
    CombatMarkerType.rigged,
    CombatMarkerType.staggered,
    CombatMarkerType.dormantToxin,
    CombatMarkerType.lingeringCold,
    CombatMarkerType.absoluteZero,
    CombatMarkerType.goaded,
    CombatMarkerType.challengerMark,
    CombatMarkerType.deadline,
    CombatMarkerType.turncoat,
    CombatMarkerType.deadfall,
    CombatMarkerType.festering,
    CombatMarkerType.creeping,
    CombatMarkerType.neurotoxin,
    CombatMarkerType.deathMark,
  ];

  // The Inquisitor's Purge: every one of the player's statuses (Freeze
  // too, a plain removal) and markers on [enemyId].
  Future<void> _purge(String enemyId, DateTime at) async {
    final statuses = combatService.statusEffectService;
    for (final type in [...cleansable, StatusEffectType.freeze]) {
      if (!await statuses.has(enemyId, type)) continue;
      if (type == StatusEffectType.slow &&
          await ZoneModifiers.isStuckSlow(statuses, enemyId)) {
        continue;
      }
      await statuses.removeEffect(enemyId, type, now: at);
    }
    await statuses.combatMarkerRepository
        .deleteMarkersForOwnerOf(enemyId, purgeableMarkers);
  }

  // Removes up to [count] of the player's statuses from [enemyId], in
  // cleansable order.
  Future<void> _cleanse(String enemyId, int count, DateTime at) async {
    final statuses = combatService.statusEffectService;
    var left = count;
    for (final type in cleansable) {
      if (left <= 0) return;
      if (!await statuses.has(enemyId, type)) continue;
      // Stuck is the mud's, not a status you applied.
      if (type == StatusEffectType.slow &&
          await ZoneModifiers.isStuckSlow(statuses, enemyId)) {
        continue;
      }
      await statuses.removeEffect(enemyId, type, now: at);
      left--;
    }
  }

  // The attack's statuses on the player, once its hit has landed (not on
  // a block). Tenacity shortens them; Battle Trance keeps out DoTs and
  // Slow (applyDot / applySlow check it).
  Future<void> applyPlayerEffects({
    required EnemyAttackData attack,
    required String characterId,
    required Encounter encounter,
    required PlayerCombatStats playerCombatStats,
    required Random random,
    DateTime? now,
  }) async {
    final statuses = combatService.statusEffectService;
    final tenacity = playerCombatStats.tenacityMultiplier;
    for (final effect in attack.effects) {
      if (!effect.kind.onPlayer || !_rolls(effect, random)) continue;
      switch (effect.kind) {
        case EnemyAttackEffectKind.burn:
          await statuses.applyBurn(
              targetId: characterId,
              encounterId: encounter.id,
              tickDamage: effect.amount,
              exactTickDamage: effect.tickDamagePerStack(
                  StatusEffectService.tickIntervalFor(StatusEffectType.burn)),
              applicationDuration: effect.duration,
              stacks: effect.stacks,
              durationMultiplier: tenacity,
              targetIsPlayer: true,
              now: now);
          break;
        case EnemyAttackEffectKind.poison:
          await statuses.applyPoison(
              targetId: characterId,
              encounterId: encounter.id,
              tickDamage: effect.amount,
              exactTickDamage: effect.tickDamagePerStack(
                  StatusEffectService.tickIntervalFor(StatusEffectType.poison)),
              applicationDuration: effect.duration,
              stacks: effect.stacks,
              durationMultiplier: tenacity,
              targetIsPlayer: true,
              now: now);
          break;
        case EnemyAttackEffectKind.slow:
          await statuses.applySlow(
              targetId: characterId,
              encounterId: encounter.id,
              affectedTimerKind: ScheduledTimerKind.skillCooldown,
              duration: effect.duration,
              durationMultiplier: tenacity,
              now: now);
          break;
        case EnemyAttackEffectKind.rimefrost:
          await statuses.addRimefrost(characterId, effect.stacks, now: now);
          break;
        case EnemyAttackEffectKind.bury:
          await statuses.buryCooldowns(characterId, effect.duration, now: now);
          break;
        case EnemyAttackEffectKind.unmake:
          await statuses.unmakeSelfBuff(characterId, now: now);
          break;
        case EnemyAttackEffectKind.condemn:
        case EnemyAttackEffectKind.darken:
          await statuses.setMarker(
              characterId,
              effect.kind == EnemyAttackEffectKind.condemn
                  ? CombatMarkerType.condemned
                  : CombatMarkerType.eclipsed,
              stacks: max(1, effect.hours.round()),
              setAt: now ?? Clock.now());
          break;
        case EnemyAttackEffectKind.weakness:
          await statuses.applyWeakness(
              targetId: characterId,
              encounterId: encounter.id,
              damageType: effect.damageType ?? DamageType.physical,
              amount: effect.strength,
              duration: effect.duration,
              durationMultiplier: tenacity,
              now: now);
          break;
        default:
          break;
      }
    }
  }

  // Re-checks every living enemy's attack warning against the player as
  // they are now (B10: warn only for a hit that could kill, or an
  // Ultimate). Schedules the warning [attackWarningLeadTime] before the
  // attack, or cancels it. Halted (Frozen) timers get none.
  Future<void> refreshAttackWarnings({
    required Map<String, ScheduledTimer> attackTimersByEnemyId,
    required List<Enemy> enemies,
    required Character character,
    required PlayerCombatStats playerCombatStats,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    int zoneTier = 1,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final statuses = combatService.statusEffectService;
    final shield = (await statuses.statusEffectRepository
                .getInstance(character.id, StatusEffectType.shield))
            ?.magnitude
            .round() ??
        0;
    for (final enemy in enemies) {
      final timer = attackTimersByEnemyId[enemy.id];
      if (timer == null) continue;
      final enemyData = enemyDataFor(enemy);
      final base =
          enemyData?.attacks.firstWhereOrNull((a) => a.name == timer.payload);
      if (enemy.currentHealth <= 0 || base == null || timer.isPaused) {
        await NotificationService().cancelEnemyAttackWarning(timer.id);
        continue;
      }
      final attack = await withEnrage(enemy.id, base, data: enemyData);
      final predicted = predictedIncomingDamage(
        attack: attack,
        damageReduction: await attackDamageReduction(
            attack: attack,
            attackerId: enemy.id,
            defenderId: character.id,
            cap: playerCombatStats.damageReductionCap,
            venomPotency: playerCombatStats.venomPotency,
            controlledReduction:
                playerCombatStats.statModifierStats.controlledDamageReduction,
            livingEnemyIds:
                enemies.where((e) => e.currentHealth > 0).map((e) => e.id),
            hooks: hooks),
        playerArmor: StatusEffectService.effectiveArmor(playerCombatStats.armor,
            await statuses.weaknessAmount(character.id, DamageType.physical)),
        playerResist: playerCombatStats.resistFor(attack.damageType,
            weakness:
                await statuses.weaknessAmount(character.id, attack.damageType)),
        zoneTier: zoneTier,
      );
      if (shouldWarn(
          predictedDamage: predicted,
          currentHealth: character.currentHealth,
          shield: shield,
          isUltimate: attack.isUltimate)) {
        await NotificationService().scheduleEnemyAttackWarning(
          timer,
          leadTime: attackWarningLeadTime,
          title: attack.isUltimate
              ? '${enemyData!.name} is readying ${attack.name}'
              : 'Deadly attack incoming',
          body: attack.isUltimate
              ? 'Its Ultimate lands soon.'
              : "${enemyData!.name}'s next hit could knock you out.",
        );
      } else {
        await NotificationService().cancelEnemyAttackWarning(timer.id);
      }
    }
  }

  // Makes [enemyId]'s next attack [moveName], keeping its timing if one is
  // armed; otherwise its next armed attack will be (the nextMove marker).
  // A move it doesn't have is ignored.
  Future<void> queueMove(
      String enemyId, EnemyData enemyData, String moveName) async {
    if (enemyData.attacks.every((a) => a.name != moveName)) return;
    final timer = await scheduledTimerRepository.getTimerForOwner(
        enemyId, ScheduledTimerKind.enemyMove);
    if (timer != null) {
      await scheduledTimerRepository
          .updateTimer(timer.copyWith(payload: moveName));
    } else {
      await combatService.statusEffectService
          .setMarker(enemyId, CombatMarkerType.nextMove, refId: moveName);
    }
  }

  // The player's cast just hit [enemyIds] (each counted once): their
  // castHits markers go up, and traits that read them react (Riled).
  Future<void> noteCastHits({
    required Set<String> enemyIds,
    required Encounter encounter,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    Random? random,
  }) async {
    final statuses = combatService.statusEffectService;
    final enemies = await combatService.enemyRepository
        .getEnemiesByEncounterId(encounter.id);
    for (final enemy in enemies) {
      if (!enemyIds.contains(enemy.id) || enemy.currentHealth <= 0) continue;
      final data = enemyDataFor(enemy);
      if (data == null) continue;
      final hits =
          (await statuses.getMarker(enemy.id, CombatMarkerType.castHits))
                  ?.stacks ??
              0;
      await statuses.setMarker(enemy.id, CombatMarkerType.castHits,
          stacks: hits + 1);
      final hook = BossTraits.castHitHooks[data.traitId];
      if (hook == null) continue;
      await hook(BossTraitContext(
          engine: this,
          enemy: enemy,
          enemyData: data,
          encounter: encounter,
          enemies: enemies,
          enemyDataFor: enemyDataFor,
          random: random ?? Random(),
          at: Clock.now()));
    }
  }

  // The fight's standing rules after anything changed enemy health (a
  // cast, a tick, a reflection, an attack): call once a pass, after the
  // reconciles.
  // - **Breaks** (B11): a boss whose health has crossed one of its break
  //   shares fires that break at once, outside its timer; several crossed
  //   at once fire highest first. A boss killed outright fires none.
  // - **A final boss's death wins the fight** (B11): companions and
  //   summons still standing leave with it, paying nothing.
  // Returns whether any enemy changed.
  Future<bool> resolveFightRules({
    required Encounter encounter,
    required String characterId,
    required PlayerCombatStats playerCombatStats,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    Random? random,
    DateTime? now,
    String? zoneModifierId,
  }) async {
    if (zoneModifierId != null) {
      this.zoneModifierId = zoneModifierId;
      combatService.statusEffectService.zoneModifierId = zoneModifierId;
    }
    this.characterId = characterId;
    final at = now ?? Clock.now();
    final rolls = random ?? Random();
    final statuses = combatService.statusEffectService;
    final repository = combatService.enemyRepository;
    var changed = false;
    var enemies = await repository.getEnemiesByEncounterId(encounter.id);
    for (final enemy in enemies) {
      final data = enemyDataFor(enemy);
      if (data == null || data.breaks.isEmpty || enemy.currentHealth <= 0) {
        continue;
      }
      var fired =
          (await statuses.getMarker(enemy.id, CombatMarkerType.breaksFired))
                  ?.stacks ??
              0;
      while (fired < data.breaks.length) {
        final current = await repository.getEnemyById(enemy.id);
        final enemyBreak = data.breaks[fired];
        if (current.currentHealth <= 0 ||
            current.currentHealth > data.health * enemyBreak.at) {
          break;
        }
        fired++;
        await statuses.setMarker(enemy.id, CombatMarkerType.breaksFired,
            stacks: fired);
        await _fireBreak(enemyBreak, current, data, encounter,
            characterId: characterId,
            playerCombatStats: playerCombatStats,
            enemyDataFor: enemyDataFor,
            random: rolls,
            at: at);
        changed = true;
      }
    }

    // The tide's due for every living enemy, once per tide (Shattered
    // Coast).
    if (await ZoneModifiers.keepTide(
        this.zoneModifierId,
        statuses,
        await repository.getEnemiesByEncounterId(encounter.id),
        enemyDataFor,
        encounter.id,
        characterId,
        at)) {
      changed = true;
    }

    // The abyss pulls (Heart of the Abyss): every living enemy's next
    // attack lands 10 minutes after the pull, unless the pull came before
    // this fight began.
    final pull = await ZoneModifiers.takePull(
        this.zoneModifierId, statuses, characterId, at);
    if (pull != null && !pull.lastPull!.isBefore(encounter.createdAt)) {
      if (await _abyssPull(encounter, enemyDataFor,
          pull.lastPull!.add(ZoneModifiers.pullLands), at)) {
        changed = true;
      }
    }

    // A snowstorm blowing Slows the player, once per storm (Frostbound).
    if (await ZoneModifiers.keepSnowstorm(
        this.zoneModifierId, statuses, characterId, encounter.id, at)) {
      changed = true;
    }

    // A fallen Hollow Echo splits: its fragment takes its place, paying
    // the rest of the Echo's rewards (not a summon). Once per Echo.
    enemies = await repository.getEnemiesByEncounterId(encounter.id);
    if (!enemies.any((e) =>
        e.currentHealth <= 0 && enemyDataFor(e)?.role == EnemyRole.boss)) {
      for (final enemy in enemies) {
        final into = enemyDataFor(enemy)?.splitsInto;
        if (enemy.currentHealth > 0 ||
            into == null ||
            await statuses.hasMarker(enemy.id, CombatMarkerType.split)) {
          continue;
        }
        await statuses.setMarker(enemy.id, CombatMarkerType.split);
        if (await _split(enemy, into, encounter, enemyDataFor, rolls, at)) {
          changed = true;
        }
      }
    }

    // When each enemy fell (so a Raise finds the most recently fallen),
    // and Mindless dead's rises (Tomb of Whispers): a normal enemy or an
    // Elite, not a summon, that fell and hasn't returned yet rises once.
    // Nothing rises once the final boss is down.
    enemies = await repository.getEnemiesByEncounterId(encounter.id);
    final bossFell = enemies.any(
        (e) => e.currentHealth <= 0 && enemyDataFor(e)?.role == EnemyRole.boss);
    final rises = !bossFell && ZoneModifiers.raisesTheDead(this.zoneModifierId);
    for (final enemy in enemies) {
      if (enemy.currentHealth > 0) continue;
      if (!await statuses.hasMarker(enemy.id, CombatMarkerType.grave)) {
        await statuses.setMarker(enemy.id, CombatMarkerType.grave, setAt: at);
      }
      if (!rises || enemy.isSummoned) continue;
      final data = enemyDataFor(enemy);
      if (data == null ||
          (data.role != EnemyRole.normal && data.role != EnemyRole.elite) ||
          await statuses.hasMarker(enemy.id, CombatMarkerType.returned)) {
        continue;
      }
      if (await returnFromDeath(enemy, data, encounter, rolls, at,
          share: ZoneModifiers.riseShare)) {
        changed = true;
      }
    }

    // Each death, answered once by the living whose traits react to it
    // (Pack lunges, Alpha's Fury). Only in fights that have such a trait.
    enemies = await repository.getEnemiesByEncounterId(encounter.id);
    if (enemies.any((e) =>
        BossTraits.allyDeathHooks.containsKey(enemyDataFor(e)?.traitId))) {
      for (final fallen in enemies) {
        if (fallen.currentHealth > 0 ||
            await statuses.hasMarker(fallen.id, CombatMarkerType.fallen)) {
          continue;
        }
        await statuses.setMarker(fallen.id, CombatMarkerType.fallen);
        for (final ally
            in await repository.getEnemiesByEncounterId(encounter.id)) {
          final data = enemyDataFor(ally);
          final hook = BossTraits.allyDeathHooks[data?.traitId];
          if (hook == null || data == null || ally.currentHealth <= 0) {
            continue;
          }
          if (await hook(
              BossTraitContext(
                  engine: this,
                  enemy: ally,
                  enemyData: data,
                  encounter: encounter,
                  enemies: enemies,
                  enemyDataFor: enemyDataFor,
                  random: rolls,
                  at: at),
              fallen)) {
            changed = true;
          }
        }
      }
    }

    enemies = await repository.getEnemiesByEncounterId(encounter.id);
    for (final enemy in enemies) {
      final data = enemyDataFor(enemy);
      final hook = BossTraits.fightHooks[data?.traitId];
      if (hook == null || data == null || enemy.currentHealth <= 0) continue;
      if (await hook(BossTraitContext(
          engine: this,
          enemy: enemy,
          enemyData: data,
          encounter: encounter,
          enemies: enemies,
          enemyDataFor: enemyDataFor,
          random: rolls,
          at: at))) {
        changed = true;
      }
    }

    enemies = await repository.getEnemiesByEncounterId(encounter.id);
    final bossDown = enemies.any(
        (e) => e.currentHealth <= 0 && enemyDataFor(e)?.role == EnemyRole.boss);
    if (bossDown) {
      for (final enemy in enemies) {
        if (enemy.currentHealth <= 0) continue;
        await repository.updateEnemy(enemy.copyWith(currentHealth: 0));
        final timer = await scheduledTimerRepository.getTimerForOwner(
            enemy.id, ScheduledTimerKind.enemyMove);
        if (timer != null) {
          await NotificationService().cancelEnemyAttackWarning(timer.id);
        }
        await scheduledTimerRepository.deleteTimersByOwnerId(enemy.id);
        changed = true;
      }
    }
    return changed;
  }

  Future<void> _fireBreak(
      EnemyBreak enemyBreak, Enemy enemy, EnemyData data, Encounter encounter,
      {required String characterId,
      required PlayerCombatStats playerCombatStats,
      required EnemyData? Function(Enemy enemy) enemyDataFor,
      required Random random,
      required DateTime at}) async {
    CombatEvents.record(CombatEventKind.breakFired,
        actorId: enemy.id, targetId: characterId);
    final move = EnemyAttackData(
        name: enemyBreak.name,
        damage: 0,
        damageType: DamageType.physical,
        cooldown: 0,
        weight: 0,
        effects: enemyBreak.effects);
    await _applySelfEffects(move, enemy, data, encounter, random, at,
        enemyDataFor: enemyDataFor);
    // A break isn't an attack: its statuses on the player need no hit.
    await applyPlayerEffects(
        attack: move,
        characterId: characterId,
        encounter: encounter,
        playerCombatStats: playerCombatStats,
        random: random,
        now: at);
    if (enemyBreak.nextMove != null) {
      await queueMove(enemy.id, data, enemyBreak.nextMove!);
    }
    final hook = BossTraits.breakHooks[enemyBreak.hook];
    if (hook != null) {
      await hook(
          BossTraitContext(
              engine: this,
              enemy: enemy,
              enemyData: data,
              encounter: encounter,
              enemies: await combatService.enemyRepository
                  .getEnemiesByEncounterId(encounter.id),
              enemyDataFor: enemyDataFor,
              random: random,
              at: at),
          enemyBreak);
    }
  }

  // The replay engine: processes each living enemy's overdue ScheduledTimer
  // (nextTriggerAt has passed), applying damage and re-arming its next move
  // chained from `now` — not from the missed deadline. That cap is
  // deliberate: an enemy resolves at most one attack per reconcile() call
  // no matter how long the app was closed, so a missed day (or several)
  // costs exactly one hit rather than compounding every elapsed cooldown
  // cycle into a pile of damage the moment the player returns. It's also
  // what guarantees at most one ScheduledTimer — and so at most one
  // attack-incoming notification — is ever pending per enemy at a time.
  // Multiple simultaneously-overdue enemies are still each resolved, still
  // soonest-first via nextDueTimer(). Safe to call on every load — a no-op
  // when nothing is overdue.
  Future<ReconciliationResult> reconcile({
    required Encounter encounter,
    required Character character,
    required PlayerCombatStats playerCombatStats,
    required EnemyData? Function(Enemy enemy) enemyDataFor,
    int zoneTier = 1,
    Random? random,
    ClassCombatHooks hooks = ClassCombatHooks.none,
    String? zoneModifierId,
  }) async {
    if (zoneModifierId != null) {
      this.zoneModifierId = zoneModifierId;
      combatService.statusEffectService.zoneModifierId = zoneModifierId;
    }
    characterId = character.id;
    final enemiesById = {for (final e in encounter.enemies) e.id: e};
    // getTimersByEncounterId returns every kind sharing this encounter,
    // not just enemyMove (skillCooldown/statusEffect* timers are stored the
    // same way) — filter to the one kind this reconcile() actually knows
    // how to process. See ScheduledTimerKind's doc comment.
    var timers =
        (await scheduledTimerRepository.getTimersByEncounterId(encounter.id))
            .where((t) => t.kind == ScheduledTimerKind.enemyMove)
            .toList();
    var currentCharacter = character;
    var totalDamageDealt = 0;
    final now = Clock.now();
    // A regrowing Shield catches up before any hit lands.
    await combatService.statusEffectService.regrowShields(character.id,
        maxShield: playerCombatStats.shieldCap, now: now);
    // Time-driven class rules (Creeping Venom) catch up first.
    await hooks.catchUp(combatService, encounter.id);

    // Self-heals any living enemy with no timer at all — e.g. an encounter
    // already in progress when this feature shipped, so spawn-time
    // scheduling never ran for it. Scheduled from `now` since there's no
    // missed deadline to chain from.
    final ownedIds = timers.map((t) => t.ownerId).toSet();
    for (final enemy in encounter.enemies) {
      if (enemy.currentHealth <= 0 || ownedIds.contains(enemy.id)) continue;
      final enemyData = enemyDataFor(enemy);
      if (enemyData == null || enemyData.attacks.isEmpty) continue;
      final timer = await scheduleNextMove(
        enemy: enemy,
        enemyData: enemyData,
        encounter: encounter,
        from: now,
        random: random,
      );
      timers = [...timers, timer];
    }

    while (true) {
      final due = nextDueTimer(timers, now);
      if (due == null) break;
      final enemy = enemiesById[due.ownerId];
      timers = timers.where((t) => t.id != due.id).toList();
      // Events from this attack are stamped with when it was due.
      CombatEvents.eventTime =
          due.nextTriggerAt.isAfter(now) ? now : due.nextTriggerAt;

      if (enemy == null || enemy.currentHealth <= 0) {
        // Dead/missing enemies don't get to land a last hit from a stale
        // timer — just clear it (and any warning notification riding on it).
        await NotificationService().cancelEnemyAttackWarning(due.id);
        await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
        continue;
      }

      final enemyData = enemyDataFor(enemy);
      if (enemyData == null || enemyData.attacks.isEmpty) {
        await NotificationService().cancelEnemyAttackWarning(due.id);
        await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
        continue;
      }
      // An Enrage from an earlier attack makes this one hit harder.
      final attack = await withEnrage(
          enemy.id,
          enemyData.attacks.firstWhere(
            (a) => a.name == due.payload,
            orElse: () => enemyData.attacks.first,
          ),
          data: enemyData);
      // What held before this attack landed, for conditional effects
      // (Eruption's Shield if you were already Burning).
      final conditions = {
        if (await combatService.statusEffectService
            .has(currentCharacter.id, StatusEffectType.burn))
          'playerBurning',
      };

      // An Opening lasts until the enemy's next attack, however that
      // attack turns out. It's cleared before the outcome so a hit can
      // leave a fresh one (WarriorCombatHooks.onPlayerHit).
      if (hooks.clearsOpeningsOnAttack) {
        await combatService.statusEffectService
            .clearMarker(enemy.id, CombatMarkerType.open);
      }

      // An injected decider wins (tests); otherwise the class decides.
      final decider = decideAttack;
      final outcome = decider != null
          ? await decider(enemy, attack)
          : await hooks.decideAttack(combatService,
              attacker: enemy,
              attack: attack,
              enemies: enemiesById.values.toList(),
              encounterId: encounter.id);
      // Its attack puts an off-balance enemy back on its feet (Howling
      // wind). After the decision, so a Backfire still finds it off
      // balance from its last hit.
      await ZoneModifiers.clearOffBalance(
          zoneModifierId, combatService.statusEffectService, enemy.id);
      if (outcome == EnemyAttackOutcome.missed) {
        CombatEvents.record(CombatEventKind.miss,
            actorId: enemy.id,
            targetId: currentCharacter.id,
            damageType: attack.damageType);
      }
      if (outcome != EnemyAttackOutcome.hit) {
        // Missed or redirected: nothing reaches the player, but it still
        // counts as this enemy's attack. A redirect may have hurt or killed
        // another enemy, or the attacker itself (Backfire).
        for (final id in enemiesById.keys.toList()) {
          enemiesById[id] =
              await combatService.enemyRepository.getEnemyById(id);
        }
        final after = enemiesById[enemy.id]!;
        if (after.currentHealth <= 0) {
          await NotificationService().cancelEnemyAttackWarning(due.id);
          await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
          continue;
        }
        timers = [
          ...timers,
          await completeAttack(
              enemy: after,
              enemyData: enemyData,
              encounter: encounter,
              attack: attack,
              enemyDataFor: enemyDataFor,
              from: now,
              random: random,
              conditions: conditions),
        ];
        continue;
      }

      final damageReduction = await attackDamageReduction(
          attack: attack,
          attackerId: enemy.id,
          defenderId: currentCharacter.id,
          cap: playerCombatStats.damageReductionCap,
          venomPotency: playerCombatStats.venomPotency,
          controlledReduction:
              playerCombatStats.statModifierStats.controlledDamageReduction,
          livingEnemyIds: enemiesById.values
              .where((e) => e.currentHealth > 0)
              .map((e) => e.id),
          hooks: hooks);
      final damageResult = await combatService.applyEnemyAttackDamage(
          attack, currentCharacter, playerCombatStats,
          zoneTier: zoneTier,
          damageReduction: damageReduction,
          attackerId: enemy.id);
      currentCharacter = damageResult.character;
      totalDamageDealt += damageResult.damageDealt;
      // The attack's statuses on the player ride on the hit: a Block
      // stops the whole hit, statuses included.
      // A trait on a hit that landed (a Giantkin Slinger packs Stone skin).
      final onHit = BossTraits.hitPlayerHooks[enemyData.traitId];
      // A hit that landed leaves it off balance (Howling wind), before
      // the retaliation and reflection below.
      if (!damageResult.blocked) {
        await ZoneModifiers.markOffBalance(
            zoneModifierId, combatService.statusEffectService, enemy.id);
      }
      if (!damageResult.blocked && onHit != null) {
        await onHit(this, enemy, enemyData, encounter, enemyDataFor);
      }
      if (!damageResult.blocked && currentCharacter.currentHealth > 0) {
        await applyPlayerEffects(
            attack: attack,
            characterId: currentCharacter.id,
            encounter: encounter,
            playerCombatStats: playerCombatStats,
            random: random ?? Random(),
            now: now);
      }
      // A class's last stand (the Warrior's Unyielding), before anything
      // reacts to the hit.
      if (currentCharacter.currentHealth <= 0) {
        currentCharacter = await hooks.saveFromDeath(
                combatService.statusEffectService, currentCharacter) ??
            currentCharacter;
      }

      // The class's reaction to being hit (Hoarfrost Aegis, Shatterguard…).
      final hitOutcome = await hooks.onPlayerHit(
          combatService,
          PlayerHitEvent(
            attacker: enemy,
            character: currentCharacter,
            encounterId: encounter.id,
            damageTaken: damageResult.damageDealt,
            rawDamage: attack.damage,
            shieldAbsorbed: damageResult.shieldAbsorbed,
            shieldBroke: damageResult.shieldBroke,
            blocked: damageResult.blocked,
          ));
      if (hitOutcome.lifestealHeal > 0) {
        currentCharacter = await combatService.healCharacter(currentCharacter,
            hitOutcome.lifestealHeal, playerCombatStats.maxHealth);
      }
      if (hitOutcome.enemiesChanged) {
        for (final id in enemiesById.keys.toList()) {
          enemiesById[id] =
              await combatService.enemyRepository.getEnemyById(id);
        }
        if (enemiesById[enemy.id]!.currentHealth <= 0) {
          await NotificationService().cancelEnemyAttackWarning(due.id);
          await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
          continue;
        }
      }

      // Damage Reflection (B6): the attacker takes its share straight off
      // HP, ignoring its armor and resist. It's self-firing damage, so it
      // heals through lifesteal (B10). If that kills it, it doesn't get a
      // next move.
      if (damageResult.reflectedDamage > 0) {
        final resolved = CombatService.resolveDamageAgainstEnemy(
            await combatService.statusEffectService.takenBy(
                enemy.id,
                await ZoneModifiers.offBalanceDamage(
                    zoneModifierId,
                    combatService.statusEffectService,
                    enemy.id,
                    damageResult.reflectedDamage)),
            enemy,
            floor: await combatService.statusEffectService
                .healthFloor(enemy, enemyDataFor(enemy)));
        await combatService.enemyRepository.updateEnemy(resolved.updatedEnemy);
        await combatService.statusEffectService.noteDamage(
            enemy,
            enemyDataFor(enemy),
            DamageType.physical,
            resolved.result.damageDone);
        enemiesById[enemy.id] = resolved.updatedEnemy;
        CombatEvents.damage(
            cause: CombatEventCause.reflection,
            actorId: currentCharacter.id,
            targetId: enemy.id,
            amount: resolved.result.damageDone,
            damageType: DamageType.physical,
            killed: resolved.result.didKill);
        final heal = DamageFormula.lifestealFor(
            resolved.result.damageDone, playerCombatStats.lifeSteal,
            source: DamageSource.selfFiring);
        if (heal > 0) {
          currentCharacter = await combatService.healCharacter(
              currentCharacter, heal, playerCombatStats.maxHealth);
        }
        if (resolved.result.didKill) {
          await hooks.onEnemyKilled(
              combatService.statusEffectService, resolved.updatedEnemy);
          await NotificationService().cancelEnemyAttackWarning(due.id);
          await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
          continue;
        }
      }

      // Living wood: a hit that took the player's health heals its
      // attacker (not one fully absorbed, Blocked, missed or redirected).
      final healOnHit = ZoneModifiers.healOnHit(this.zoneModifierId);
      if (healOnHit > 0 && damageResult.damageDealt > 0) {
        await healSide(enemy, encounter, healOnHit, enemyDataFor,
            target: 'self');
      }

      // Chain from `now`, not the missed deadline — see the reconcile()
      // doc-comment. This is what caps the enemy to one resolved attack per
      // reconcile() call regardless of how overdue it was. completeAttack
      // also ends Staggered and Thawed (B10).
      final nextTimer = await completeAttack(
        enemy: enemy,
        enemyData: enemyData,
        encounter: encounter,
        attack: attack,
        enemyDataFor: enemyDataFor,
        from: now,
        random: random,
        conditions: conditions,
      );
      timers = [...timers, nextTimer];
    }

    // Rockfall (Cragspire): after the enemies' attacks, at most one fall.
    if (this.zoneModifierId == ZoneModifiers.rockfall &&
        currentCharacter.currentHealth > 0) {
      final fell = await ZoneModifiers.dueRockfall(
          combatService.statusEffectService, currentCharacter.id, now);
      if (fell != null) {
        CombatEvents.eventTime = fell.isAfter(now) ? now : fell;
        final before = currentCharacter.currentHealth;
        currentCharacter = await _landRockfall(currentCharacter,
            playerCombatStats, encounter, enemyDataFor, zoneTier);
        totalDamageDealt += before - currentCharacter.currentHealth;
      }
    }

    CombatEvents.eventTime = null;
    // A summon or a heal may have changed the fight: read the enemies and
    // their attack timers back.
    for (final enemy in await combatService.enemyRepository
        .getEnemiesByEncounterId(encounter.id)) {
      enemiesById[enemy.id] = enemy;
    }
    timers =
        (await scheduledTimerRepository.getTimersByEncounterId(encounter.id))
            .where((t) =>
                t.kind == ScheduledTimerKind.enemyMove &&
                (enemiesById[t.ownerId]?.currentHealth ?? 0) > 0)
            .toList();
    final timersByEnemyId = {for (final t in timers) t.ownerId: t};
    await refreshAttackWarnings(
      attackTimersByEnemyId: timersByEnemyId,
      enemies: enemiesById.values.toList(),
      character: currentCharacter,
      playerCombatStats: playerCombatStats,
      enemyDataFor: enemyDataFor,
      zoneTier: zoneTier,
      hooks: hooks,
    );

    return ReconciliationResult(
      character: currentCharacter,
      attackTimersByEnemyId: timersByEnemyId,
      totalDamageDealt: totalDamageDealt,
    );
  }
}
