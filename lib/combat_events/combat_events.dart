import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:sqflite/sqflite.dart';

// The combat event recorder (vault: Combat Feedback, "Combat Events").
// Built like Clock: a static the game calls with one line wherever
// something happens in a fight. Events are held in memory and saved by
// flush(), which the combat page and the to-do tab call at the end of each
// reconcile and cast. With no active character (or [enabled] off) a
// record is dropped, so the recorder is a no-op until the app sets one.
class CombatEvents {
  CombatEvents._();

  // Off: nothing is recorded or saved.
  static bool enabled = true;

  // The character whose fight is being played (set with the active
  // character). Every event is stamped with it.
  static String? characterId;

  // When set, events are stamped with this game time instead of now: a
  // reconcile sets it to when each attack or tick was due.
  static DateTime? eventTime;

  static final List<CombatEvent> _pending = [];

  // Recorded but not saved yet, oldest first.
  static List<CombatEvent> get pending => List.unmodifiable(_pending);

  static void record(
    CombatEventKind kind, {
    CombatEventCause? cause,
    String? actorId,
    String? targetId,
    String? skillId,
    int amount = 0,
    int absorbed = 0,
    DamageType? damageType,
    int flags = 0,
    int? detail,
    DateTime? at,
  }) {
    final owner = characterId;
    if (!enabled || owner == null) return;
    _pending.add(CombatEvent(
      characterId: owner,
      at: at ?? eventTime ?? Clock.now(),
      kind: kind,
      cause: cause,
      actorId: actorId,
      targetId: targetId,
      skillId: skillId,
      amount: amount,
      absorbed: absorbed,
      damageType: damageType?.index,
      flags: flags,
      detail: detail,
    ));
  }

  // HP removed from [targetId] (an enemy or the player).
  static void damage({
    required CombatEventCause cause,
    required String targetId,
    String? actorId,
    String? skillId,
    required int amount,
    int absorbed = 0,
    DamageType? damageType,
    bool crit = false,
    bool killed = false,
    bool blocked = false,
    bool executed = false,
    bool countered = false,
    bool shieldBroke = false,
    int? detail,
    DateTime? at,
  }) =>
      record(CombatEventKind.damage,
          cause: cause,
          actorId: actorId,
          targetId: targetId,
          skillId: skillId,
          amount: amount,
          absorbed: absorbed,
          damageType: damageType,
          flags: (crit ? CombatEventFlag.crit : 0) |
              (killed ? CombatEventFlag.killed : 0) |
              (blocked ? CombatEventFlag.blocked : 0) |
              (executed ? CombatEventFlag.executed : 0) |
              (countered ? CombatEventFlag.countered : 0) |
              (shieldBroke ? CombatEventFlag.shieldBroke : 0),
          detail: detail,
          at: at);

  // A class resource moving by [amount] (signed). Zero is not recorded.
  static void resource(CombatResource resource, int amount, {String? skillId}) {
    if (amount == 0) return;
    record(CombatEventKind.resource,
        targetId: characterId,
        skillId: skillId,
        amount: amount,
        detail: resource.index);
  }

  // Saves everything pending and returns it with row ids, oldest first.
  // Each fight keeps only its newest CombatEventRepository.maxPerFight.
  static Future<List<CombatEvent>> flush(DatabaseExecutor db) async {
    if (_pending.isEmpty) return const [];
    final batch = List<CombatEvent>.from(_pending);
    _pending.clear();
    final repository = CombatEventRepository(db: db);
    final saved = await repository.insertAll(batch);
    for (final owner in batch.map((e) => e.characterId).toSet()) {
      await repository.prune(owner);
    }
    return saved;
  }

  // Drops anything pending (tests, and switching character).
  static void clear() {
    _pending.clear();
    eventTime = null;
  }
}
