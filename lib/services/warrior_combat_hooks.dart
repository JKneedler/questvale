import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/brace.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Warrior's event-driven rules (vault: Warrior skill tree):
// - Rage: every enemy hit that lands gives Rage from its raw size, after
//   the attack resolves; DoT ticks on the Warrior give Rage with no floor.
// - Hot-Blooded: +% Rage from hits and ticks.
// - Brace: hits that land on Brace's shield (the Braced self-buff) give
//   +25% Rage; Braced ends when the shield breaks.
// - The nameplate preview: what each enemy's next attack would give.
class WarriorCombatHooks extends ClassCombatHooks {
  final Character character;
  final PlayerCombatStats playerCombatStats;
  // The Warrior's owned active skills by id, with level and Mastery.
  final Map<String, BaseActiveSkill> ownedSkills;

  WarriorCombatHooks({
    required this.character,
    required this.playerCombatStats,
    required this.ownedSkills,
  });

  int get _baseMaxHealth => RageService.baseMaxHealthFor(character);

  double get _hotBlooded => playerCombatStats.statModifierStats.rageGain;

  // Every Rage bonus on a direct hit, added together: Hot-Blooded, and
  // Brace when the hit lands on its shield. Pure.
  static double hitMultiplier(
          {double hotBlooded = 0, bool onBracedShield = false}) =>
      1 + hotBlooded + (onBracedShield ? Brace.rageBonus : 0);

  Future<bool> _braced(StatusEffectService statuses, String id) async =>
      await statuses.statusEffectRepository
          .getInstance(id, StatusEffectType.braced) !=
      null;

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final statuses = combat.statusEffectService;
    final id = event.character.id;
    final braced = await _braced(statuses, id);
    final rage = RageService.rageFromHit(event.rawDamage, _baseMaxHealth,
        multiplier: hitMultiplier(
            hotBlooded: _hotBlooded,
            onBracedShield: braced && event.shieldAbsorbed > 0));
    if (rage > 0) {
      await RageService(characterRepository: combat.characterRepository)
          .gain(id, rage);
    }
    // Brace's bonus lasts as long as its shield.
    if (braced && event.shieldBroke) {
      await statuses.removeEffect(id, StatusEffectType.braced);
    }
    return PlayerHitOutcome.none;
  }

  @override
  Future<void> onPlayerDotTick(
      StatusEffectService statuses, String characterId, int rawTick) async {
    final rage = RageService.rageFromTick(rawTick, _baseMaxHealth,
        multiplier: 1 + _hotBlooded);
    if (rage > 0) {
      await RageService(characterRepository: statuses.characterRepository)
          .gain(characterId, rage);
    }
  }

  // Assumes the hit lands on Brace's shield if it's up now.
  @override
  Future<int?> resourcePreviewForAttack(
      StatusEffectService statuses, String characterId, int rawDamage) async {
    final shield = await statuses.statusEffectRepository
        .getInstance(characterId, StatusEffectType.shield);
    final onBraced =
        (shield?.magnitude ?? 0) > 0 && await _braced(statuses, characterId);
    return RageService.rageFromHit(rawDamage, _baseMaxHealth,
        multiplier:
            hitMultiplier(hotBlooded: _hotBlooded, onBracedShield: onBraced));
  }
}
