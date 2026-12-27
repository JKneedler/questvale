import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/combat_service.dart';

// Tier 3 Cryomancer lockdown (vault: Mage skill tree). Requires ≥2 Ice and
// spends every Ice mote to extend the target's Freeze — or its Slow if it
// isn't Frozen — by Nh per mote (its statusMagnitude). A Freeze still can't
// pass 12h in total.
//
// Endless Winter (Mastery): extends every enemy that has a Freeze or Slow;
// tokens grow the hours per mote ×1 → ×1.5.
class Permafrost extends BaseActiveSkill {
  Permafrost({
    super.id = 'mage-3-permafrost',
    required super.data,
    required super.level,
  });

  double get hoursPerMote =>
      (data.statusMagnitude(StatusEffectType.freeze)?.valueAtLevel(level) ??
          1.5) *
      (isMastered ? mastery.tokenStep(1.0, 1.5) : 1);

  // The extension for [motes] spent. Pure.
  static Duration extension(int motes, double hoursPerMote) =>
      Duration(minutes: (motes * hoursPerMote * 60).round());

  String get _hoursText {
    final h = hoursPerMote;
    return h == h.roundToDouble()
        ? '${h.round()}h'
        : '${h.toStringAsFixed(1)}h';
  }

  @override
  String get description => data.description.replaceAll('Nh', _hoursText);

  @override
  Future<void> execute(
      CombatService combatService,
      PlayerCombatStats playerCombatStats,
      List<Enemy> targettedEnemies,
      SkillCastContext context) async {
    if (targettedEnemies.isEmpty) return;
    final extra = extension(context.moteResult.motesConsumed, hoursPerMote);
    if (extra <= Duration.zero) return;
    final statuses = combatService.statusEffectService;
    final targets = isMastered
        ? await combatService.livingEnemies(context.encounterId)
        : [targettedEnemies.first];
    for (final enemy in targets) {
      if (await statuses.isFrozen(enemy.id)) {
        await statuses.extendFreeze(targetId: enemy.id, extra: extra);
      } else {
        await statuses.extendSlow(targetId: enemy.id, extra: extra);
      }
    }
  }
}
