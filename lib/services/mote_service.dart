import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_events.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';

// Outcome of resolving a single skill cast against the caster's Mote bank.
// `none` (the default) covers every skill that doesn't touch motes at all —
// the overwhelmingly common case, including every non-Mage skill — so
// callers that don't care about motes can ignore this without a null check.
class MoteInteractionResult {
  final MageMotes? motes;
  // Total motes spent, and per element (a hybrid spender spends both).
  final int motesConsumed;
  final int fireConsumed;
  final int iceConsumed;
  final bool moteGenerated;
  // True only when a generate-flagged skill fired while the bank was
  // already at its cap — the mote fizzled rather than banking.
  final bool moteFizzled;

  const MoteInteractionResult({
    this.motes,
    this.motesConsumed = 0,
    this.fireConsumed = 0,
    this.iceConsumed = 0,
    this.moteGenerated = false,
    this.moteFizzled = false,
  });

  static const none = MoteInteractionResult();
}

// The combat resolver for skill <-> Mote bank interaction. Reads a skill's
// declared moteInteraction/moteElement (see SkillData) and applies it to
// the caster's MageMotes. Deliberately skill-effect-agnostic: this only
// moves motes in and out of the bank and reports how many were consumed —
// turning that count into damage/shield scaling is each skill's own job
// (BaseActiveSkill.execute). Consuming rides on the skill's own AP cost
// and cooldown; there's no separate resource-spend mechanic.
//
// Generation is once per cast, however many enemies the skill hits (vault,
// decided 2026-12-25), because it happens here, before execute() runs.
// Hybrid (Fire + Ice) skills generate nothing: they're never `generate`.
//
// Pure computation lives in the statics so it's unit testable without a
// live Database.
class MoteService {
  final CharacterRepository characterRepository;

  MoteService({required this.characterRepository});

  // Given the caster's current motes, the skill being cast and the bank's
  // [cap] (MageMotes.capForLevel), returns what should happen — no I/O.
  // `motes` is only non-null when the interaction touched the bank.
  static MoteInteractionResult applyInteraction(
      MageMotes motes, SkillData skillData,
      {required int cap}) {
    final element = skillData.moteElement;
    switch (skillData.moteInteraction) {
      case MoteInteractionType.none:
        return MoteInteractionResult.none;

      case MoteInteractionType.generate:
        if (element == null) return MoteInteractionResult.none;
        final generated = motes.generate(element, cap: cap);
        // MageMotes.generate returns the same instance, unchanged, when the
        // cap is already full — identity is a reliable, cheap fizzle check.
        final fizzled = identical(generated, motes);
        return MoteInteractionResult(
          motes: generated,
          moteGenerated: !fizzled,
          moteFizzled: fizzled,
        );

      case MoteInteractionType.consume:
        if (element == null) return MoteInteractionResult.none;
        final result = motes.consumeAll(element);
        return MoteInteractionResult(
          motes: result.motes,
          motesConsumed: result.consumed,
          fireConsumed: element == MoteElement.fire ? result.consumed : 0,
          iceConsumed: element == MoteElement.ice ? result.consumed : 0,
        );

      case MoteInteractionType.consumeOneOfEach:
        final fire = motes.consume(MoteElement.fire, 1);
        final ice = fire.motes.consume(MoteElement.ice, 1);
        return MoteInteractionResult(
          motes: ice.motes,
          motesConsumed: fire.consumed + ice.consumed,
          fireConsumed: fire.consumed,
          iceConsumed: ice.consumed,
        );

      case MoteInteractionType.consumeAllBoth:
        final fire = motes.consumeAll(MoteElement.fire);
        final ice = fire.motes.consumeAll(MoteElement.ice);
        return MoteInteractionResult(
          motes: ice.motes,
          motesConsumed: fire.consumed + ice.consumed,
          fireConsumed: fire.consumed,
          iceConsumed: ice.consumed,
        );
    }
  }

  // Whether `skillData` can be cast with `motes` banked: the skill's hard
  // require-gate (SkillData.moteRequirement — a declared ≥2/≥3 of one
  // element, 1 + 1, 2 + 2, or, for any spender, something to spend). A
  // caster without a mote bank (motes == null, i.e. not a Mage) and every
  // skill without a gate are unaffected.
  static bool meetsMoteRequirement(SkillData skillData, MageMotes? motes) {
    final requirement = skillData.moteRequirement;
    if (requirement.isNone || motes == null) return true;
    return motes.meets(requirement.fire, requirement.ice);
  }

  Future<MoteInteractionResult> resolve(
      SkillData skillData, Character caster) async {
    if (skillData.moteInteraction == MoteInteractionType.none) {
      return MoteInteractionResult.none;
    }
    final motes = await characterRepository.getMageMotes(caster.id);
    final result = applyInteraction(motes, skillData,
        cap: MageMotes.capForLevel(caster.level));
    if (result.motes != null) {
      await characterRepository.updateMageMotes(result.motes!);
      _recordChange(motes, result.motes!, skillId: skillData.id);
    }
    if (result.motesConsumed > 0) {
      await GameAchievements(characterRepository.db).count(
          caster.id, AchievementMetrics.motesSpent,
          by: result.motesConsumed);
    }
    return result;
  }

  // Banks one mote of [element] outside a cast's own generation (reactions
  // add one on top of it). Returns the result; it fizzles at the cap.
  Future<MoteInteractionResult> bank(
      MoteElement element, Character caster) async {
    final motes = await characterRepository.getMageMotes(caster.id);
    final generated =
        motes.generate(element, cap: MageMotes.capForLevel(caster.level));
    final fizzled = identical(generated, motes);
    if (!fizzled) {
      await characterRepository.updateMageMotes(generated);
      _recordChange(motes, generated);
    }
    return MoteInteractionResult(
        motes: generated, moteGenerated: !fizzled, moteFizzled: fizzled);
  }

  // Combat events for what a bank change moved.
  static void _recordChange(MageMotes before, MageMotes after,
      {String? skillId}) {
    CombatEvents.resource(
        CombatResource.fireMote, after.fireMotes - before.fireMotes,
        skillId: skillId);
    CombatEvents.resource(
        CombatResource.iceMote, after.iceMotes - before.iceMotes,
        skillId: skillId);
  }

  // The bank empties when the quest ends (cleared, fled or dead — vault:
  // Skills Overview, class-resource lifetime).
  Future<void> emptyBank(String characterId) =>
      characterRepository.updateMageMotes(MageMotes(characterId: characterId));
}
