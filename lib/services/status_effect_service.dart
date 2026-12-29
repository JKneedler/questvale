import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'dart:math';

import 'package:collection/collection.dart';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:questvale/data/models/quest_potion.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/combat_marker_repository.dart';
import 'package:questvale/data/repositories/enemy_repository.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/data/repositories/status_effect_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/damage_formula.dart';
import 'package:questvale/services/enemy_attack_scheduling_service.dart';
import 'package:questvale/services/boss_traits.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'package:questvale/helpers/clock.dart';

// Result of merging a new Burn application into whatever's already banked
// — see mergeBurnApplication's doc comment for the formula.
class BurnMergeResult {
  final int remainingMs;
  final int stacks;

  const BurnMergeResult({required this.remainingMs, required this.stacks});
}

// What StatusEffectService.reconcile did: the lifesteal the player's own
// DoT ticks earned (for the caller to heal), and the HP the player lost to
// enemy DoTs ticking on them.
class BurnDetonation {
  final int rawDamage;
  final int stacksDetonated;

  const BurnDetonation(
      {required this.rawDamage, required this.stacksDetonated});
}

class StatusReconcileResult {
  final int lifestealHeal;
  final int playerDamageTaken;

  const StatusReconcileResult(
      {this.lifestealHeal = 0, this.playerDamageTaken = 0});
}

// Result of resolving incoming damage against a shield — see
// resolveShieldAbsorption's doc comment.
class ShieldAbsorptionResult {
  final int absorbed;
  final int remainingShield;
  final int remainingDamage;

  const ShieldAbsorptionResult({
    required this.absorbed,
    required this.remainingShield,
    required this.remainingDamage,
  });
}

// Applies and reconciles status effects (Burn, Slow, Shield so far — see
// the vault's Status Effects note and the Skill System Foundations ticket,
// subtasks 3–4; Shield isn't itself in the vault's Status Effects note,
// which predates it — see applyShield's doc comment for that design call).
// Same split as every other service in this codebase: pure computation in
// static methods, unit testable without a database (see
// status_effect_service_test.dart); DB-touching orchestration on the
// instance.
//
// Deliberately depends on EnemyRepository/ScheduledTimerRepository/
// StatusEffectRepository directly rather than a full CombatService —
// CombatService owns a StatusEffectService (skills reach this through
// `combatService.statusEffectService`), so the reverse dependency would be
// circular. Damage math is shared with CombatService via the pure static
// CombatService.resolveDamageAgainstEnemy instead.
class StatusEffectService {
  // Burn's tick cadence — intrinsic to what "Burn" means (vault: "deals
  // damage every 30 minutes"), not a per-skill knob, so it lives here
  // rather than on Firebolt.
  static const burnTickInterval = Duration(minutes: 30);
  // Slow's rate multiplier — vault: "flat 50%, regardless of source or
  // tier". Same reasoning as burnTickInterval above.
  static const slowRateMultiplier = 0.5;
  // Poison and Burn share a tick cadence (vault: Status Effects, Poison).
  static const poisonTickInterval = Duration(minutes: 30);
  // Poison weakens its holder's attacks −2% per stack (draft), into the
  // damage-reduction pool (B10).
  static const poisonReductionPerStack = 0.02;
  // Exposed: +25% crit chance on the player's cast hits (draft, B10).
  static const exposedCritChanceBonus = 0.25;
  // A single Freeze lasts at most 12h in total from when it was first
  // applied, however often it's extended (B10).
  static const freezeTotalCap = Duration(hours: 12);
  // Whiteout's storm hits every 3h (vault: Blizzard's Mastery).
  static const whiteoutTickInterval = Duration(hours: 3);

  final Database db;
  // The zone data for an enemy, so applying a DoT can check immunity
  // (100% resist to its type blocks it). Null outside a quest: no
  // defenses.
  final EnemyData? Function(Enemy enemy)? enemyDataFor;
  late EnemyRepository enemyRepository;
  late CharacterRepository characterRepository;
  late ScheduledTimerRepository scheduledTimerRepository;
  late StatusEffectRepository statusEffectRepository;
  late CombatMarkerRepository combatMarkerRepository;

  StatusEffectService({required this.db, this.enemyDataFor}) {
    enemyRepository = EnemyRepository(db: db);
    combatMarkerRepository = CombatMarkerRepository(db: db);
    characterRepository = CharacterRepository(db: db);
    scheduledTimerRepository = ScheduledTimerRepository(db: db);
    statusEffectRepository = StatusEffectRepository(db: db);
  }

  // A composite owner id so one target can carry several different
  // ticking/expiring effects at once under ScheduledTimerRepository's
  // existing one-timer-per-(ownerId, kind) shape — same trick
  // CombatService.cooldownOwnerId uses for skill cooldowns.
  static String timerOwnerId(String targetId, StatusEffectType effectType) =>
      '$targetId:${effectType.name}';

  static String targetIdFromTimerOwnerId(String ownerId) =>
      ownerId.split(':').first;

  // The vault's Burn weighted-merge rule, verbatim:
  //   newRemaining = (oldRemaining × oldStacks + applicationDuration × newStacks) / (oldStacks + newStacks)
  //   newStackCount = oldStacks + newStacks
  // Degenerates correctly to a fresh full-duration application when
  // oldStacks is 0 (the oldRemaining×oldStacks term vanishes regardless of
  // oldRemaining's value) — callers don't need a separate fresh-vs-reapply
  // branch. Pure — no DB.
  //
  // Stack cap (vault: Status Effects, Burn): stacks past [stackCap] are
  // lost, and the merge uses only the stacks that fit — so a capped Burn
  // isn't refreshed by applications that add nothing.
  static BurnMergeResult mergeBurnApplication({
    required int oldRemainingMs,
    required int oldStacks,
    required int applicationDurationMs,
    required int newStacks,
    int stackCap = 10,
  }) {
    newStacks = min(newStacks, max(0, stackCap - oldStacks));
    final totalStacks = oldStacks + newStacks;
    if (totalStacks <= 0) {
      return const BurnMergeResult(remainingMs: 0, stacks: 0);
    }
    final remainingMs =
        ((oldRemainingMs * oldStacks) + (applicationDurationMs * newStacks)) ~/
            totalStacks;
    return BurnMergeResult(remainingMs: remainingMs, stacks: totalStacks);
  }

  // Builds (or re-arms, reusing `id`) the single recurring timer that
  // drives a target's Burn — its next tick fires at min(tick interval,
  // however much duration is left), so a Burn with less than 30 minutes
  // remaining ticks exactly once more, right at expiry, rather than
  // overshooting. Pure — no DB.
  static ScheduledTimer buildBurnTimer({
    required String targetId,
    required String encounterId,
    required int remainingMs,
    required DateTime now,
    required String id,
  }) =>
      buildDotTimer(
        effectType: StatusEffectType.burn,
        targetId: targetId,
        encounterId: encounterId,
        remainingMs: remainingMs,
        now: now,
        id: id,
      );

  // The tick interval of a ticking effect (both DoTs tick every 30 min).
  static Duration tickIntervalFor(StatusEffectType effectType) {
    switch (effectType) {
      case StatusEffectType.poison:
        return poisonTickInterval;
      case StatusEffectType.whiteout:
        return whiteoutTickInterval;
      default:
        return burnTickInterval;
    }
  }

  // The recurring tick timer for any stacking DoT (Burn, Poison). Pure.
  static ScheduledTimer buildDotTimer({
    required StatusEffectType effectType,
    required String targetId,
    required String encounterId,
    required int remainingMs,
    required DateTime now,
    required String id,
  }) {
    final msUntilNextTick =
        min(tickIntervalFor(effectType).inMilliseconds, remainingMs);
    return ScheduledTimer(
      id: id,
      ownerId: timerOwnerId(targetId, effectType),
      encounterId: encounterId,
      kind: ScheduledTimerKind.statusEffectTick,
      payload: effectType.name,
      remainingWorkMs: remainingMs,
      segmentStartedAt: now,
      currentRate: 1.0,
      nextTriggerAt: now.add(Duration(milliseconds: msUntilNextTick)),
      recurring: true,
    );
  }

  // Consumes as much of `shieldMagnitude` as it takes to cover
  // `incomingDamage`, down to 0, with any damage beyond that carrying
  // through untouched — the ticket's exact spec for how a shield mitigates
  // an attack. Pure — no DB.
  static ShieldAbsorptionResult resolveShieldAbsorption(
      int shieldMagnitude, int incomingDamage) {
    final absorbed = min(shieldMagnitude, incomingDamage);
    return ShieldAbsorptionResult(
      absorbed: absorbed,
      remainingShield: shieldMagnitude - absorbed,
      remainingDamage: incomingDamage - absorbed,
    );
  }

  // How much Poison weakens its holder's attacks: −2% per stack, grown by
  // the applier's Venom Potency % (B10). Goes into the damage-reduction
  // pool, which caps the total. Pure.
  static double poisonDamageReduction(int stacks, {double venomPotency = 0}) =>
      max(0, stacks) * poisonReductionPerStack * (1 + max(0.0, venomPotency));

  // A resist after Weakness: lowered by [weakness] points, then clamped to
  // the holder's range (−100%..75% for players, ..100% for enemies). Pure.
  static double effectiveResist(double baseResist, double weakness,
          {required bool isPlayer}) =>
      DamageFormula.clampResist(baseResist - max(0.0, weakness),
          isPlayer: isPlayer);

  // Armor after the Physical Weakness (Sunder): lowered by a %, floored at
  // 0 (B10). Pure.
  static double effectiveArmor(double armor, double sunder) =>
      max(0, armor * (1 - sunder.clamp(0.0, 1.0)));

  // Only immunity blocks a status (B10): a target at 100% resist to a
  // DoT's type can't be given it. Below that the DoT always lands. Pure.
  static bool blocksDot(double effectiveResist) => effectiveResist >= 1.0;

  // Weakness: one per type, strongest wins (B10). An equal or stronger new
  // application replaces the old one (amount and duration); a weaker one
  // does nothing. Pure.
  static bool weaknessReplaces(
          {required double? existingAmount, required double newAmount}) =>
      existingAmount == null || newAmount >= existingAmount;

  // Exposed: one per target, the longest duration wins (B10). Pure.
  static int exposedRemainingMs(
          {required int existingRemainingMs, required int newDurationMs}) =>
      max(existingRemainingMs, newDurationMs);

  // A status's duration after Status Duration (on enemies) or Tenacity (on
  // the player): [multiplier] from PlayerCombatStats.statusDurationMultiplier
  // or .tenacityMultiplier. Shield is never touched. Pure.
  static Duration scaledDuration(
      Duration base, StatusEffectType effectType, double multiplier) {
    if (!effectType.durationGearApplies) return base;
    return Duration(
        milliseconds: (base.inMilliseconds * max(0.0, multiplier)).round());
  }

  // Reapplying a chargeable status recharges it (B10): it holds the
  // application's charges (1; Twin Brand 2), never fewer than it had.
  // Statuses that don't carry charges stay at 0. Pure.
  static int rechargedCharges(StatusEffectType effectType,
      {required int existing, required int applied}) {
    if (!effectType.chargeable) return 0;
    return max(existing, max(0, applied));
  }

  // A Freeze's time left after adding [addMs] (a new application or an
  // extension), bounded so the Freeze never lasts past 12h from when it
  // was first applied. Pure.
  static int freezeRemainingMs({
    required DateTime firstAppliedAt,
    required DateTime now,
    required int currentRemainingMs,
    required int addMs,
  }) {
    final capLeft =
        firstAppliedAt.add(freezeTotalCap).difference(now).inMilliseconds;
    return max(0, min(currentRemainingMs + max(0, addMs), capLeft));
  }

  // A marker's stacks after adding [add], capped at [maxStacks]. Pure.
  static int addedMarkerStacks(
          {required int existing, required int add, required int maxStacks}) =>
      min(maxStacks, max(0, existing) + max(0, add));

  // The rate the strongest active rate modifier sets (B10: the single
  // strongest applies, Freeze overrides Slow). Pure.
  static double strongestRate({required bool frozen, required bool slowed}) {
    if (frozen) return 0;
    if (slowed) return slowRateMultiplier;
    return 1.0;
  }

  // One-shot expiry timer for a non-ticking effect (Slow, Shield so far).
  // Pure — no DB.
  static ScheduledTimer buildExpiryTimer({
    required String targetId,
    required StatusEffectType effectType,
    required String encounterId,
    required int durationMs,
    required DateTime now,
    required String id,
  }) {
    return ScheduledTimer(
      id: id,
      ownerId: timerOwnerId(targetId, effectType),
      encounterId: encounterId,
      kind: ScheduledTimerKind.statusEffectExpiry,
      payload: effectType.name,
      remainingWorkMs: durationMs,
      segmentStartedAt: now,
      currentRate: 1.0,
      nextTriggerAt: now.add(Duration(milliseconds: durationMs)),
      recurring: false,
    );
  }

  // Firebolt's reference case — rolls a Burn application onto `targetId`,
  // merging into whatever's already banked per the vault's weighted-merge
  // rule. `tickDamage` is the caster's already-resolved flat
  // per-stack-per-tick damage (steps 1–3, snapshotted at cast time). Returns
  // false when the target is immune to Fire (B10) and nothing landed.
  // The fight's zone modifier, for rules that size or flip statuses
  // (Heat). Set by CombatService from its zone and by the scheduling
  // service's reconcile.
  String? zoneModifierId;

  // A snowstorm is blowing over this cast (Frostbound Expanse): the
  // player's Burns tick +50%. Set by CombatService.castSkill for the cast.
  bool stormBurn = false;

  double? _heated(int tickDamage, double? exactTickDamage,
      {bool byPlayer = false}) {
    final multiplier = ZoneModifiers.burnTickMultiplier(zoneModifierId) *
        (byPlayer && stormBurn ? ZoneModifiers.stormFire : 1.0);
    if (multiplier == 1) return exactTickDamage;
    return (exactTickDamage ?? tickDamage.toDouble()) * multiplier;
  }

  double get frozenTaken => ZoneModifiers.frozenTaken(zoneModifierId);

  Future<bool> applyBurn({
    required String targetId,
    required String encounterId,
    required int tickDamage,
    double? exactTickDamage,
    required Duration applicationDuration,
    int stacks = 1,
    int? stackCap,
    double durationMultiplier = 1.0,
    bool targetIsPlayer = false,
    int charges = 1,
    DateTime? now,
  }) =>
      applyDot(
        effectType: StatusEffectType.burn,
        charges: charges,
        targetId: targetId,
        encounterId: encounterId,
        tickDamage: tickDamage,
        // Heat (Ember Caverns): every Burn ticks 50% harder, sized now.
        // A snowstorm sizes the player's Burns +50% (Frostbound).
        exactTickDamage:
            _heated(tickDamage, exactTickDamage, byPlayer: !targetIsPlayer),
        applicationDuration: applicationDuration,
        stacks: stacks,
        stackCap: stackCap,
        durationMultiplier: durationMultiplier,
        targetIsPlayer: targetIsPlayer,
        now: now,
      );

  // Poison (B9/B10): built exactly like Burn — weighted merge, 30-minute
  // ticks, cap 10 (15 with Pandemic, via [stackCap]) — and its holder's
  // attacks are weakened −2% per stack (see damageReductionSources).
  // Enemies can Poison the player too ([targetIsPlayer]); it's symmetric.
  // Returns false when the target is immune to Poison.
  Future<bool> applyPoison({
    required String targetId,
    required String encounterId,
    required int tickDamage,
    double? exactTickDamage,
    required Duration applicationDuration,
    int stacks = 1,
    int? stackCap,
    double durationMultiplier = 1.0,
    bool targetIsPlayer = false,
    DateTime? now,
  }) =>
      applyDot(
        effectType: StatusEffectType.poison,
        targetId: targetId,
        encounterId: encounterId,
        tickDamage: tickDamage,
        exactTickDamage: exactTickDamage,
        applicationDuration: applicationDuration,
        stacks: stacks,
        stackCap: stackCap,
        durationMultiplier: durationMultiplier,
        targetIsPlayer: targetIsPlayer,
        now: now,
      );

  // Any stacking DoT: checks immunity (an enemy at 100% resist to the
  // DoT's type, after Weakness, can't be given it — B10; players are never
  // immune through resist), scales the duration ([durationMultiplier]:
  // Status Duration on enemies, Tenacity on the player), then
  // weighted-merges [stacks] into the existing instance. A chargeable DoT
  // (Burn) is recharged to [charges].
  Future<bool> applyDot({
    required StatusEffectType effectType,
    required String targetId,
    required String encounterId,
    required int tickDamage,
    double? exactTickDamage,
    required Duration applicationDuration,
    int stacks = 1,
    int? stackCap,
    double durationMultiplier = 1.0,
    bool targetIsPlayer = false,
    int charges = 1,
    DateTime? now,
  }) async {
    assert(effectType.ticks, '$effectType is not a DoT');
    if (!targetIsPlayer && await isImmuneToDot(targetId, effectType)) {
      return false;
    }
    if (await inBattleTrance(targetId)) return false;
    final at = now ?? Clock.now();
    final existingInstance =
        await statusEffectRepository.getInstance(targetId, effectType);
    final ownerId = timerOwnerId(targetId, effectType);
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.statusEffectTick);

    // recomputeSegment (not just reading remainingWorkMs off the stale
    // row) accounts for however much of the current tick has already
    // elapsed — same engine EnemyAttackSchedulingService uses for enemy
    // moves, reused rather than reimplemented.
    final oldRemainingMs = existingTimer == null
        ? 0
        : EnemyAttackSchedulingService.recomputeSegment(
                timer: existingTimer, newRate: 1.0, at: at)
            .remainingWorkMs;

    final merged = mergeBurnApplication(
      oldRemainingMs: oldRemainingMs,
      oldStacks: existingInstance?.stacks ?? 0,
      applicationDurationMs:
          scaledDuration(applicationDuration, effectType, durationMultiplier)
              .inMilliseconds,
      newStacks: stacks,
      stackCap: stackCap ?? effectType.stackCap,
    );

    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: effectType,
      stacks: merged.stacks,
      magnitude: exactTickDamage ?? tickDamage.toDouble(),
      charges: rechargedCharges(effectType,
          existing: existingInstance?.charges ?? 0, applied: charges),
    ));

    final timer = buildDotTimer(
      effectType: effectType,
      targetId: targetId,
      encounterId: encounterId,
      remainingMs: merged.remainingMs,
      now: at,
      id: existingTimer?.id ?? const Uuid().v4(),
    );
    if (existingTimer != null) {
      await scheduledTimerRepository.updateTimer(timer);
    } else {
      await scheduledTimerRepository.insertTimer(timer);
    }
    return true;
  }

  // Resets [targetId]'s [effectType] DoT to [duration] from now (Fester),
  // keeping its stacks and tick size. False when it has none.
  Future<bool> resetDotDuration({
    required String targetId,
    required StatusEffectType effectType,
    required String encounterId,
    required Duration duration,
    DateTime? now,
  }) async {
    final at = now ?? Clock.now();
    final instance =
        await statusEffectRepository.getInstance(targetId, effectType);
    final existing = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, effectType),
        ScheduledTimerKind.statusEffectTick);
    if (instance == null || existing == null) return false;
    await scheduledTimerRepository.updateTimer(buildDotTimer(
      effectType: effectType,
      targetId: targetId,
      encounterId: encounterId,
      remainingMs: duration.inMilliseconds,
      now: at,
      id: existing.id,
    ));
    return true;
  }

  // Typed Weakness (B10): lowers [damageType]'s resist by [amount] points
  // (Fire, Poison; floor −100%), or Armor by [amount] as a fraction
  // (Physical — Sunder; floor 0). One per type, strongest wins: an equal
  // or stronger application replaces the old one's amount and duration, a
  // weaker one does nothing. Returns whether it landed. There's no Ice
  // form; asking for one returns false.
  Future<bool> applyWeakness({
    required String targetId,
    required String encounterId,
    required DamageType damageType,
    required double amount,
    required Duration duration,
    double durationMultiplier = 1.0,
    DateTime? now,
  }) async {
    final effectType = StatusEffectType.weaknessFor(damageType);
    if (effectType == null || amount <= 0) return false;
    final existing =
        await statusEffectRepository.getInstance(targetId, effectType);
    if (!weaknessReplaces(
        existingAmount: existing?.magnitude, newAmount: amount)) {
      return false;
    }
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: effectType,
      stacks: 1,
      magnitude: amount,
    ));
    await _armExpiry(targetId, effectType, encounterId,
        scaledDuration(duration, effectType, durationMultiplier), now);
    return true;
  }

  // Exposed (B10): the player's cast hits on the target get +25% crit
  // chance, and an ambush on it always crits. One per target; reapplying
  // keeps the longer of what's left and the new duration.
  Future<void> applyExposed({
    required String targetId,
    required String encounterId,
    required Duration duration,
    double durationMultiplier = 1.0,
    DateTime? now,
  }) async {
    final at = now ?? Clock.now();
    final effectType = StatusEffectType.exposed;
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, effectType),
        ScheduledTimerKind.statusEffectExpiry);
    final remainingMs = exposedRemainingMs(
      existingRemainingMs: existingTimer?.remainingAt(at).inMilliseconds ?? 0,
      newDurationMs: scaledDuration(duration, effectType, durationMultiplier)
          .inMilliseconds,
    );
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: effectType,
      stacks: 1,
      magnitude: exposedCritChanceBonus,
    ));
    await _armExpiry(targetId, effectType, encounterId,
        Duration(milliseconds: remainingMs), at);
  }

  // A self-buff on the caster (Hoarfrost Aegis, Cadence, Frostfire
  // Ascendance): one per kind, reapplying refreshes it to [duration].
  // [magnitude] is the buff's own number, if it has one. Status Duration
  // and Tenacity never touch it.
  Future<void> applySelfBuff({
    required String targetId,
    required String encounterId,
    required StatusEffectType buff,
    required Duration duration,
    double magnitude = 0,
    int stacks = 1,
    DateTime? now,
  }) async {
    assert(buff.isSelfBuff, '$buff is not a self-buff');
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: buff,
      stacks: stacks,
      magnitude: magnitude,
    ));
    await _armExpiry(targetId, buff, encounterId, duration, now);
  }

  // Battle Trance (the Warrior's Second Wind Mastery): no new DoTs or Slow
  // land on [targetId] while it lasts.
  Future<bool> inBattleTrance(String targetId) async =>
      await statusEffectRepository.getInstance(
          targetId, StatusEffectType.battleTrance) !=
      null;

  // The +% damage [ownerId]'s own self-buffs add to every hit's pool (War
  // Cry with its Rising Fury stacks, Challenger's Mark; later Frenzy and
  // Momentum). One line, read once per cast.
  Future<double> selfBuffDamageBonus(String ownerId) async {
    // A Shrine's Might joins the same line.
    var total = await blessingOf(ownerId) == ShrineBlessing.might
        ? ShrineBlessing.mightDamage
        : 0.0;
    // So do the running misc potions' (C3).
    total += (await potionBonusesOf(ownerId)).damage;
    for (final buff in damageSelfBuffs) {
      final instance = await statusEffectRepository.getInstance(ownerId, buff);
      total += instance?.magnitude ?? 0;
    }
    return total;
  }

  // Self-buffs whose magnitude is a +% damage line.
  static const damageSelfBuffs = [
    StatusEffectType.warCry,
    StatusEffectType.challengersMark,
    StatusEffectType.momentum,
    StatusEffectType.frenzy,
  ];

  // Self-buffs that regrow the player's Shield every whole hour they last
  // (Aegis Rebound; the Warrior's Unbreakable later), and how long each
  // lasts. Magnitude = HP per hour, stacks = hours already paid.
  static const shieldRegrowths = {
    StatusEffectType.aegisRebound: Duration(hours: 6),
    StatusEffectType.unbreakable: Duration(hours: 12),
  };
  static const regrownShieldDuration = Duration(hours: 12);

  // Whole hours of regrowth due [at], for a buff that started at [start]
  // and lasts [total]. Pure.
  static int regrowHoursDue(DateTime start, DateTime at, Duration total) =>
      at.difference(start).inHours.clamp(0, total.inHours).toInt();

  // Pays every regrowth hour that has passed since the last call, capped
  // at [maxShield]. Runs before anything resolves in a reconcile, so time
  // away regrows the shield before the hits it would soak (and a buff that
  // ran out pays its last hours before its expiry removes it).
  Future<void> regrowShields(String characterId,
      {required int maxShield, DateTime? now}) async {
    final at = now ?? Clock.now();
    for (final entry in shieldRegrowths.entries) {
      final buff =
          await statusEffectRepository.getInstance(characterId, entry.key);
      if (buff == null || buff.magnitude <= 0) continue;
      final timer = await scheduledTimerRepository.getTimerForOwner(
          timerOwnerId(characterId, entry.key),
          ScheduledTimerKind.statusEffectExpiry);
      if (timer == null) continue;
      final hours = regrowHoursDue(
          timer.nextTriggerAt.subtract(entry.value), at, entry.value);
      final owed = hours - buff.stacks;
      if (owed <= 0) continue;
      await statusEffectRepository.upsertInstance(buff.copyWith(stacks: hours));
      await applyShield(
        targetId: characterId,
        encounterId: timer.encounterId,
        magnitude: (buff.magnitude * owed).round(),
        duration: regrownShieldDuration,
        maxMagnitude: maxShield,
        now: at,
      );
    }
  }

  // Pushes [buff]'s end on [targetId] back by [extra] (Undying
  // Ascendance), storing [magnitude] on it. No-op without the buff.
  Future<bool> extendSelfBuff(
      String targetId, StatusEffectType buff, Duration extra,
      {double? magnitude, DateTime? now}) async {
    final at = now ?? Clock.now();
    final instance = await statusEffectRepository.getInstance(targetId, buff);
    final timer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, buff), ScheduledTimerKind.statusEffectExpiry);
    if (instance == null || timer == null) return false;
    if (magnitude != null) {
      await statusEffectRepository.upsertInstance(StatusEffectInstance(
        ownerId: targetId,
        effectType: buff,
        stacks: instance.stacks,
        magnitude: magnitude,
        charges: instance.charges,
      ));
    }
    await _armExpiry(
        targetId, buff, timer.encounterId, timer.remainingAt(at) + extra, at);
    return true;
  }

  // Combust's detonation (vault: Mage skill tree, Tier 3): the target's
  // Burn deals everything it had left at once, and ends — or, with
  // [keepShare] (Afterburn), keeps that share of its stacks (at least 1)
  // and keeps ticking. Returns the raw damage (already through steps 1–3
  // when the Burn was applied; the caller lands it), or null with no Burn.
  Future<BurnDetonation?> detonateBurn(String targetId,
      {double keepShare = 0, DateTime? now}) async {
    final at = now ?? Clock.now();
    final burn = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.burn);
    if (burn == null || burn.stacks <= 0) return null;
    final ownerId = timerOwnerId(targetId, StatusEffectType.burn);
    final timer = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.statusEffectTick);
    final remainingMs = timer == null
        ? 0
        : EnemyAttackSchedulingService.recomputeSegment(
                timer: timer, newRate: 1.0, at: at)
            .remainingWorkMs;
    final raw =
        burnRemainingDamage(burn.magnitude.round(), burn.stacks, remainingMs);
    final kept = keptStacks(burn.stacks, keepShare);
    if (kept <= 0) {
      await statusEffectRepository.deleteInstance(
          targetId, StatusEffectType.burn);
      await scheduledTimerRepository.deleteTimersByOwnerId(ownerId);
    } else {
      await statusEffectRepository.upsertInstance(burn.copyWith(stacks: kept));
    }
    return BurnDetonation(rawDamage: raw, stacksDetonated: burn.stacks);
  }

  // A Burn's damage still to come: every tick left (rounded up — the last
  // partial tick still lands) × stacks × per-stack tick. Pure.
  static int burnRemainingDamage(int tickDamage, int stacks, int remainingMs) {
    if (tickDamage <= 0 || stacks <= 0 || remainingMs <= 0) return 0;
    final interval = burnTickInterval.inMilliseconds;
    final ticks = (remainingMs + interval - 1) ~/ interval;
    return tickDamage * stacks * ticks;
  }

  // Stacks Afterburn leaves behind: [share] of [stacks], at least 1 when
  // the share is above 0. Pure.
  static int keptStacks(int stacks, double share) =>
      share <= 0 || stacks <= 0 ? 0 : max(1, (stacks * share).round());

  // Permafrost on a Slowed (not Frozen) target: adds [extra] to the
  // Slow's time left. Does nothing without a Slow.
  Future<bool> extendSlow({
    required String targetId,
    required Duration extra,
    DateTime? now,
  }) async {
    final at = now ?? Clock.now();
    final timer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, StatusEffectType.slow),
        ScheduledTimerKind.statusEffectExpiry);
    if (timer == null || !await has(targetId, StatusEffectType.slow)) {
      return false;
    }
    await _armExpiry(targetId, StatusEffectType.slow, timer.encounterId,
        timer.remainingAt(at) + extra, at);
    return true;
  }

  // Whether [targetId] holds [effectType] right now.
  Future<bool> has(String targetId, StatusEffectType effectType) async =>
      await statusEffectRepository.getInstance(targetId, effectType) != null;

  // Arms (or re-arms, keeping the row id) the one-shot expiry timer for a
  // non-ticking effect.
  Future<void> _armExpiry(String targetId, StatusEffectType effectType,
      String encounterId, Duration duration, DateTime? now) async {
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, effectType),
        ScheduledTimerKind.statusEffectExpiry);
    final timer = buildExpiryTimer(
      targetId: targetId,
      effectType: effectType,
      encounterId: encounterId,
      durationMs: duration.inMilliseconds,
      now: now ?? Clock.now(),
      id: existingTimer?.id ?? const Uuid().v4(),
    );
    if (existingTimer != null) {
      await scheduledTimerRepository.updateTimer(timer);
    } else {
      await scheduledTimerRepository.insertTimer(timer);
    }
  }

  // Whether an enemy can't be given [dotType]: its resist to the DoT's
  // damage type, after Weakness, is 100%.
  Future<bool> isImmuneToDot(String enemyId, StatusEffectType dotType) async {
    final damageType = dotType.damageType;
    if (damageType == null || enemyDataFor == null) return false;
    final enemy = await enemyRepository.getEnemyById(enemyId);
    final baseResist = (await liveDefenses(enemyId, enemyDataFor!(enemy)))
            ?.resistFor(damageType) ??
        0;
    return blocksDot(effectiveResist(
        baseResist, await weaknessAmount(enemyId, damageType),
        isPlayer: false));
  }

  // The Weakness on [targetId] against [damageType]: resist points for
  // Fire/Poison, the Armor fraction for Physical; 0 if none.
  Future<double> weaknessAmount(String targetId, DamageType damageType) async {
    final effectType = StatusEffectType.weaknessFor(damageType);
    if (effectType == null) return 0;
    return (await statusEffectRepository.getInstance(targetId, effectType))
            ?.magnitude ??
        0;
  }

  Future<bool> isExposed(String targetId) async =>
      await statusEffectRepository.getInstance(
          targetId, StatusEffectType.exposed) !=
      null;

  Future<int> poisonStacks(String targetId) async =>
      (await statusEffectRepository.getInstance(
              targetId, StatusEffectType.poison))
          ?.stacks ??
      0;

  // Frost Shard's reference case (see the ticket) — applies Slow to
  // `targetId`, halving the consumption rate of its `affectedTimerKind`
  // timer (enemyMove for an enemy target — Slow only ever targets enemies
  // so far, nothing casts it at a player yet) for `duration`. Reapplying
  // just refreshes the duration to a fresh full value — Slow doesn't stack
  // or weighted-merge like Burn (it's a flat, non-scaling rate modifier
  // per the vault, not a DoT).
  Future<void> applySlow({
    required String targetId,
    required String encounterId,
    required ScheduledTimerKind affectedTimerKind,
    required Duration duration,
    double durationMultiplier = 1.0,
    int charges = 1,
    DateTime? now,
  }) async {
    if (await inBattleTrance(targetId)) return;
    final at = now ?? Clock.now();
    duration =
        scaledDuration(duration, StatusEffectType.slow, durationMultiplier);
    final ownerId = timerOwnerId(targetId, StatusEffectType.slow);
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.statusEffectExpiry);
    final existingInstance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.slow);

    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: StatusEffectType.slow,
      stacks: 1,
      magnitude: slowRateMultiplier,
      charges: rechargedCharges(StatusEffectType.slow,
          existing: existingInstance?.charges ?? 0, applied: charges),
    ));

    final timer = buildExpiryTimer(
      targetId: targetId,
      effectType: StatusEffectType.slow,
      encounterId: encounterId,
      durationMs: duration.inMilliseconds,
      now: at,
      id: existingTimer?.id ?? const Uuid().v4(),
    );
    if (existingTimer != null) {
      await scheduledTimerRepository.updateTimer(timer);
    } else {
      await scheduledTimerRepository.insertTimer(timer);
    }

    await _setRate(
        targetId,
        affectedTimerKind,
        affectedTimerKind == ScheduledTimerKind.skillCooldown
            ? await cooldownRate(targetId)
            : await _strongestRateFor(targetId),
        at);
  }

  // How fast [characterId]'s skill cooldowns run: half speed while an
  // enemy has Slowed them (C6), else full.
  // Rimefrost (the Rimewyrm) multiplies with it: each stack 10% slower,
  // added, and the product never below ×0.25.
  Future<double> cooldownRate(String characterId) async {
    final slow = await has(characterId, StatusEffectType.slow)
        ? slowRateMultiplier
        : 1.0;
    final frost =
        (await getMarker(characterId, CombatMarkerType.rimefrost))?.stacks ?? 0;
    if (frost <= 0) return slow;
    return max(rimefrostFloor, slow * (1 - rimefrostPerStack * frost));
  }

  static const rimefrostPerStack = 0.10;
  static const rimefrostFloor = 0.25;

  // [delta] Rimefrost on [characterId] (up to 5, down to none), and the
  // cooldowns take the new rate.
  Future<void> addRimefrost(String characterId, int delta,
      {DateTime? now}) async {
    final held =
        (await getMarker(characterId, CombatMarkerType.rimefrost))?.stacks ?? 0;
    final next =
        (held + delta).clamp(0, CombatMarkerType.rimefrost.maxStacks).toInt();
    if (next == held) return;
    if (next == 0) {
      await clearMarker(characterId, CombatMarkerType.rimefrost);
    } else {
      await setMarker(characterId, CombatMarkerType.rimefrost, stacks: next);
    }
    await _setRate(characterId, ScheduledTimerKind.skillCooldown,
        await cooldownRate(characterId), now ?? Clock.now());
  }

  // Every running skill cooldown of [characterId] gets [extra] more work
  // left (Avalanche); a Slow then stretches it.
  Future<void> buryCooldowns(String characterId, Duration extra,
      {DateTime? now}) async {
    final at = now ?? Clock.now();
    final cooldowns = await scheduledTimerRepository
        .getSkillCooldownsForCharacter(characterId);
    for (final timer in cooldowns.values) {
      if (timer.isPaused) continue;
      final current = EnemyAttackSchedulingService.recomputeSegment(
          timer: timer, newRate: timer.currentRate, at: at);
      await scheduledTimerRepository.updateTimer(
          EnemyAttackSchedulingService.recomputeSegment(
              timer: current.copyWith(
                  remainingWorkMs:
                      current.remainingWorkMs + extra.inMilliseconds),
              newRate: current.currentRate,
              at: at));
    }
  }

  // A Slow or Freeze changed on [targetId]: its attack timer (an enemy)
  // or its skill cooldowns (the player) take the rate now in force.
  Future<void> _restoreRates(String targetId, DateTime at) async {
    await _setRate(targetId, ScheduledTimerKind.enemyMove,
        await _strongestRateFor(targetId), at);
    await _setRate(targetId, ScheduledTimerKind.skillCooldown,
        await cooldownRate(targetId), at);
  }

  // The rate the target's strongest active rate modifier sets right now.
  Future<double> _strongestRateFor(String targetId) async => strongestRate(
        frozen: await isFrozen(targetId),
        slowed: await statusEffectRepository.getInstance(
                targetId, StatusEffectType.slow) !=
            null,
      );

  // Freeze (enemy-only): halts the enemy's attack timer and makes it take
  // 25% less damage. Lockdown limits (B10): a Thawed enemy can't be Frozen
  // again until it attacks, and a single Freeze lasts at most 12h from
  // its first application, extensions included. Applying to an enemy
  // that's already Frozen extends it (and recharges it). Status Duration
  // applies via [durationMultiplier], still inside the 12h cap. Returns
  // false when it couldn't land (Thawed, or nothing left under the cap).
  Future<bool> applyFreeze({
    required String targetId,
    required String encounterId,
    required Duration duration,
    double durationMultiplier = 1.0,
    int charges = 1,
    DateTime? now,
  }) async {
    if (await hasMarker(targetId, CombatMarkerType.thawed)) return false;
    return _addFreezeTime(
      targetId: targetId,
      encounterId: encounterId,
      add:
          scaledDuration(duration, StatusEffectType.freeze, durationMultiplier),
      charges: charges,
      now: now,
    );
  }

  // Extends a Freeze that's already up (Permafrost, Endless Winter)
  // without recharging it; past the 12h cap the extra is lost. Does
  // nothing to an enemy that isn't Frozen.
  Future<bool> extendFreeze({
    required String targetId,
    required Duration extra,
    DateTime? now,
  }) async {
    final instance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.freeze);
    final timer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, StatusEffectType.freeze),
        ScheduledTimerKind.statusEffectExpiry);
    if (instance == null || timer == null) return false;
    return _addFreezeTime(
      targetId: targetId,
      encounterId: timer.encounterId,
      add: extra,
      charges: 0,
      now: now,
    );
  }

  Future<bool> _addFreezeTime({
    required String targetId,
    required String encounterId,
    required Duration add,
    required int charges,
    DateTime? now,
  }) async {
    final at = now ?? Clock.now();
    final existing = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.freeze);
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        timerOwnerId(targetId, StatusEffectType.freeze),
        ScheduledTimerKind.statusEffectExpiry);
    // The instance's magnitude holds when this Freeze was first applied
    // (ms since epoch), which the 12h cap counts from.
    final firstAppliedAt = existing == null
        ? at
        : DateTime.fromMillisecondsSinceEpoch(existing.magnitude.round());
    final remainingMs = freezeRemainingMs(
      firstAppliedAt: firstAppliedAt,
      now: at,
      currentRemainingMs: existingTimer?.remainingAt(at).inMilliseconds ?? 0,
      addMs: add.inMilliseconds,
    );
    if (remainingMs <= 0) return false;
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: StatusEffectType.freeze,
      stacks: 1,
      magnitude: firstAppliedAt.millisecondsSinceEpoch.toDouble(),
      charges: rechargedCharges(StatusEffectType.freeze,
          existing: existing?.charges ?? 0, applied: charges),
    ));
    await _armExpiry(targetId, StatusEffectType.freeze, encounterId,
        Duration(milliseconds: remainingMs), at);
    await _setRate(targetId, ScheduledTimerKind.enemyMove, 0, at);
    return true;
  }

  // Ends a Freeze early (Shatter). Like a Freeze running out, it leaves
  // the enemy Thawed and puts its timer back to the strongest remaining
  // rate.
  //
  // Returns the HP an Absolute Zero shatter removed (see _afterFreezeEnds).
  Future<int> endFreeze(String targetId,
      {DateTime? now,
      ClassCombatHooks hooks = ClassCombatHooks.none,
      double penetration = 0}) async {
    final at = now ?? Clock.now();
    final held = await frozenFor(targetId, now: at);
    if (held == null) return 0;
    await statusEffectRepository.deleteInstance(
        targetId, StatusEffectType.freeze);
    await scheduledTimerRepository
        .deleteTimersByOwnerId(timerOwnerId(targetId, StatusEffectType.freeze));
    return _afterFreezeEnds(targetId, at,
        held: held, hooks: hooks, penetration: penetration);
  }

  // Everything that follows a Freeze ending, by expiry or Shatter: the
  // enemy is Thawed and its timer goes back to the strongest remaining
  // rate. Then the Mage's Freeze riders (markers set when it was Frozen):
  // Rime Eternal leaves it Slowed (charged), and Absolute Zero shatters it
  // for its marker's raw Ice damage per hour × the hours it was Frozen, as
  // self-firing damage (no crit, no reactions). Returns the HP removed.
  Future<int> _afterFreezeEnds(String targetId, DateTime at,
      {Duration held = Duration.zero,
      ClassCombatHooks hooks = ClassCombatHooks.none,
      EnemyData? Function(Enemy enemy)? enemyDataFor,
      double penetration = 0}) async {
    await setMarker(targetId, CombatMarkerType.thawed);
    await _setRate(targetId, ScheduledTimerKind.enemyMove,
        await _strongestRateFor(targetId), at);

    var done = 0;
    final azMarker = await getMarker(targetId, CombatMarkerType.absoluteZero);
    final rime = await hasMarker(targetId, CombatMarkerType.rimeEternal);
    if (azMarker == null && !rime) return 0;
    final enemy = await enemyRepository.getEnemyById(targetId);
    if (azMarker != null) {
      await clearMarker(targetId, CombatMarkerType.absoluteZero);
      final raw = absoluteZeroShatter(azMarker.stacks, held);
      if (raw > 0 && enemy.currentHealth > 0) {
        final result = await _landSelfFiring(enemy, raw, DamageType.ice,
            enemyDataFor: enemyDataFor ?? this.enemyDataFor,
            penetration: penetration,
            cause: CombatEventCause.shatter);
        done = result.result.damageDone;
        if (result.result.didKill) {
          await hooks.onEnemyKilled(this, result.updatedEnemy);
        }
      }
    }
    if (rime) {
      await clearMarker(targetId, CombatMarkerType.rimeEternal);
      final alive = await enemyRepository.getEnemyById(targetId);
      if (alive.currentHealth > 0) {
        await applySlow(
          targetId: targetId,
          encounterId: enemy.encounterId,
          affectedTimerKind: ScheduledTimerKind.enemyMove,
          duration: rimeSlowDuration,
          now: at,
        );
      }
    }
    return done;
  }

  // Rime Eternal's Slow (Frost Shard's 8h).
  static const rimeSlowDuration = Duration(hours: 8);

  // Absolute Zero's thaw shatter: [rawPerHour] × hours Frozen. Pure.
  static double absoluteZeroShatter(int rawPerHour, Duration held) =>
      rawPerHour <= 0 ? 0 : rawPerHour * held.inMinutes / 60;

  // Lands [raw] self-firing damage of [damageType] on [enemy] (steps 4–6:
  // Armor or resist after Weakness, Freeze, rounding), with no shield or
  // lifesteal bookkeeping. Persists the enemy.
  Future<DamageResolution> _landSelfFiring(
    Enemy enemy,
    double raw,
    DamageType damageType, {
    EnemyData? Function(Enemy enemy)? enemyDataFor,
    int zoneTier = 1,
    double penetration = 0,
    CombatEventCause cause = CombatEventCause.selfFiring,
  }) async {
    final enemyData = await liveDefenses(enemy.id, enemyDataFor?.call(enemy));
    final damage = DamageFormula.landHit(
      raw,
      damageType,
      targetArmor: effectiveArmor(await liveArmor(enemy.id, enemyData),
          await weaknessAmount(enemy.id, DamageType.physical)),
      targetResist: effectiveResist(enemyData?.resistFor(damageType) ?? 0,
          await weaknessAmount(enemy.id, damageType),
          isPlayer: false),
      zoneTier: zoneTier,
      targetFrozen: await isFrozen(enemy.id),
      frozenTaken: frozenTaken,
      armorPenetration: penetration,
      resistPenetration: penetration,
    );
    final afterShield = await absorbDamage(
        enemy.id,
        await takenBy(
            enemy.id,
            // Retaliation on an off-balance enemy (Howling wind).
            cause == CombatEventCause.retaliation
                ? await ZoneModifiers.offBalanceDamage(
                    zoneModifierId, this, enemy.id, damage)
                : damage));
    final resolved = CombatService.resolveDamageAgainstEnemy(afterShield, enemy,
        floor: await healthFloor(enemy, enemyData));
    await enemyRepository.updateEnemy(resolved.updatedEnemy);
    await noteDamage(enemy, enemyData, damageType, resolved.result.damageDone);
    CombatEvents.damage(
        cause: cause,
        actorId: CombatEvents.characterId,
        targetId: enemy.id,
        amount: resolved.result.damageDone,
        absorbed: damage - afterShield,
        damageType: damageType,
        killed: resolved.result.didKill);
    return resolved;
  }

  // Self-firing Poison damage on [enemy] outside any cast or tick (Black
  // Death's burst): its Poison resist applies, using this service's
  // enemy data. Returns the resolution (didKill for the kill rules).
  Future<DamageResolution> landPoisonBurst(Enemy enemy, double raw) =>
      _landSelfFiring(enemy, raw, DamageType.poison,
          enemyDataFor: enemyDataFor, cause: CombatEventCause.burst);

  // "Chill it, then lock it" (vault: Mage skill tree): Freezes [targetId]
  // only if it's already Slowed — Ice Spike's rule. Thawed and the 12h cap
  // still apply (applyFreeze). Returns whether it Froze.
  Future<bool> freezeIfSlowed({
    required String targetId,
    required String encounterId,
    required Duration duration,
    double durationMultiplier = 1.0,
    int charges = 1,
    DateTime? now,
  }) async {
    final slowed = await statusEffectRepository.getInstance(
            targetId, StatusEffectType.slow) !=
        null;
    if (!slowed) return false;
    return applyFreeze(
      targetId: targetId,
      encounterId: encounterId,
      duration: duration,
      durationMultiplier: durationMultiplier,
      charges: charges,
      now: now,
    );
  }

  // How long [targetId]'s current Freeze has held, from its first
  // application (Glacial Patience, Absolute Zero's thaw shatter). Null
  // when it isn't Frozen.
  Future<Duration?> frozenFor(String targetId, {DateTime? now}) async {
    final instance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.freeze);
    if (instance == null) return null;
    return frozenDuration(instance, now ?? Clock.now());
  }

  // Pure: a Freeze instance stores its first-applied time in magnitude.
  static Duration frozenDuration(StatusEffectInstance freeze, DateTime now) {
    final first = DateTime.fromMillisecondsSinceEpoch(freeze.magnitude.round());
    final held = now.difference(first);
    return held.isNegative ? Duration.zero : held;
  }

  // Shatter (vault: Mage skill tree, a skill, never a general rule): if
  // [targetId] is Frozen, ends the Freeze (leaving it Thawed) and returns
  // how long it was Frozen, for the burst to scale from. Null when it
  // wasn't Frozen, so nothing shatters.
  Future<Duration?> shatterFreeze(String targetId,
      {DateTime? now,
      ClassCombatHooks hooks = ClassCombatHooks.none,
      double penetration = 0}) async {
    final at = now ?? Clock.now();
    final held = await frozenFor(targetId, now: at);
    if (held == null) return null;
    await endFreeze(targetId, now: at, hooks: hooks, penetration: penetration);
    return held;
  }

  // The enemies among [enemyIds] that hold [effectType] (Scorching Ray's
  // "every Burning enemy", Collapse's splash, Endless Winter).
  Future<List<String>> idsWith(
      Iterable<String> enemyIds, StatusEffectType effectType) async {
    final result = <String>[];
    for (final id in enemyIds) {
      if (await statusEffectRepository.getInstance(id, effectType) != null) {
        result.add(id);
      }
    }
    return result;
  }

  // Spends one charge of a charged status (a reaction using it). Returns
  // false if it isn't there or is already spent. The status keeps
  // working either way.
  Future<bool> spendCharge(String targetId, StatusEffectType effectType) async {
    final instance =
        await statusEffectRepository.getInstance(targetId, effectType);
    if (instance == null || !instance.isCharged) return false;
    await statusEffectRepository
        .upsertInstance(instance.copyWith(charges: instance.charges - 1));
    return true;
  }

  Future<bool> isCharged(String targetId, StatusEffectType effectType) async =>
      (await statusEffectRepository.getInstance(targetId, effectType))
          ?.isCharged ??
      false;

  // ---- Markers (no clock; set by one event, cleared by another) ----

  // Sets [markerType] on [ownerId] at exactly [stacks] (capped at its
  // max).
  Future<void> setMarker(String ownerId, CombatMarkerType markerType,
      {int stacks = 1, DateTime? setAt, String? refId}) async {
    await combatMarkerRepository.upsertMarker(CombatMarker(
        ownerId: ownerId,
        markerType: markerType,
        stacks: min(max(1, stacks), markerType.maxStacks),
        setAt: setAt,
        refId: refId));
  }

  // Adds [add] stacks (Open stacking at Warrior Tier 5, Dormant Toxin
  // ripening), capped at [maxStacks] (the marker's own max by default).
  Future<CombatMarker> addMarkerStacks(
      String ownerId, CombatMarkerType markerType,
      {int add = 1, int? maxStacks}) async {
    final existing =
        await combatMarkerRepository.getMarker(ownerId, markerType);
    final marker = CombatMarker(
      ownerId: ownerId,
      markerType: markerType,
      stacks: addedMarkerStacks(
          existing: existing?.stacks ?? 0,
          add: add,
          maxStacks: maxStacks ?? markerType.maxStacks),
    );
    await combatMarkerRepository.upsertMarker(marker);
    return marker;
  }

  Future<CombatMarker?> getMarker(
          String ownerId, CombatMarkerType markerType) =>
      combatMarkerRepository.getMarker(ownerId, markerType);

  Future<bool> hasMarker(String ownerId, CombatMarkerType markerType) async =>
      await combatMarkerRepository.getMarker(ownerId, markerType) != null;

  Future<List<CombatMarker>> markersFor(String ownerId) =>
      combatMarkerRepository.getMarkersForOwner(ownerId);

  // Spends one stack of a marker (a cast hit spending an Opening, an
  // attack springing a trick); the marker goes when its last stack does.
  // Returns false if it wasn't there.
  Future<bool> spendMarker(String ownerId, CombatMarkerType markerType) async {
    final marker = await combatMarkerRepository.getMarker(ownerId, markerType);
    if (marker == null) return false;
    if (marker.stacks <= 1) {
      await combatMarkerRepository.deleteMarker(ownerId, markerType);
    } else {
      await combatMarkerRepository
          .upsertMarker(marker.copyWith(stacks: marker.stacks - 1));
    }
    return true;
  }

  // Removes a marker outright (bursting a Dormant Toxin).
  Future<void> clearMarker(String ownerId, CombatMarkerType markerType) =>
      combatMarkerRepository.deleteMarker(ownerId, markerType);

  // Takes [effectType] off [targetId] outright, with no expiry side effects:
  // no Thawed, no Freeze riders, no last tick (the developer combat
  // editor's Clear). A Slow or Freeze gives the attack timer back its speed.
  Future<void> removeEffect(String targetId, StatusEffectType effectType,
      {DateTime? now}) async {
    await statusEffectRepository.deleteInstance(targetId, effectType);
    await scheduledTimerRepository
        .deleteTimersByOwnerId(timerOwnerId(targetId, effectType));
    if (effectType == StatusEffectType.freeze) {
      await combatMarkerRepository.deleteMarker(
          targetId, CombatMarkerType.absoluteZero);
      await combatMarkerRepository.deleteMarker(
          targetId, CombatMarkerType.rimeEternal);
    }
    if (effectType == StatusEffectType.slow ||
        effectType == StatusEffectType.freeze) {
      await _restoreRates(targetId, now ?? Clock.now());
    }
  }

  // [enemyId] just made an attack — however it turned out (B10: a
  // redirected, missed or forced attack still counts). Clears Staggered
  // and Thawed.
  Future<void> onEnemyAttacked(String enemyId) async {
    for (final type in CombatMarkerType.values) {
      if (type.clearedByOwnAttack) {
        await combatMarkerRepository.deleteMarker(enemyId, type);
      }
    }
  }

  // Frost Armor's (and Hoarfrost Burst's shield half's) reference case for
  // the Skill System Foundations ticket's subtask 4 — grants `targetId`
  // (always the caster; nothing shields an enemy) a shield absorbing up to
  // `magnitude` flat HP for `duration`. Reapplying while a shield is still
  // up ADDS to the remaining magnitude and refreshes the duration to a
  // fresh full value, rather than replacing it or weighted-merging like
  // Burn — this is a new design call (the vault's Status Effects note
  // predates shields and doesn't cover them), chosen because Frost Armor's
  // own cooldown (6h) is deliberately shorter than its shield's duration
  // (12h), so recasting onto an already-shielded caster to stack more
  // absorb before the old one runs out reads as the intended loop, not an
  // edge case to guard against.
  //
  // Capped at the holder's max HP ([maxMagnitude]; vault: Status Effects,
  // Shield), so recasting all day can't grow it without limit. Any
  // combatant can hold one, not just the player.
  Future<void> applyShield({
    required String targetId,
    required String encounterId,
    required int magnitude,
    required Duration duration,
    required int maxMagnitude,
    DateTime? now,
  }) async {
    if (magnitude <= 0) return;
    final at = now ?? Clock.now();
    final existingInstance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.shield);
    final ownerId = timerOwnerId(targetId, StatusEffectType.shield);
    final existingTimer = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.statusEffectExpiry);

    final newMagnitude = min((existingInstance?.magnitude ?? 0) + magnitude,
        maxMagnitude.toDouble());
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: targetId,
      effectType: StatusEffectType.shield,
      stacks: 1,
      magnitude: newMagnitude,
    ));

    final timer = buildExpiryTimer(
      targetId: targetId,
      effectType: StatusEffectType.shield,
      encounterId: encounterId,
      durationMs: duration.inMilliseconds,
      now: at,
      id: existingTimer?.id ?? const Uuid().v4(),
    );
    if (existingTimer != null) {
      await scheduledTimerRepository.updateTimer(timer);
    } else {
      await scheduledTimerRepository.insertTimer(timer);
    }
  }

  // Everyone who can carry a status effect in `encounter`: the player
  // (effects like Shield are keyed by the character id) and every enemy.
  // Pure — no DB.
  static List<String> effectOwnerIdsFor(
          Encounter encounter, String characterId) =>
      [characterId, ...encounter.enemies.map((enemy) => enemy.id)];

  // Deletes every StatusEffectInstance `encounter`'s participants carry.
  // Their expiry/tick timers are cleared separately by encounter id, but
  // the instances themselves aren't scoped to an encounter, so without this
  // a player Shield would outlive the fight and absorb damage forever.
  // The player's quest-long markers (Plague, a Shrine blessing) survive:
  // they're cleared when the quest ends, with [endingQuest] or
  // clearQuestMarkers.
  Future<void> clearEncounterEffects(Encounter encounter, String characterId,
      {bool endingQuest = false}) async {
    for (final ownerId in effectOwnerIdsFor(encounter, characterId)) {
      await statusEffectRepository.deleteAllInstancesForOwner(ownerId);
      if (ownerId == characterId && !endingQuest) {
        await combatMarkerRepository.deleteMarkersForOwnerExcept(
            ownerId, _questMarkers);
      } else {
        await combatMarkerRepository.deleteAllMarkersForOwner(ownerId);
      }
    }
  }

  static final _questMarkers =
      CombatMarkerType.values.where((t) => t.outlivesFight).toList();

  // Ends the player's quest-long markers (the quest is over, or a new one
  // starts and something was left behind).
  Future<void> clearQuestMarkers(String characterId) => combatMarkerRepository
      .deleteMarkersForOwnerOf(characterId, _questMarkers);

  // Enemy statuses a potion can cleanse off the player (C3): the DoTs,
  // Slow on cooldowns and the four Weaknesses. Rimefrost (a marker, no
  // clock) counts as one more, taken last.
  static const playerCleansable = [
    StatusEffectType.burn,
    StatusEffectType.poison,
    StatusEffectType.slow,
    StatusEffectType.weaknessFire,
    StatusEffectType.weaknessIce,
    StatusEffectType.weaknessPoison,
    StatusEffectType.weaknessPhysical,
  ];

  // A potion's cleanse on [characterId]: up to [count] enemy statuses
  // (null = every one), longest remaining first; [marks] also clears the
  // timed marks (Condemned, Eclipsed). Returns how many it removed.
  Future<int> cleansePlayer(String characterId,
      {int? count, bool marks = false, DateTime? now}) async {
    final at = now ?? Clock.now();
    final held = <StatusEffectType, DateTime?>{};
    for (final instance
        in await statusEffectRepository.getInstancesForOwner(characterId)) {
      if (!playerCleansable.contains(instance.effectType)) continue;
      final expiry = await scheduledTimerRepository.getTimerForOwner(
          timerOwnerId(characterId, instance.effectType),
          ScheduledTimerKind.statusEffectExpiry);
      held[instance.effectType] = expiry?.nextTriggerAt;
    }
    final order = held.keys.toList()
      ..sort((a, b) {
        final ea = held[a], eb = held[b];
        if (ea == null && eb == null) return 0;
        if (ea == null) return -1; // no clock: lasts until cleared
        if (eb == null) return 1;
        return eb.compareTo(ea);
      });
    var removed = 0;
    bool room() => count == null || removed < count;
    for (final type in order) {
      if (!room()) break;
      await removeEffect(characterId, type, now: at);
      removed++;
    }
    final rimefrost = await getMarker(characterId, CombatMarkerType.rimefrost);
    if (rimefrost != null && room()) {
      await addRimefrost(characterId, -rimefrost.stacks, now: at);
      removed++;
    }
    if (marks) {
      for (final mark in const [
        CombatMarkerType.condemned,
        CombatMarkerType.eclipsed
      ]) {
        if (await getMarker(characterId, mark) == null) continue;
        await clearMarker(characterId, mark);
        removed++;
      }
    }
    return removed;
  }

  // What [ownerId]'s running misc potions add (C3; none for an enemy or
  // outside a quest).
  Future<PotionBonuses> potionBonusesOf(String ownerId) async =>
      PotionBonuses.of(
          await PotionRepository(db: db).getRunningQuestPotions(ownerId));

  // The player's Shrine blessing and the fights it has left, or null
  // (vault: Quests/Overview, "Shrine Room").
  Future<ShrineBlessing?> blessingOf(String characterId) async {
    final marker = await getMarker(characterId, CombatMarkerType.blessing);
    return ShrineBlessing.byName(marker?.refId);
  }

  Future<int> blessingFightsLeft(String characterId) async =>
      (await getMarker(characterId, CombatMarkerType.blessing))?.stacks ?? 0;

  // Takes [blessing] for the next ShrineBlessing.fights fights, replacing
  // any blessing already held.
  Future<void> bless(String characterId, ShrineBlessing blessing) =>
      setMarker(characterId, CombatMarkerType.blessing,
          stacks: ShrineBlessing.fights, refId: blessing.name);

  // A fight was won: the blessing has one fight fewer, and goes at 0.
  Future<void> countDownBlessing(String characterId) =>
      spendMarker(characterId, CombatMarkerType.blessing);

  // The cooldown reduction a blessing adds (Haste), else 0.
  Future<double> blessingCooldownReduction(String characterId) async =>
      await blessingOf(characterId) == ShrineBlessing.haste
          ? ShrineBlessing.hasteCooldownReduction
          : 0;

  // The gold and exp a blessing adds to fights (Fortune), else 0.
  Future<double> blessingFightGain(String characterId) async =>
      await blessingOf(characterId) == ShrineBlessing.fortune
          ? ShrineBlessing.fortuneGain
          : 0;

  // Resolves `incomingDamage` against `targetId`'s active shield (if any),
  // returning however much gets through after absorption — CombatService.
  // applyEnemyAttackDamage calls this before touching the character's HP
  // at all. A depleted shield is cleared immediately here rather than
  // waiting for its expiry timer to fire — it's gone the moment it's used
  // up, not on a schedule.
  Future<int> absorbDamage(String targetId, int incomingDamage) async {
    if (incomingDamage <= 0) return incomingDamage;
    final instance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.shield);
    if (instance == null || instance.magnitude <= 0) return incomingDamage;

    final resolved =
        resolveShieldAbsorption(instance.magnitude.round(), incomingDamage);
    // On the Coast a hit eats an enemy's tide Shield first.
    if (zoneModifierId == ZoneModifiers.tide) {
      await ZoneModifiers.tideShieldHit(
          this, targetId, incomingDamage - resolved.remainingDamage);
    }
    if (resolved.remainingShield <= 0) {
      await statusEffectRepository.deleteInstance(
          targetId, StatusEffectType.shield);
      await scheduledTimerRepository.deleteTimersByOwnerId(
          timerOwnerId(targetId, StatusEffectType.shield));
    } else {
      await statusEffectRepository.upsertInstance(instance.copyWith(
        magnitude: resolved.remainingShield.toDouble(),
      ));
    }
    return resolved.remainingDamage;
  }

  // Applies `newRate` to whatever timer of `kind` the target currently
  // has, if any — scoped by ownerId AND kind, per the vault's Time-Based
  // Scheduling Engine note, so this only ever touches the one timer Slow
  // is actually meant to affect. A target with no such timer yet (e.g. an
  // enemy whose move hasn't been scheduled) is a silent no-op — nothing to
  // slow yet, but the StatusEffectInstance/expiry timer above still exist
  // so a later move-scheduling pass (or a future UI) can still see Slow is
  // active.
  Future<void> _setRate(String targetId, ScheduledTimerKind kind, double rate,
      DateTime at) async {
    if (kind == ScheduledTimerKind.skillCooldown) {
      // The player's cooldowns: every running one (paused ones, outside a
      // fight, pick the rate up when they resume).
      final cooldowns = await scheduledTimerRepository
          .getSkillCooldownsForCharacter(targetId);
      for (final timer in cooldowns.values) {
        if (timer.isPaused) continue;
        await scheduledTimerRepository.updateTimer(
            EnemyAttackSchedulingService.recomputeSegment(
                timer: timer, newRate: rate, at: at));
      }
      return;
    }
    final timer =
        await scheduledTimerRepository.getTimerForOwner(targetId, kind);
    if (timer == null) return;
    final updated = EnemyAttackSchedulingService.recomputeSegment(
        timer: timer, newRate: rate, at: at);
    await scheduledTimerRepository.updateTimer(updated);
  }

  // Processes every due statusEffectTick/statusEffectExpiry timer for this
  // encounter, oldest-first (reusing EnemyAttackSchedulingService's
  // kind-agnostic nextDueTimer picker rather than a second copy of that
  // math). Ticks resolve at most one tick per call, chained from `now`
  // rather than the missed deadline — same "don't punish time away"
  // reasoning EnemyAttackSchedulingService.reconcile documents for enemy
  // moves, applied here so a week-long absence doesn't return a stack of
  // catch-up Burn damage all at once.
  //
  // Each DoT tick (Burn, Poison) runs the hit's steps 4–6 when it lands
  // (B6): the target's resist % (after Weakness) or Armor (after Sunder)
  // at that moment, Freeze, then rounding. Ticks aren't shrunk by the
  // damage-reduction pool: their size was fixed at application.
  //
  // Enemy targets: [enemyDataFor] supplies defenses (falls back to the
  // service's own; none if both are null), [zoneTier] the Armor constant,
  // [penetration] the player's gear Penetration (read live), and
  // [lifeSteal] heals off each tick (self-firing damage).
  //
  // The player as target ([characterId], an enemy's DoT): the tick goes
  // through [playerCombatStats]'s Armor and resist (after Weakness on the
  // player), then the shield, then HP. Without [playerCombatStats] the
  // player has no defenses.
  Future<StatusReconcileResult> reconcile({
    required Encounter encounter,
    EnemyData? Function(Enemy enemy)? enemyDataFor,
    int zoneTier = 1,
    double lifeSteal = 0,
    double penetration = 0,
    String? characterId,
    PlayerCombatStats? playerCombatStats,
    DateTime? now,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    var lifestealHeal = 0;
    var playerDamageTaken = 0;
    final at = now ?? Clock.now();
    if (characterId != null && playerCombatStats != null) {
      await regrowShields(characterId,
          maxShield: playerCombatStats.shieldCap, now: at);
    }
    var timers =
        (await scheduledTimerRepository.getTimersByEncounterId(encounter.id))
            .where((t) =>
                t.kind == ScheduledTimerKind.statusEffectTick ||
                t.kind == ScheduledTimerKind.statusEffectExpiry)
            .toList();

    while (true) {
      final due = EnemyAttackSchedulingService.nextDueTimer(timers, at);
      if (due == null) break;
      timers = timers.where((t) => t.id != due.id).toList();
      // Events from this timer are stamped with when it was due.
      CombatEvents.eventTime =
          due.nextTriggerAt.isAfter(at) ? at : due.nextTriggerAt;

      if (due.kind == ScheduledTimerKind.statusEffectTick) {
        final targetId = targetIdFromTimerOwnerId(due.ownerId);
        if (_dotFor(due)?.isField ?? false) {
          final fieldDamage = await _resolveField(due, at,
              enemyDataFor: enemyDataFor ?? this.enemyDataFor,
              zoneTier: zoneTier,
              penetration: penetration,
              hooks: hooks);
          lifestealHeal += DamageFormula.lifestealFor(fieldDamage, lifeSteal,
              source: DamageSource.selfFiring);
          continue;
        }
        if (characterId != null && targetId == characterId) {
          playerDamageTaken += await _resolvePlayerTick(due, at,
              characterId: characterId,
              playerCombatStats: playerCombatStats,
              zoneTier: zoneTier,
              hooks: hooks);
          continue;
        }
        final damageDone = await _resolveTick(due, at,
            enemyDataFor: enemyDataFor ?? this.enemyDataFor,
            zoneTier: zoneTier,
            penetration: penetration,
            hooks: hooks);
        lifestealHeal += DamageFormula.lifestealFor(damageDone, lifeSteal,
            source: DamageSource.selfFiring);
      } else {
        final shattered = await _resolveExpiry(due, at,
            hooks: hooks,
            enemyDataFor: enemyDataFor ?? this.enemyDataFor,
            zoneTier: zoneTier,
            penetration: penetration);
        lifestealHeal += DamageFormula.lifestealFor(shattered, lifeSteal,
            source: DamageSource.selfFiring);
      }
    }
    CombatEvents.eventTime = null;
    return StatusReconcileResult(
        lifestealHeal: lifestealHeal, playerDamageTaken: playerDamageTaken);
  }

  // Every step-0 damage-reduction source for a hit from [attackerId] on
  // [defenderId] (vault: Combat Formulas, Incoming Hit Order step 0):
  // effects on the attacker that shrink its hits, and effects on the
  // defender that shrink hits it takes. The caller adds them into one
  // pool and caps it (DamageFormula.pooledDamageReduction). Each entry is
  // a fraction (0.2 = 20% less). Today: Poison on the attacker, −2% per
  // stack, grown by [venomPotency] (the Rogue's Venom Potency %, for
  // Poison the player put on an enemy; 0 when an enemy Poisoned the
  // player). Class self-buffs on the defender add theirs (C7/C10/C11).
  Future<List<double>> damageReductionSources({
    required String attackerId,
    required String defenderId,
    double venomPotency = 0,
  }) async {
    final stacks = await poisonStacks(attackerId);
    final lingeringCold =
        await getMarker(attackerId, CombatMarkerType.lingeringCold);
    final goaded = await getMarker(attackerId, CombatMarkerType.goaded);
    final neurotoxin = await getMarker(attackerId, CombatMarkerType.neurotoxin);
    final trick = await riggedTrick(attackerId);
    final potionReduction = (await potionBonusesOf(defenderId)).damageReduction;
    return [
      if (stacks > 0)
        poisonDamageReduction(stacks, venomPotency: venomPotency) *
            // Fester: the weakening doubles while it festers.
            (await isFestering(attackerId) ? 2 : 1),
      // Lingering Cold (Ice Spike's Mastery): the attacker's first attack
      // after its Freeze is weakened; the marker clears with that attack.
      if (lingeringCold != null) lingeringCold.stacks / 100,
      // Goad (Provoke's Mastery): the pulled attack is weakened; Rage
      // still counts its full size.
      if (goaded != null) goaded.stacks / 100,
      // Neurotoxin (Venom Storm's Mastery): the attack of an enemy left at
      // max Poison is weakened; the marker clears with that attack.
      if (neurotoxin != null) neurotoxin.stacks / 100,
      // A partial trick on the attacker (Tripwire half): the attack that
      // springs it is weakened (B10: partial tricks feed this pool).
      if (trick != null && trick.damageReduction > 0) trick.damageReduction,
      // A Shrine's Warding on the one being hit (only the player holds
      // blessings).
      if (await blessingOf(defenderId) == ShrineBlessing.warding)
        ShrineBlessing.wardingReduction,
      // The running misc potions' damage reduction (C3), into the same
      // pool under the same cap.
      if (potionReduction > 0) potionReduction,
    ];
  }

  // The trick [ownerId] is rigged with, or null (vault: Rogue skill tree,
  // Tricks; the Rigged marker's stacks hold the trick's code).
  Future<RogueTrick?> riggedTrick(String ownerId) async {
    final marker = await getMarker(ownerId, CombatMarkerType.rigged);
    return marker == null ? null : RogueTrick.fromStacks(marker.stacks);
  }

  // Rigs [ownerId] with [trick], replacing any trick already on it (one
  // per enemy).
  // [extra] is the trick's own number (RogueTrick.stacksWith).
  // A fresh rig clears Overflow's re-armed mark ([rearmed] keeps it set:
  // the re-arm itself).
  Future<void> rig(String ownerId, RogueTrick trick,
      {int extra = 0, bool rearmed = false}) async {
    await setMarker(ownerId, CombatMarkerType.rigged,
        stacks: trick.stacksWith(extra: extra));
    if (rearmed) {
      await setMarker(ownerId, CombatMarkerType.rearmed);
    } else {
      await clearMarker(ownerId, CombatMarkerType.rearmed);
    }
  }

  // Adds [stacks] to [targetId]'s existing [effectType] DoT, up to
  // [stackCap], leaving its tick size and duration alone (Creeping
  // Venom). Returns the stacks added.
  Future<int> addDotStacks(
      String targetId, StatusEffectType effectType, int stacks,
      {int? stackCap}) async {
    final instance =
        await statusEffectRepository.getInstance(targetId, effectType);
    if (instance == null || stacks <= 0) return 0;
    final cap = stackCap ?? effectType.stackCap;
    final after = (instance.stacks + stacks).clamp(instance.stacks, cap);
    if (after == instance.stacks) return 0;
    await statusEffectRepository
        .upsertInstance(instance.copyWith(stacks: after.toInt()));
    return after.toInt() - instance.stacks;
  }

  // Whether [ownerId]'s Poison is Festering now (Fester: its attack
  // weakening doubles until setAt + stacks hours).
  Future<bool> isFestering(String ownerId, {DateTime? now}) async =>
      festeringActive(await getMarker(ownerId, CombatMarkerType.festering),
          now ?? Clock.now());

  // Whether a festering [marker] still holds at [now] (an ended one stays
  // saved until Fester is cast again, so the UI checks this too).
  static bool festeringActive(CombatMarker? marker, DateTime now) =>
      timedMarkerActive(marker, now);

  // Whether a marker that lasts until setAt + stacks hours (Festering, a
  // Death Mark, Plague) still holds at [now].
  static bool timedMarkerActive(CombatMarker? marker, DateTime now) {
    final since = marker?.setAt;
    if (marker == null || since == null) return false;
    return now.isBefore(since.add(Duration(hours: marker.stacks)));
  }

  // Whether [targetId] is Frozen right now (takes 25% less damage, attack
  // timer halted).
  // An enemy's defenses now (Armor, resists): its data's, unless its trait
  // changes them mid-fight (Granitemaw's Stone skin, Forgeheart's shell;
  // BossTraits.defenseShapers). Used wherever an enemy's defenses count.
  Future<EnemyData?> liveDefenses(String enemyId, EnemyData? data) async {
    if (data == null) return null;
    final shaper = BossTraits.defenseShapers[data.traitId];
    if (shaper == null) return data;
    return shaper(this, enemyId, data);
  }

  Future<double> liveArmor(String enemyId, EnemyData? data) async =>
      ((await liveDefenses(enemyId, data))?.armor ?? 0).toDouble();

  Future<EnemyData?> withLiveArmor(String enemyId, EnemyData? data) =>
      liveDefenses(enemyId, data);

  // An enemy's damage-taken multiplier beyond Freeze (a damage-taken rule
  // like Freeze's, not the damage-reduction pool): the Crystal Spriggan's
  // Pixie light (×0.5 while a pixie lives; the pixieLight marker).
  // The marker's refId names the companion that lights it; it holds only
  // while one of them still lives in the target's fight.
  Future<double> damageTakenMultiplier(String targetId) async {
    final light = await getMarker(targetId, CombatMarkerType.pixieLight);
    if (light == null) return 1.0;
    final target = await enemyRepository.getEnemyById(targetId);
    final fight =
        await enemyRepository.getEnemiesByEncounterId(target.encounterId);
    final lit = fight.any((e) =>
        e.id != targetId &&
        e.currentHealth > 0 &&
        e.enemyDataId == light.refId);
    return lit ? 0.5 : 1.0;
  }

  // [damage] landing on [targetId] after its damage-taken multiplier:
  // rounded, at least 1 if any got through.
  // The Herald's Unmake: [characterId]'s self-buff with the most clock
  // time left (stances included; buffs with no clock don't count; ties go
  // to the most recently started) ends as if it ran out: its expiry is due
  // now, and the next reconcile resolves it (Payback fires). No cooldown
  // comes back.
  // A running misc potion buff (C3) goes first: it lasts fights, which run
  // longer than any clocked self-buff. The one with the most fights left
  // ends, Brine Elixir's Shield with it; that returns null.
  Future<StatusEffectType?> unmakeSelfBuff(String characterId,
      {DateTime? now}) async {
    final at = now ?? Clock.now();
    final potions = PotionRepository(db: db);
    final running = (await potions.getRunningQuestPotions(characterId))
        .where((p) => p.isActive)
        .toList()
      ..sort((a, b) => b.fightsLeft.compareTo(a.fightsLeft));
    if (running.isNotEmpty) {
      final row = running.first;
      if (row.shieldLeft > 0) await stripShield(characterId, row.shieldLeft);
      await potions
          .upsertQuestPotion(row.copyWith(fightsLeft: 0, shieldLeft: 0));
      return null;
    }
    ScheduledTimer? latest;
    StatusEffectType? chosen;
    for (final effect
        in await statusEffectRepository.getInstancesForOwner(characterId)) {
      if (!effect.effectType.isSelfBuff) continue;
      final expiry = await scheduledTimerRepository.getTimerForOwner(
          timerOwnerId(characterId, effect.effectType),
          ScheduledTimerKind.statusEffectExpiry);
      if (expiry == null || expiry.isPaused) continue;
      if (latest == null ||
          expiry.nextTriggerAt.isAfter(latest.nextTriggerAt) ||
          (expiry.nextTriggerAt == latest.nextTriggerAt &&
              expiry.segmentStartedAt.isAfter(latest.segmentStartedAt))) {
        latest = expiry;
        chosen = effect.effectType;
      }
    }
    if (latest == null) return null;
    await scheduledTimerRepository.updateTimer(latest.copyWith(
        remainingWorkMs: 0, segmentStartedAt: at, nextTriggerAt: at));
    return chosen;
  }

  // [amount] of [type] just reached [enemy]'s health: its trait may keep
  // a tally (the Heart's Adaptation).
  Future<void> noteDamage(
      Enemy enemy, EnemyData? data, DamageType type, int amount) async {
    final hook = BossTraits.damageTakenHooks[data?.traitId];
    if (hook == null || data == null || amount <= 0) return;
    await hook(this, enemy, data, type, amount);
  }

  // The health [enemy] can't be taken below now (0: none), from its
  // trait's floor (the Hollow Lich's Deathless).
  Future<int> healthFloor(Enemy enemy, EnemyData? data) async {
    final floor = BossTraits.healthFloors[data?.traitId];
    if (floor == null || data == null || enemy.currentHealth <= 0) return 0;
    return floor(this, enemy, data);
  }

  Future<int> takenBy(String targetId, int damage) async {
    final multiplier = await damageTakenMultiplier(targetId);
    if (multiplier == 1 || damage <= 0) return damage;
    return DamageFormula.roundHit(damage * multiplier);
  }

  // [damage] of a cast hit on [targetId], after a cast-only damage-taken
  // multiplier: the Kraken's Submerged (−50% while a tentacle, the
  // marker's refId, lives; checked live). Ticks, retaliation and
  // redirects don't go through this.
  Future<int> castTakenBy(String targetId, int damage) async {
    if (damage <= 0) return damage;
    final submerged = await getMarker(targetId, CombatMarkerType.submerged);
    if (submerged == null) return damage;
    final target = await enemyRepository.getEnemyById(targetId);
    final fight =
        await enemyRepository.getEnemiesByEncounterId(target.encounterId);
    final under = fight.any((e) =>
        e.id != targetId &&
        e.currentHealth > 0 &&
        e.enemyDataId == submerged.refId);
    return under ? DamageFormula.roundHit(damage * 0.5) : damage;
  }

  // Takes up to [amount] off [targetId]'s Shield without it absorbing
  // anything (a strip, or the tide going out); a Shield brought to 0 ends.
  // Returns how much went.
  Future<int> stripShield(String targetId, int amount) async {
    if (amount <= 0) return 0;
    final instance = await statusEffectRepository.getInstance(
        targetId, StatusEffectType.shield);
    final held = instance?.magnitude.round() ?? 0;
    if (instance == null || held <= 0) return 0;
    final removed = min(amount, held);
    if (removed >= held) {
      await statusEffectRepository.deleteInstance(
          targetId, StatusEffectType.shield);
      await scheduledTimerRepository.deleteTimersByOwnerId(
          timerOwnerId(targetId, StatusEffectType.shield));
    } else {
      await statusEffectRepository.upsertInstance(
          instance.copyWith(magnitude: (held - removed).toDouble()));
    }
    return removed;
  }

  Future<bool> isFrozen(String targetId) async =>
      await statusEffectRepository.getInstance(
          targetId, StatusEffectType.freeze) !=
      null;

  // The effect a tick timer drives, or null for a stale/unknown payload.
  static StatusEffectType? _dotFor(ScheduledTimer due) =>
      StatusEffectType.values
          .where((t) => t.ticks && t.name == due.payload)
          .firstOrNull;

  // Drops a tick timer whose effect is gone; true if it did.
  Future<StatusEffectInstance?> _liveDotInstance(
      ScheduledTimer due, StatusEffectType? effectType) async {
    if (effectType == null) {
      // An unrecognized payload means stale data from a removed effect
      // type; drop it rather than looping on it forever.
      await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
      return null;
    }
    final instance = await statusEffectRepository.getInstance(
        targetIdFromTimerOwnerId(due.ownerId), effectType);
    if (instance == null) {
      // Instance already gone (e.g. the enemy died and was cleaned up by
      // some other path) — just drop the stale timer.
      await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
    }
    return instance;
  }

  // Re-arms the tick timer for the next tick, or ends the DoT when its
  // duration is used up or its holder died.
  Future<void> _afterTick(ScheduledTimer due, StatusEffectType effectType,
      DateTime at, bool holderDied) async {
    final targetId = targetIdFromTimerOwnerId(due.ownerId);
    final remainingAfterTick =
        due.remainingWorkMs - tickIntervalFor(effectType).inMilliseconds;
    if (holderDied || remainingAfterTick <= 0) {
      await statusEffectRepository.deleteInstance(targetId, effectType);
      await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);
      return;
    }
    await scheduledTimerRepository.updateTimer(buildDotTimer(
      effectType: effectType,
      targetId: targetId,
      encounterId: due.encounterId,
      remainingMs: remainingAfterTick,
      now: at,
      id: due.id,
    ));
  }

  // Starts (or restarts) a field the caster holds — Whiteout: [rawPerHit]
  // Ice damage to every enemy each tick, [hits] times, +[controlledBonus]
  // against Slowed or Frozen enemies. Casting again replaces it.
  Future<void> applyField({
    required String casterId,
    required String encounterId,
    required StatusEffectType field,
    required double rawPerHit,
    required int hits,
    double controlledBonus = 0,
    DateTime? now,
  }) async {
    assert(field.isField, '$field is not a field');
    if (hits <= 0 || rawPerHit <= 0) return;
    final at = now ?? Clock.now();
    await statusEffectRepository.upsertInstance(StatusEffectInstance(
      ownerId: casterId,
      effectType: field,
      stacks: (controlledBonus * 100).round(),
      magnitude: rawPerHit,
    ));
    final ownerId = timerOwnerId(casterId, field);
    final existing = await scheduledTimerRepository.getTimerForOwner(
        ownerId, ScheduledTimerKind.statusEffectTick);
    final timer = buildDotTimer(
      effectType: field,
      targetId: casterId,
      encounterId: encounterId,
      remainingMs: tickIntervalFor(field).inMilliseconds * hits,
      now: at,
      id: existing?.id ?? const Uuid().v4(),
    );
    if (existing != null) {
      await scheduledTimerRepository.updateTimer(timer);
    } else {
      await scheduledTimerRepository.insertTimer(timer);
    }
  }

  // One tick of a field: hits every living enemy in the encounter as
  // self-firing damage (steps 4–6 now; no crit, no reactions). Returns the
  // HP removed in total.
  Future<int> _resolveField(
    ScheduledTimer due,
    DateTime at, {
    EnemyData? Function(Enemy enemy)? enemyDataFor,
    int zoneTier = 1,
    double penetration = 0,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final effectType = _dotFor(due);
    final field = await _liveDotInstance(due, effectType);
    if (field == null) return 0;
    final bonus = field.stacks / 100;
    final damageType = DamageType.ice;
    var total = 0;
    final enemies =
        (await enemyRepository.getEnemiesByEncounterId(due.encounterId))
            .where((e) => e.currentHealth > 0)
            .toList();
    for (final enemy in enemies) {
      final controlled = await isFrozen(enemy.id) ||
          await has(enemy.id, StatusEffectType.slow);
      final resolved = await _landSelfFiring(
          enemy, field.magnitude * (controlled ? 1 + bonus : 1), damageType,
          enemyDataFor: enemyDataFor,
          zoneTier: zoneTier,
          penetration: penetration,
          cause: CombatEventCause.field);
      total += resolved.result.damageDone;
      if (resolved.result.didKill) {
        await hooks.onEnemyKilled(this, resolved.updatedEnemy);
      }
    }
    final anyAlive =
        (await enemyRepository.getEnemiesByEncounterId(due.encounterId))
            .any((e) => e.currentHealth > 0);
    await _afterTick(due, effectType!, at, !anyAlive);
    return total;
  }

  // A DoT tick on an enemy. Returns the HP the tick removed (0 if it
  // didn't land).
  Future<int> _resolveTick(
    ScheduledTimer due,
    DateTime at, {
    EnemyData? Function(Enemy enemy)? enemyDataFor,
    int zoneTier = 1,
    double penetration = 0,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final effectType = _dotFor(due);
    final instance = await _liveDotInstance(due, effectType);
    if (instance == null) return 0;

    // The tick that just fired always deals its damage first — "all
    // stacks deplete together when the duration runs out" (vault) means
    // the final tick still lands, it just isn't followed by another one.
    // The per-tick amount was fixed at application (steps 1–3, never a
    // crit); steps 4–6 run now, against the target's current defenses.
    final targetId = instance.ownerId;
    final enemy = await enemyRepository.getEnemyById(targetId);
    final enemyData = await liveDefenses(enemy.id, enemyDataFor?.call(enemy));
    final damageType = effectType!.damageType!;
    // Hearthfire: the caster's banked Fire motes make Burn tick harder.
    final bonus = await hooks.enemyDotBonus(this, effectType);
    final tickDamage = DamageFormula.landHit(
      instance.magnitude * instance.stacks * (1 + bonus),
      damageType,
      targetArmor: effectiveArmor(await liveArmor(targetId, enemyData),
          await weaknessAmount(targetId, DamageType.physical)),
      targetResist: effectiveResist(enemyData?.resistFor(damageType) ?? 0,
          await weaknessAmount(targetId, damageType),
          isPlayer: false),
      zoneTier: zoneTier,
      targetFrozen: await isFrozen(targetId),
      frozenTaken: frozenTaken,
      armorPenetration: penetration,
      resistPenetration: penetration,
    );
    final resolved = CombatService.resolveDamageAgainstEnemy(
        await takenBy(targetId, tickDamage), enemy,
        floor: await healthFloor(enemy, enemyData));
    await enemyRepository.updateEnemy(resolved.updatedEnemy);
    await noteDamage(enemy, enemyData, damageType, resolved.result.damageDone);
    CombatEvents.damage(
        cause: CombatEventCause.tick,
        actorId: CombatEvents.characterId,
        targetId: targetId,
        amount: resolved.result.damageDone,
        damageType: damageType,
        killed: resolved.result.didKill,
        detail: effectType.index);
    // A tick kill runs the class's kill rules (Firestorm) while the dead
    // enemy still holds its statuses.
    if (resolved.result.didKill) {
      await hooks.onEnemyKilled(this, resolved.updatedEnemy);
    }
    await _afterTick(due, effectType, at, resolved.result.didKill);
    return resolved.result.damageDone;
  }

  // An enemy's DoT ticking on the player (B10: enemies may Burn and
  // Poison the player). Runs steps 4–6 against the player's defenses,
  // then the shield, then HP. Returns the HP lost.
  Future<int> _resolvePlayerTick(
    ScheduledTimer due,
    DateTime at, {
    required String characterId,
    PlayerCombatStats? playerCombatStats,
    int zoneTier = 1,
    ClassCombatHooks hooks = ClassCombatHooks.none,
  }) async {
    final effectType = _dotFor(due);
    final instance = await _liveDotInstance(due, effectType);
    if (instance == null) return 0;
    // The Warrior gains Rage from the tick's raw size (no floor).
    await hooks.onPlayerDotTick(
        this, characterId, (instance.magnitude * instance.stacks).round(),
        encounterId: due.encounterId);
    final damageType = effectType!.damageType!;
    final stats = playerCombatStats;
    // Enemy DoTs have no minimum-1 tick (vault: Combat Formulas, "Enemy
    // DoT riders"): each tick's exact share after the player's resist or
    // Armor builds up, and whole points land as they accumulate.
    final exact = DamageFormula.mitigate(
      instance.magnitude * instance.stacks,
      damageType,
      armor: effectiveArmor(stats?.armor ?? 0,
          await weaknessAmount(characterId, DamageType.physical)),
      resist: stats == null
          ? 0
          : stats.resistFor(damageType,
              weakness: await weaknessAmount(characterId, damageType)),
      zoneTier: zoneTier,
    );
    final tickDamage =
        await _carriedTick(characterId, effectType, max(0.0, exact));
    final throughShield = await absorbDamage(characterId, tickDamage);
    final Character character =
        await characterRepository.getCharacterById(characterId);
    var newHealth = max(0, character.currentHealth - throughShield);
    final lost = character.currentHealth - newHealth;
    CombatEvents.damage(
        cause: CombatEventCause.tick,
        targetId: characterId,
        amount: lost,
        absorbed: tickDamage - throughShield,
        damageType: damageType,
        killed: newHealth <= 0,
        detail: effectType.index);
    if (lost > 0) {
      final hurt = await characterRepository
          .updateCharacter(character.copyWith(currentHealth: newHealth));
      // A class's last stand (the Warrior's Unyielding).
      if (newHealth <= 0) {
        final saved = await hooks.saveFromDeath(this, hurt);
        if (saved != null) newHealth = saved.currentHealth;
      }
    }
    await _afterTick(due, effectType, at, newHealth <= 0);
    return lost;
  }

  // [exact] damage plus what [effectType]'s earlier ticks on [ownerId]
  // left over: the whole points land now, the fraction is kept for the
  // next tick (the dotCarry marker).
  Future<int> _carriedTick(
      String ownerId, StatusEffectType effectType, double exact) async {
    final marker = await getMarker(ownerId, CombatMarkerType.dotCarry);
    final carry = DotCarry.parse(marker?.refId);
    final total = exact + (carry[effectType.name] ?? 0);
    // A hair of slack so 0.1 × 10 lands as 1.
    final whole = (total + 1e-9).floor();
    carry[effectType.name] = max(0.0, total - whole);
    await setMarker(ownerId, CombatMarkerType.dotCarry,
        refId: DotCarry.format(carry));
    return whole;
  }

  // Returns HP removed by anything the expiry set off (an Absolute Zero
  // shatter), for lifesteal.
  Future<int> _resolveExpiry(ScheduledTimer due, DateTime at,
      {ClassCombatHooks hooks = ClassCombatHooks.none,
      EnemyData? Function(Enemy enemy)? enemyDataFor,
      int zoneTier = 1,
      double penetration = 0}) async {
    final targetId = targetIdFromTimerOwnerId(due.ownerId);
    final effectType = StatusEffectType.values.firstWhere(
        (t) => t.name == due.payload,
        orElse: () => StatusEffectType.slow);
    final held = effectType == StatusEffectType.freeze
        ? await frozenFor(targetId, now: at)
        : null;

    await statusEffectRepository.deleteInstance(targetId, effectType);
    await scheduledTimerRepository.deleteTimersByOwnerId(due.ownerId);

    if (effectType == StatusEffectType.freeze) {
      // A Freeze running out leaves the enemy Thawed (B10).
      return _afterFreezeEnds(targetId, at,
          held: held ?? Duration.zero,
          hooks: hooks,
          enemyDataFor: enemyDataFor,
          penetration: penetration);
    } else if (effectType == StatusEffectType.slow) {
      // Back to whatever the strongest remaining modifier sets (B10:
      // Freeze overrides Slow), or full speed if none is left.
      await _restoreRates(targetId, at);
    } else if (effectType.isSelfBuff) {
      return hooks.onSelfBuffEnded(this,
          ownerId: targetId,
          buff: effectType,
          encounterId: due.encounterId, strike: (enemy, raw) async {
        if (raw <= 0 || enemy.currentHealth <= 0) return 0;
        final resolved = await _landSelfFiring(enemy, raw, DamageType.physical,
            enemyDataFor: enemyDataFor ?? this.enemyDataFor,
            zoneTier: zoneTier,
            penetration: 1,
            cause: CombatEventCause.retaliation);
        if (resolved.result.didKill) {
          await hooks.onEnemyKilled(this, resolved.updatedEnemy);
        }
        return resolved.result.damageDone;
      });
    }
    return 0;
  }
}

// The dotCarry marker's refId: each DoT's carried fraction, by name.
class DotCarry {
  static Map<String, double> parse(String? refId) => {
        for (final part in (refId ?? '').split(';'))
          if (part.contains('='))
            part.split('=')[0]: double.tryParse(part.split('=')[1]) ?? 0,
      };

  static String format(Map<String, double> carry) => [
        for (final entry in carry.entries)
          '${entry.key}=${entry.value.toStringAsFixed(6)}',
      ].join(';');
}
