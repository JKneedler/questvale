import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/status_effect_service.dart';

// The Warrior's event-driven rules (vault: Warrior skill tree):
// - Rage: every enemy hit that lands gives Rage from its raw size, after
//   the attack resolves; DoT ticks on the Warrior give Rage with no floor.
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

  @override
  Future<PlayerHitOutcome> onPlayerHit(
      CombatService combat, PlayerHitEvent event) async {
    final rage = RageService.rageFromHit(event.rawDamage, _baseMaxHealth);
    if (rage > 0) {
      await RageService(characterRepository: combat.characterRepository)
          .gain(event.character.id, rage);
    }
    return PlayerHitOutcome.none;
  }

  @override
  Future<void> onPlayerDotTick(
      StatusEffectService statuses, String characterId, int rawTick) async {
    final rage = RageService.rageFromTick(rawTick, _baseMaxHealth);
    if (rage > 0) {
      await RageService(characterRepository: statuses.characterRepository)
          .gain(characterId, rage);
    }
  }

  @override
  int? resourcePreviewForAttack(int rawDamage) =>
      RageService.rageFromHit(rawDamage, _baseMaxHealth);
}
