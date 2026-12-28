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
}
