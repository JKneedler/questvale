import 'package:questvale/data/models/character.dart';
import 'package:questvale/helpers/shared_enums.dart';

// The Mage's element reactions — Thermal Shock (vault: Mage skill tree,
// Element Reactions). Pure rules; CombatService applies them.
//
// - Ice damage on a Burning target, or Fire damage on a Slowed or Frozen
//   target, reacts: it spends that status's charge and banks a mote of the
//   opposite element, on top of the cast's own generation.
// - Only cast hits react (DamageSource.cast); DoT ticks and other
//   self-firing damage never do.
// - Each application holds one charge (Twin Brand: two); a spent status
//   keeps working until reapplied.
// - Every hit part reacts on its own (a hybrid's Ice part and Fire part),
//   and an area hit reacts on every charged target: at most one reaction
//   per element per target per hit.
// - Off until the caster owns the Thermal Shock passive (opt-in).
class ReactionRules {
  static const thermalShockSkillId = 'mage-2-thermal_shock';

  static bool enabledFor(Character caster) =>
      caster.characterClass == CharacterClass.mage &&
      caster.skills.any((s) => s.skillId == thermalShockSkillId);

  // Which charged status a hit of [hitType] spends, given what's charged
  // on the target; null when it doesn't react. Fire spends a charged Slow
  // before a charged Freeze (either can fuel it; one reaction per hit).
  static StatusEffectType? statusToSpend(
    DamageType hitType, {
    required bool burnCharged,
    required bool slowCharged,
    required bool freezeCharged,
  }) {
    switch (hitType) {
      case DamageType.ice:
        return burnCharged ? StatusEffectType.burn : null;
      case DamageType.fire:
        if (slowCharged) return StatusEffectType.slow;
        if (freezeCharged) return StatusEffectType.freeze;
        return null;
      case DamageType.physical:
      case DamageType.poison:
        return null;
    }
  }

  // The mote a reaction banks: the opposite of the hit's element.
  static MoteElement bankedElement(DamageType hitType) =>
      hitType == DamageType.ice ? MoteElement.fire : MoteElement.ice;
}

// One reaction that fired during a cast, for the "Shock!" pop and the
// mote flying into the bank.
class ReactionEvent {
  final String enemyId;
  final StatusEffectType spentStatus;
  final MoteElement bankedElement;
  // The bank was full: the reaction fired (the charge is spent) but the
  // mote fizzled.
  final bool fizzled;

  const ReactionEvent({
    required this.enemyId,
    required this.spentStatus,
    required this.bankedElement,
    this.fizzled = false,
  });

  String get logLine =>
      'Thermal Shock: ${fizzled ? 'mote fizzled (bank full)' : '+1 ${bankedElement == MoteElement.fire ? 'Fire' : 'Ice'} mote'}';
}

// One line for a cast's reactions: "Thermal Shock! +2 Fire, +1 Ice" (or
// "… bank full" when every mote fizzled).
String reactionSummary(List<ReactionEvent> reactions) {
  final fire = reactions
      .where((r) => !r.fizzled && r.bankedElement == MoteElement.fire)
      .length;
  final ice = reactions
      .where((r) => !r.fizzled && r.bankedElement == MoteElement.ice)
      .length;
  final parts = [
    if (fire > 0) '+$fire Fire',
    if (ice > 0) '+$ice Ice',
  ];
  if (parts.isEmpty) return 'Thermal Shock! Bank full';
  final fizzled = reactions.any((r) => r.fizzled);
  return 'Thermal Shock! ${parts.join(', ')} mote${fire + ice > 1 ? 's' : ''}'
      '${fizzled ? ' (bank full)' : ''}';
}
