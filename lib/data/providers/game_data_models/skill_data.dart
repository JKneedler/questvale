import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';

enum SkillType {
  active,
  passive,
}

enum SkillTargetingType {
  self,
  singleEnemy,
  allEnemies,
}

// A skill button's rim is the colour of the skill's build; core skills that
// every build uses are grey (vault: Color Palette → Skill Button Colours,
// 2026-12-29, replacing colour by damage type). Saved in skills.json by
// index only — never in the database — so the order can change as long as
// skills.json changes with it.
enum SkillButtonColor {
  core,
  pyromancer,
  cryomancer,
  duelist,
  juggernaut,
  berserker,
  vanguard,
  assassin,
  // The Rogue's Poison build (its skill tables call it Stalker).
  poison,
  trickster;

  // Every button's recessed plate is this one neutral near-black, whatever
  // the rim, so icon art of any colour reads on any button (vault: Bubble
  // Style → Skill button).
  static const Color plateColor = Color(0xFF26262D);

  // The button's rim.
  Color get primaryColor => {
        SkillButtonColor.core: const Color(0xFF7D7F8A),
        SkillButtonColor.pyromancer: const Color(0xFFC22F27),
        SkillButtonColor.cryomancer: const Color(0xFF367AE0),
        SkillButtonColor.duelist: const Color(0xFF6A2BAA),
        SkillButtonColor.juggernaut: const Color(0xFF3184DD),
        SkillButtonColor.berserker: const Color(0xFFD92C26),
        SkillButtonColor.vanguard: const Color(0xFFDDA82C),
        SkillButtonColor.assassin: const Color(0xFFC11F48),
        SkillButtonColor.poison: const Color(0xFF6EBA21),
        SkillButtonColor.trickster: const Color(0xFF994EDA),
      }[this]!;
}

// Saved in skills.json by index. Weapons have no damage type (vault:
// Combat Formulas, 2026-12-26), so there is no "weapon type" entry: the
// basic attack is Physical.
enum SkillDamageType {
  physical,
  fire,
  ice,
  poison;

  String get name => {
        SkillDamageType.physical: 'Physical',
        SkillDamageType.fire: 'Fire',
        SkillDamageType.ice: 'Ice',
        SkillDamageType.poison: 'Poison',
      }[this]!;

  // Same hex values as DamageType's own colors (helpers/shared_enums.dart).
  Color get color => {
        SkillDamageType.physical: const Color(0xffD4A373),
        SkillDamageType.fire: const Color(0xffFF6B3D),
        SkillDamageType.ice: const Color(0xff3DA9FF),
        SkillDamageType.poison: const Color(0xff9BDB3B),
      }[this]!;
}

// What a skill does to the caster's Mote bank on a successful cast — see
// the vault's Mage skill tree. Deliberately independent of a damage
// component's own damageType (a skill's element and its mote behavior are
// separate axes, even though every Tier 1 skill happens to couple them):
// Frost Armor is Ice-flavored but touches no motes at all, hence `none` as
// a real, common value rather than moteElement simply being left null on
// non-Mage skills only.
// Saved in skills.json by index; new kinds go at the end.
enum MoteInteractionType {
  none,
  // +1 mote of moteElement per cast, however many enemies it hits.
  generate,
  // Spends every banked mote of moteElement (Ember Burst, Kindle, Combust…).
  consume,
  // Spends one Fire and one Ice (Frostfire Spark, Frostfire Ascendance).
  consumeOneOfEach,
  // Spends every banked mote of both elements (Convergence).
  consumeAllBoth,
}

// A hard require-gate (vault: Mage skill tree): the cast is refused unless
// the bank holds at least this many of each element. Combust needs 2 Fire,
// Pyroclasm 3, Frostfire Spark 1 + 1, Convergence 2 + 2.
class MoteRequirement {
  final int fire;
  final int ice;

  const MoteRequirement({this.fire = 0, this.ice = 0});

  static const none = MoteRequirement();

  bool get isNone => fire <= 0 && ice <= 0;

  int of(MoteElement element) => element == MoteElement.fire ? fire : ice;

  factory MoteRequirement.fromJson(Map<String, dynamic> json) =>
      MoteRequirement(
        fire: json['fire'] as int? ?? 0,
        ice: json['ice'] as int? ?? 0,
      );

  @override
  String toString() => 'MoteRequirement(fire: $fire, ice: $ice)';
}

// A Warrior skill's Rage price (vault: Warrior skill tree, "Spending
// Rage"): a fixed [amount] ("rage": {"cost": 30}), or spend-all with a
// minimum ("rage": {"all": true, "min": 50}) for the finishers. A skill the
// bar can't pay for is refused before AP is spent.
class RageCost {
  final int amount;
  final bool spendAll;

  const RageCost({this.amount = 0, this.spendAll = false});

  static const none = RageCost();

  bool get isNone => amount <= 0 && !spendAll;

  // The Rage the bar must hold to cast.
  int get minimum => amount;

  factory RageCost.fromJson(Map<String, dynamic> json) {
    final all = json['all'] as bool? ?? false;
    return RageCost(
      amount: (all ? json['min'] : json['cost']) as int? ?? 0,
      spendAll: all,
    );
  }

  @override
  String toString() => 'RageCost(amount: $amount, spendAll: $spendAll)';
}

// A Rogue ambush's Shadow price (vault: Rogue skill tree, "Shadow"):
// "shadow": {"min": 40} — it needs at least [minimum] Shadow and spends the
// whole bar, scaling with what it spent (SkillCastContext.shadowSpent).
// Death Mark's "needs a full bar" is a minimum of 100. Ordinary skills have
// no price. A cast the bar can't pay is refused before AP is spent.
class ShadowCost {
  final int minimum;

  const ShadowCost({this.minimum = 0});

  static const none = ShadowCost();

  bool get isNone => minimum <= 0;

  factory ShadowCost.fromJson(Map<String, dynamic> json) =>
      ShadowCost(minimum: json['min'] as int? ?? 0);

  @override
  String toString() => 'ShadowCost(minimum: $minimum)';
}

// What kind of Rogue skill a cast is (vault: Rogue skill tree, "Two kinds
// of Rogue skill", Tricks, Tier 1 notes). It decides whether the cast
// counts as an attack, which restarts Shadow's lurk delay. Saved in
// skills.json by index ("category"); appended only. Other classes leave it
// at ordinary, and nothing reads it for them.
enum SkillCategory {
  // Costs no Shadow; an attack (pauses the refill) unless marked
  // "attack": false (Dormant Toxin, Spring).
  ordinary,
  // Needs a minimum of Shadow and spends the whole bar; an attack.
  ambush,
  // Rigs an enemy (Tripwire, Mirror…); not an attack.
  trick,
  // A buff on the Rogue (Shadowstep, Vanish); not an attack.
  selfBuff,
  // The class's basic attack (Quick Strike): no Shadow interaction at all
  // (the cross-class basic attack rule), so not an attack for the lurk.
  basic;

  // Whether a skill of this kind restarts the lurk delay by default.
  bool get isAttackByDefault =>
      this == SkillCategory.ordinary || this == SkillCategory.ambush;
}

// A hard condition a cast must meet, checked at cast time before AP is
// spent (vault: Warrior skill tree, Tier 3 "hard gates"; "gate": 1–3 in
// skills.json). Appended only.
enum SkillGate {
  none,
  // The target must be Open (Sundering Strike).
  openTarget,
  // The caster must hold a Shield (Shield Slam).
  shield,
  // The caster must be below 50% of max HP (Rampage).
  belowHalfHealth,
  // At least two living enemies must be Open (Onslaught).
  twoOpenEnemies,
  // Rogue Tier 3 (appended by C11): the target must be Exposed
  // (Eviscerate), carry at least 5 Poison stacks (Fester), or be Rigged
  // (Spring).
  exposedTarget,
  fivePoisonTarget,
  riggedTarget;

  static const poisonStacksNeeded = 5;

  // The line a blocked skill shows.
  String get needs {
    switch (this) {
      case SkillGate.none:
        return '';
      case SkillGate.openTarget:
        return 'Needs an Open target';
      case SkillGate.shield:
        return 'Needs a Shield';
      case SkillGate.belowHalfHealth:
        return 'Needs you below half health';
      case SkillGate.twoOpenEnemies:
        return 'Needs 2 Open enemies';
      case SkillGate.exposedTarget:
        return 'Needs an Exposed target';
      case SkillGate.fivePoisonTarget:
        return 'Needs a target with 5 Poison';
      case SkillGate.riggedTarget:
        return 'Needs a Rigged target';
    }
  }

  // Whether the gate is met. [targetOpen] matters only for openTarget
  // (null = no target chosen yet: met if any enemy is Open); [openEnemies]
  // only for twoOpenEnemies. The Rogue's take the target's state
  // ([targetExposed], [targetPoisonStacks], [targetRigged]). Pure.
  bool met({
    bool targetOpen = false,
    int openEnemies = 0,
    bool hasShield = false,
    int currentHealth = 0,
    int maxHealth = 1,
    bool targetExposed = false,
    int targetPoisonStacks = 0,
    bool targetRigged = false,
  }) {
    switch (this) {
      case SkillGate.none:
        return true;
      case SkillGate.openTarget:
        return targetOpen;
      case SkillGate.shield:
        return hasShield;
      case SkillGate.belowHalfHealth:
        return currentHealth < maxHealth * 0.5;
      case SkillGate.twoOpenEnemies:
        return openEnemies >= 2;
      case SkillGate.exposedTarget:
        return targetExposed;
      case SkillGate.fivePoisonTarget:
        return targetPoisonStacks >= poisonStacksNeeded;
      case SkillGate.riggedTarget:
        return targetRigged;
    }
  }
}

// What a single numeric knob on a skill actually does — see the Skill
// System Foundations ticket, subtask 6. Replaces the old fixed
// primaryBaseValue/secondaryBaseValue pair, which was already straining
// under Tier 1 (Hoarfrost Burst needs damage AND shield off two different
// values) and wouldn't fit several roadmapped Tier 2 skills (Thermal
// Shift's stance-alternation, Meteor Storm's multi-hit). A skill now
// declares a `List<SkillEffectComponent>` instead, and execute()
// implementations read components by kind (see SkillData's damageEffect/
// shieldEffect/statusEffectChances/statModifierEffects getters) rather
// than by position.
enum SkillEffectKind {
  damage,
  shield,
  statusEffectChance,
  // A passive's flat stat bonus (Elemental Affinity's fireDamage/iceDamage,
  // Kindling Spirit's burnDamage/shieldStrength, ...) — see BasePassiveSkill.statModifiers,
  // which reads these instead of hardcoding its own numbers.
  statModifier,
  // A status's own number at this level, tagged with statusEffectType:
  // Kindle's Burn per stack per tick (fraction of attack power), Ice
  // Spike's Freeze (hours). Appended.
  statusMagnitude,
  // A heal as a share of max HP (Second Wind). Appended.
  heal,
}

class SkillEffectComponent {
  final SkillEffectKind kind;
  final double baseValue;
  // Flat per-level increment on top of baseValue — replaces the old
  // primaryValueScaler/secondaryValueScaler fields. Consumed by
  // valueAtLevel below now that the Skills UI ticket's leveling/unlock
  // system gives CharacterSkill.level somewhere real to come from.
  final double? valueScaler;
  // Only meaningful for kind == damage — which element this component's
  // damage is. Lives per-component (not per-skill, as the old top-level
  // SkillData.damageType did) so a future hybrid skill can have e.g. one
  // Fire damage component and one Ice damage component side by side.
  final SkillDamageType? damageType;
  // Only meaningful for kind == statusEffectChance — which status effect
  // this component's proc chance applies to.
  final StatusEffectType? statusEffectType;
  // Only meaningful for kind == statModifier — which stat this passive's
  // bonus affects. Null is valid (the component then only supplies its
  // baseValue for description text and contributes no stat).
  final StatModifierType? statModifierType;

  const SkillEffectComponent({
    required this.kind,
    required this.baseValue,
    this.valueScaler,
    this.damageType,
    this.statusEffectType,
    this.statModifierType,
  });

  // Linear Lv1→Lv5 interpolation matching the vault's Mage skill tree
  // table: baseValue is the level-1 value, valueScaler is the flat
  // per-level increment, so level 5 lands on baseValue + valueScaler*4 —
  // e.g. Firebolt's documented 150% → 300% is baseValue: 1.5, valueScaler:
  // 0.375 (1.5 + 0.375*4 = 3.0). A component with no valueScaler (most
  // statusEffectChance/statModifier components today) is flat regardless
  // of level — level 1 is just as valid an input as any other since
  // baseValue + 0*(level-1) is always baseValue.
  double valueAtLevel(int level) =>
      valueScaler == null ? baseValue : baseValue + valueScaler! * (level - 1);

  @override
  String toString() =>
      'SkillEffectComponent(kind: $kind, baseValue: $baseValue, valueScaler: $valueScaler, damageType: $damageType, statusEffectType: $statusEffectType, statModifierType: $statModifierType)';

  factory SkillEffectComponent.fromJson(Map<String, dynamic> json) {
    return SkillEffectComponent(
      kind: SkillEffectKind.values[json['kind'] as int],
      baseValue: (json['baseValue'] as num).toDouble(),
      valueScaler: (json['valueScaler'] as num?)?.toDouble(),
      damageType: json['damageType'] != null
          ? SkillDamageType.values[json['damageType'] as int]
          : null,
      statusEffectType: json['statusEffectType'] != null
          ? StatusEffectType.values[json['statusEffectType'] as int]
          : null,
      statModifierType: json['statModifierType'] != null
          ? StatModifierType.values[json['statModifierType'] as int]
          : null,
    );
  }
}

class SkillData {
  final String id;
  final CharacterClass characterClass;
  final int tier;
  final String name;
  final String description;
  final String iconPath;
  final SkillButtonColor buttonColor;
  final SkillType type;
  final int? apCost;
  // Hours; fractional (e.g. 0.5 for Firebolt) — not every Tier 1 cooldown
  // lands on a whole hour, unlike enemy attack timers so far.
  final double? cooldown;
  final SkillTargetingType? targetingType;
  final List<SkillEffectComponent> effects;
  // Defaults to none/null for every non-Mage skill, and for Mage skills
  // that don't touch the bank (Arcane Bolt, Frost Armor, the passives).
  final MoteInteractionType moteInteraction;
  final MoteElement? moteElement;
  // From skills.json "moteRequires" ({"fire": 2}); see moteRequirement for
  // the gate actually enforced.
  final MoteRequirement declaredMoteRequirement;
  // The active skill's Mastery (vault: each class's Mastery tables): its
  // name and what it adds, shown on the skill tree. Null until written.
  final String? masteryName;
  final String? masteryDescription;
  // The Mastery as it reads in combat, part of the skill's description,
  // with its token-scaled numbers as {base>max} (see masteryCombatText).
  final String? masteryText;
  // Warrior skills: what the cast takes from the Rage bar.
  final RageCost rageCost;
  // A hard condition checked at cast time (Tier 3 Warrior skills).
  final SkillGate gate;
  // Rogue skills: the kind of skill, and whether casting it counts as an
  // attack for Shadow's lurk delay (the category's default unless
  // skills.json says "attack": false or true).
  final SkillCategory category;
  final bool? declaredAttack;
  // Rogue ambushes: the Shadow they need (they spend the whole bar).
  final ShadowCost shadowCost;

  const SkillData({
    required this.id,
    required this.characterClass,
    required this.tier,
    required this.name,
    required this.description,
    required this.iconPath,
    required this.type,
    required this.buttonColor,
    this.apCost,
    this.cooldown,
    this.targetingType,
    this.effects = const [],
    this.moteInteraction = MoteInteractionType.none,
    this.moteElement,
    this.declaredMoteRequirement = MoteRequirement.none,
    this.masteryName,
    this.masteryDescription,
    this.masteryText,
    this.rageCost = RageCost.none,
    this.gate = SkillGate.none,
    this.category = SkillCategory.ordinary,
    this.declaredAttack,
    this.shadowCost = ShadowCost.none,
  });

  // Whether this cast restarts the Rogue's lurk delay (vault: Rogue skill
  // tree — ordinary and ambush skills do; tricks, self-buffs, the basic
  // attack and non-damaging casts don't).
  bool get isAttack => declaredAttack ?? category.isAttackByDefault;

  bool get isAmbush => category == SkillCategory.ambush;

  // The gate a cast must pass. A declared one wins; otherwise a spender
  // needs something to spend (decided 2026-12-23: a consume-all skill
  // needs one mote of its element, one-of-each needs one of each), so it
  // never costs AP for nothing.
  MoteRequirement get moteRequirement {
    if (!declaredMoteRequirement.isNone) return declaredMoteRequirement;
    switch (moteInteraction) {
      case MoteInteractionType.none:
      case MoteInteractionType.generate:
        return MoteRequirement.none;
      case MoteInteractionType.consume:
        if (moteElement == null) return MoteRequirement.none;
        return moteElement == MoteElement.fire
            ? const MoteRequirement(fire: 1)
            : const MoteRequirement(ice: 1);
      case MoteInteractionType.consumeOneOfEach:
        return const MoteRequirement(fire: 1, ice: 1);
      case MoteInteractionType.consumeAllBoth:
        return const MoteRequirement(fire: 1, ice: 1);
    }
  }

  // Every damage component, in order (a hybrid has a Fire and an Ice one).
  List<SkillEffectComponent> get damageEffects =>
      effects.where((e) => e.kind == SkillEffectKind.damage).toList();

  // A Frostfire skill: its hit deals Fire and Ice parts (vault: Mage skill
  // tree). Hybrids generate no mote of their own.
  bool get isHybrid {
    final types = damageEffects.map((e) => e.damageType).toSet();
    return types.contains(SkillDamageType.fire) &&
        types.contains(SkillDamageType.ice);
  }

  // The one damage component a skill has this pass — every Tier 1 skill
  // that deals damage has exactly one. A skill with more than one (a
  // future hybrid multi-element hit) will need its consumer to read
  // `effects` directly instead of this convenience getter; that's a
  // deliberate limitation, not an oversight — see the ticket's out-of-scope
  // note on not building Tier 2 content here.
  SkillEffectComponent? get damageEffect =>
      effects.firstWhereOrNull((e) => e.kind == SkillEffectKind.damage);

  SkillEffectComponent? get shieldEffect =>
      effects.firstWhereOrNull((e) => e.kind == SkillEffectKind.shield);

  SkillEffectComponent? get healEffect =>
      effects.firstWhereOrNull((e) => e.kind == SkillEffectKind.heal);

  List<SkillEffectComponent> get statusEffectChances => effects
      .where((e) => e.kind == SkillEffectKind.statusEffectChance)
      .toList();

  // The element a cast counts as for Cadence: a single-element skill's
  // damage type, else the mote element it touches. Hybrids and skills with
  // neither (Arcane Bolt, Frost Armor) return null and leave Cadence alone.
  MoteElement? get castElement {
    if (isHybrid) return null;
    switch (damageEffect?.damageType) {
      case SkillDamageType.fire:
        return MoteElement.fire;
      case SkillDamageType.ice:
        return MoteElement.ice;
      default:
        return moteElement;
    }
  }

  // The statusMagnitude component for [type], if this skill has one.
  SkillEffectComponent? statusMagnitude(StatusEffectType type) =>
      effects.firstWhereOrNull((e) =>
          e.kind == SkillEffectKind.statusMagnitude &&
          e.statusEffectType == type);

  List<SkillEffectComponent> get statModifierEffects =>
      effects.where((e) => e.kind == SkillEffectKind.statModifier).toList();

  @override
  String toString() {
    return 'SkillData(id: $id, characterClass: $characterClass, tier: $tier, name: $name, description: $description, iconPath: $iconPath, type: $type, apCost: $apCost, cooldown: $cooldown, targetingType: $targetingType, effects: $effects, moteInteraction: $moteInteraction, moteElement: $moteElement)';
  }

  factory SkillData.fromJson(Map<String, dynamic> json) {
    return SkillData(
      id: json['id'] as String,
      characterClass: CharacterClass.values[json['class'] as int],
      tier: json['tier'] as int,
      name: json['name'] as String,
      description: json['description'] as String,
      iconPath: json['iconPath'] as String,
      type: SkillType.values[json['type'] as int],
      buttonColor: SkillButtonColor.values[json['buttonColor'] as int],
      apCost: json['apCost'] as int?,
      cooldown: (json['cooldown'] as num?)?.toDouble(),
      targetingType: json['targetingType'] != null
          ? SkillTargetingType.values[json['targetingType'] as int]
          : null,
      effects: json['effects'] != null
          ? (json['effects'] as List<dynamic>)
              .map((e) =>
                  SkillEffectComponent.fromJson(e as Map<String, dynamic>))
              .toList()
          : const [],
      moteInteraction: json['moteInteraction'] != null
          ? MoteInteractionType.values[json['moteInteraction'] as int]
          : MoteInteractionType.none,
      moteElement: json['moteElement'] != null
          ? MoteElement.values[json['moteElement'] as int]
          : null,
      declaredMoteRequirement: json['moteRequires'] != null
          ? MoteRequirement.fromJson(
              json['moteRequires'] as Map<String, dynamic>)
          : MoteRequirement.none,
      masteryName: json['masteryName'] as String?,
      masteryDescription: json['masteryDescription'] as String?,
      masteryText: json['masteryText'] as String?,
      rageCost: json['rage'] != null
          ? RageCost.fromJson(json['rage'] as Map<String, dynamic>)
          : RageCost.none,
      gate: SkillGate.values[json['gate'] as int? ?? 0],
      category: SkillCategory.values[json['category'] as int? ?? 0],
      declaredAttack: json['attack'] as bool?,
      shadowCost: json['shadow'] != null
          ? ShadowCost.fromJson(json['shadow'] as Map<String, dynamic>)
          : ShadowCost.none,
    );
  }
}
