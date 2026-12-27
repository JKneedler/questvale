import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'dart:math';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/helpers/clock.dart';

// What a Shadow gain did (a sprung trick's refill): the bar after it, how
// much went in, and how much was past the cap.
class ShadowGain {
  final RogueShadow shadow;
  final int gained;
  final int overflow;

  const ShadowGain(
      {required this.shadow, required this.gained, required this.overflow});
}

// What a Rogue cast did to the bar: what an ambush spent (0 for every
// other skill), and whether the cast restarted the lurk delay.
class ShadowSpend {
  final RogueShadow? shadow;
  final int spent;
  final bool lurkRestarted;
  // Deep Shadows (Tier 4 passive): the share the ambush's Shadow bonus
  // grows by for the hours the bar sat full (0.3 = +30%).
  final double depth;

  const ShadowSpend(
      {this.shadow,
      this.spent = 0,
      this.lurkRestarted = false,
      this.depth = 0});

  static const none = ShadowSpend();
}

// The Rogue's Shadow rules (vault: Rogue skill tree, "Shadow — the Rogue's
// resource"). The pure statics hold the formulas so they're testable
// without a database; the instance methods read and write the bar.
//
// - A 0–100 bar that refills from empty to full in [fillTime], but only
//   once the Rogue has stopped attacking: every attacking cast (ordinary
//   skills and ambushes) restarts the [lurkDelay]. Tricks, self-buffs,
//   non-damaging casts and the basic attack never do.
// - There's no background job: the bar is "settled" from its timestamps
//   whenever it's read (Clock.now(), so the developer time skip works).
// - Ambushes need at least their minimum and spend the whole bar.
// - Every sprung trick refills [trickRefill].
// - Every quest starts full; the bar is refilled when the quest ends.
class ShadowService {
  static const fillTime = Duration(hours: 6);
  static const lurkDelay = Duration(hours: 1);
  static const trickRefill = 25;

  final CharacterRepository characterRepository;

  ShadowService({required this.characterRepository});

  // Shadow refilled per millisecond. Pure.
  static double get _perMs => RogueShadow.cap / fillTime.inMilliseconds;

  // When the lurk delay ends (null when no attack is on record). Pure.
  static DateTime? lurkEndsAt(RogueShadow shadow) =>
      shadow.lastAttackAt?.add(lurkDelay);

  // The bar as of [now]: [shadow]'s value plus the refill since it was
  // last saved, counted only from when the lurk delay ended, up to the
  // cap. Keeps track of when the bar reached full. Pure.
  static RogueShadow settle(RogueShadow shadow, DateTime now) {
    if (!now.isAfter(shadow.asOf)) return shadow;
    if (shadow.isFull) {
      return shadow.copyWith(
          shadow: RogueShadow.cap.toDouble(),
          asOf: now,
          fullSince: shadow.fullSince ?? shadow.asOf);
    }
    final lurkEnd = lurkEndsAt(shadow);
    final start =
        lurkEnd != null && lurkEnd.isAfter(shadow.asOf) ? lurkEnd : shadow.asOf;
    if (!now.isAfter(start)) return shadow.copyWith(asOf: now);
    final refilled =
        shadow.shadow + now.difference(start).inMilliseconds * _perMs;
    if (refilled < RogueShadow.cap) {
      return shadow.copyWith(shadow: refilled, asOf: now, clearFullSince: true);
    }
    final msToFull = ((RogueShadow.cap - shadow.shadow) / _perMs).ceil();
    return shadow.copyWith(
        shadow: RogueShadow.cap.toDouble(),
        asOf: now,
        fullSince: start.add(Duration(milliseconds: msToFull)));
  }

  // How long the lurk delay still has to run at [now], or null when the
  // bar is refilling (or full). Shown as "Lurking… 42m". Pure.
  static Duration? lurkLeft(RogueShadow shadow, DateTime now) {
    if (settle(shadow, now).isFull) return null;
    final end = lurkEndsAt(shadow);
    if (end == null || !end.isAfter(now)) return null;
    return end.difference(now);
  }

  // How long until the bar is full at [now], counting any lurk still to
  // run. Zero when it's full. Pure.
  static Duration timeToFull(RogueShadow shadow, DateTime now) {
    final settled = settle(shadow, now);
    if (settled.isFull) return Duration.zero;
    final ms = ((RogueShadow.cap - settled.shadow) / _perMs).ceil();
    return (lurkLeft(shadow, now) ?? Duration.zero) +
        Duration(milliseconds: ms);
  }

  // [shadow] plus [amount] at [now] (settled first), capped; the rest is
  // overflow. Reaching the cap starts the "full since" clock. Pure.
  static ShadowGain add(RogueShadow shadow, int amount, DateTime now) {
    final settled = settle(shadow, now);
    if (amount <= 0) {
      return ShadowGain(shadow: settled, gained: 0, overflow: 0);
    }
    final room = max(0, RogueShadow.cap - settled.value);
    final gained = min(room, amount);
    final after = min(RogueShadow.cap.toDouble(), settled.shadow + gained);
    final full = after >= RogueShadow.cap;
    return ShadowGain(
      shadow: settled.copyWith(
          shadow: after,
          fullSince: full ? (settled.fullSince ?? now) : null,
          clearFullSince: !full),
      gained: gained,
      overflow: amount - gained,
    );
  }

  // Whether [value] Shadow can pay [cost]. Pure.
  static bool canPay(ShadowCost cost, int value) =>
      cost.isNone || value >= cost.minimum;

  // Whether a Rogue holding [shadow] can cast [skillData] at [now] (always
  // true for a caster without a Shadow bar). Pure.
  static bool canCast(SkillData skillData, RogueShadow? shadow, DateTime now) =>
      shadow == null || canPay(skillData.shadowCost, settle(shadow, now).value);

  // The price as shown on a skill: "All Shadow (40+)", or "Full Shadow" for
  // a minimum of 100. Null for Shadow-free skills. Pure.
  static String? costLabel(ShadowCost cost) {
    if (cost.isNone) return null;
    return cost.minimum >= RogueShadow.cap
        ? 'Full Shadow'
        : 'All Shadow (${cost.minimum}+)';
  }

  // What a cast of [skillData] does to [shadow] at [now]: an ambush spends
  // the whole (settled) bar; an attacking cast restarts the lurk delay.
  // [restartsLurk] lets a later rule (Unseen, Vanishing Act) keep an
  // attack from restarting it. Pure.
  // [deepCap] is Deep Shadows' cap (0 without it): an ambush grows by
  // [deepPerHour] for each whole hour the bar sat full, up to the cap.
  static ShadowSpend afterCast(
      RogueShadow shadow, SkillData skillData, DateTime now,
      {bool? restartsLurk, double deepCap = 0}) {
    var settled = settle(shadow, now);
    var spent = 0;
    var depth = 0.0;
    if (!skillData.shadowCost.isNone) {
      spent = settled.value;
      depth = deepShadows(settled.fullSince, now, cap: deepCap);
      settled = settled.copyWith(
          shadow: settled.shadow - spent, clearFullSince: true);
    }
    final lurk = restartsLurk ?? skillData.isAttack;
    if (lurk) settled = settled.copyWith(lastAttackAt: now);
    return ShadowSpend(
        shadow: settled, spent: spent, lurkRestarted: lurk, depth: depth);
  }

  // Deep Shadows: +10% per whole hour since [fullSince], up to [cap]. Pure.
  static const deepPerHour = 0.10;
  static double deepShadows(DateTime? fullSince, DateTime now,
      {required double cap}) {
    if (fullSince == null || cap <= 0) return 0;
    final hours = now.difference(fullSince).inHours;
    return min(cap, max(0, hours) * deepPerHour);
  }

  // An ambush's damage multiplier: [base] plus up to [bonusAtFull], scaled
  // to the Shadow it spent (vault: Ambush "100% + up to 200% → 400%").
  // Pure.
  // [depth] is Deep Shadows' growth of the bonus.
  static double ambushMultiplier(
          {required double base,
          required double bonusAtFull,
          required int spent,
          double depth = 0}) =>
      base +
      bonusAtFull *
          (spent.clamp(0, RogueShadow.cap) / RogueShadow.cap) *
          (1 + depth);

  // The bar as of now (settled, not saved).
  Future<RogueShadow> shadowOf(String characterId, {DateTime? now}) async =>
      settle(await characterRepository.getRogueShadow(characterId),
          now ?? Clock.now());

  // Spends and/or restarts the lurk for a cast of [skillData]. The cast was
  // already checked against canPay.
  Future<ShadowSpend> spendFor(SkillData skillData, Character caster,
      {DateTime? now, bool? restartsLurk, double deepCap = 0}) async {
    final at = now ?? Clock.now();
    final result = afterCast(
        await characterRepository.getRogueShadow(caster.id), skillData, at,
        restartsLurk: restartsLurk, deepCap: deepCap);
    await characterRepository.updateRogueShadow(result.shadow!);
    CombatEvents.resource(CombatResource.shadow, -result.spent,
        skillId: skillData.id);
    return result;
  }

  // Adds [amount] (a sprung trick's refill).
  Future<ShadowGain> gain(String characterId, int amount,
      {DateTime? now}) async {
    final result = add(await characterRepository.getRogueShadow(characterId),
        amount, now ?? Clock.now());
    await characterRepository.updateRogueShadow(result.shadow);
    CombatEvents.resource(CombatResource.shadow, result.gained);
    return result;
  }

  // Ends the lurk delay now (Vanish): the refill starts from here.
  static RogueShadow endLurkNow(RogueShadow shadow, DateTime now) =>
      settle(shadow, now).copyWith(clearLastAttack: true);

  Future<RogueShadow> endLurk(String characterId, {DateTime? now}) async {
    final updated = endLurkNow(
        await characterRepository.getRogueShadow(characterId),
        now ?? Clock.now());
    await characterRepository.updateRogueShadow(updated);
    return updated;
  }

  // Sets the bar (developer tools), clamped to 0–cap, and ends any lurk
  // delay so it refills from there.
  Future<RogueShadow> set(String characterId, int value,
      {DateTime? now}) async {
    final at = now ?? Clock.now();
    final clamped = value.clamp(0, RogueShadow.cap).toDouble();
    final updated = RogueShadow(
        characterId: characterId,
        shadow: clamped,
        asOf: at,
        fullSince: clamped >= RogueShadow.cap ? at : null);
    await characterRepository.updateRogueShadow(updated);
    return updated;
  }

  // Every quest starts full (vault: Shadow → Lifetime), and the bar is
  // discarded when a quest ends: both reset it to full with no lurk.
  Future<void> fill(String characterId, {DateTime? now}) => characterRepository
      .updateRogueShadow(RogueShadow.full(characterId, now ?? Clock.now()));
}
