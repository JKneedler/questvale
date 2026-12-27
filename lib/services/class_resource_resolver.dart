import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/mote_service.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/services/shadow_service.dart';

// Marker base for whatever a class resource reports back from a single
// skill cast — deliberately empty. Each class resource's actual result
// shape stays its own type rather than being forced into a common one:
// MoteInteractionResult's fields (motesConsumed/moteGenerated/moteFizzled)
// don't generalize to a flat scalar pool like Warrior's future Rage or
// Rogue's future Focus, mirroring the vault's App Structure note's ruling
// against a shared ClassResource *table* — this is the same call, one
// level up, for the *result* type. Callers that care about a specific
// resource cast to that type (see SkillCastContext.moteResult); callers
// that don't (the common case for non-Mage skills) can ignore it entirely.
abstract class ClassResourceResult {}

class NoopClassResourceResult implements ClassResourceResult {
  const NoopClassResourceResult();
}

class MoteClassResourceResult implements ClassResourceResult {
  final MoteInteractionResult moteResult;
  const MoteClassResourceResult(this.moteResult);
}

class RageClassResourceResult implements ClassResourceResult {
  final RageSpend rageSpend;
  const RageClassResourceResult(this.rageSpend);
}

class ShadowClassResourceResult implements ClassResourceResult {
  final ShadowSpend shadowSpend;
  const ShadowClassResourceResult(this.shadowSpend);
}

// One resolver implementation per class, so CombatService.castSkill doesn't
// need to switch on characterClass itself to know which resource system to
// touch — see the vault's Skill System Architecture note.
abstract class ClassResourceResolver {
  Future<ClassResourceResult> resolve(SkillData skillData, Character caster);

  static ClassResourceResolver forCharacterClass(
      CharacterClass characterClass, CharacterRepository characterRepository) {
    switch (characterClass) {
      case CharacterClass.mage:
        return MageMoteResolver(
            moteService: MoteService(characterRepository: characterRepository));
      case CharacterClass.warrior:
        return WarriorRageResolver(
            rageService: RageService(characterRepository: characterRepository));
      case CharacterClass.rogue:
        return RogueShadowResolver(
            shadowService:
                ShadowService(characterRepository: characterRepository));
    }
  }
}

class NoopClassResourceResolver implements ClassResourceResolver {
  const NoopClassResourceResolver();

  @override
  Future<ClassResourceResult> resolve(
      SkillData skillData, Character caster) async {
    return const NoopClassResourceResult();
  }
}

// Thin adapter over the existing MoteService — behavior is unchanged from
// before this ticket, just reached through the generic interface instead of
// CombatCubit calling MoteService directly.
class MageMoteResolver implements ClassResourceResolver {
  final MoteService moteService;

  MageMoteResolver({required this.moteService});

  @override
  Future<ClassResourceResult> resolve(
      SkillData skillData, Character caster) async {
    final result = await moteService.resolve(skillData, caster);
    return MoteClassResourceResult(result);
  }
}

// Spends a Warrior skill's Rage cost (CombatService.castSkill has already
// checked the bar can pay it).
class WarriorRageResolver implements ClassResourceResolver {
  final RageService rageService;

  WarriorRageResolver({required this.rageService});

  @override
  Future<ClassResourceResult> resolve(
      SkillData skillData, Character caster) async {
    return RageClassResourceResult(
        await rageService.spendFor(skillData, caster));
  }
}

// A Rogue cast's effect on the Shadow bar (CombatService.castSkill has
// already checked an ambush can pay): an ambush spends the whole bar, and
// an attacking cast restarts the lurk delay.
class RogueShadowResolver implements ClassResourceResolver {
  final ShadowService shadowService;
  // Overrides whether this cast restarts the lurk (Unseen: false); null =
  // the skill's own isAttack.
  final bool? restartsLurk;
  // Deep Shadows' cap (0 without the passive).
  final double deepCap;

  RogueShadowResolver(
      {required this.shadowService, this.restartsLurk, this.deepCap = 0});

  @override
  Future<ClassResourceResult> resolve(
      SkillData skillData, Character caster) async {
    return ShadowClassResourceResult(await shadowService.spendFor(
        skillData, caster,
        restartsLurk: restartsLurk, deepCap: deepCap));
  }
}
