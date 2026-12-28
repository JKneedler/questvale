import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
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
      {DateTime? now}) async {
    if (modifierId != suckingMud) return;
    final at = now ?? Clock.now();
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
}
