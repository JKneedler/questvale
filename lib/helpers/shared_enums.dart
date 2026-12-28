import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/constants.dart';

enum CharacterClass {
  warrior,
  rogue,
  mage;

  int get baseMaxHealth {
    switch (this) {
      case CharacterClass.warrior:
        return 100;
      case CharacterClass.rogue:
        return 80;
      case CharacterClass.mage:
        return 60;
    }
  }

  // Max HP gained per level past 1: 5% of the class base, so every class
  // ends at ×6.95 its base at level 120 (vault: Level Base Values).
  int get healthPerLevel {
    switch (this) {
      case CharacterClass.warrior:
        return 5;
      case CharacterClass.rogue:
        return 4;
      case CharacterClass.mage:
        return 3;
    }
  }

  // The classes a new character can pick. A class goes in here once it's
  // built (Warrior: C7, Rogue: C11), together with its starterSkillId;
  // until then the New character page shows it as "Not ready yet".
  static const playable = {
    CharacterClass.mage,
    CharacterClass.warrior,
    CharacterClass.rogue
  };

  bool get isPlayable => playable.contains(this);

  String get label {
    switch (this) {
      case CharacterClass.warrior:
        return 'Warrior';
      case CharacterClass.rogue:
        return 'Rogue';
      case CharacterClass.mage:
        return 'Mage';
    }
  }

  // The class's free basic attack, the one skill a new character starts
  // with (vault: Character Select, "New character page").
  String? get starterSkillId {
    switch (this) {
      case CharacterClass.warrior:
        return 'warrior-1-slash';
      case CharacterClass.rogue:
        return 'rogue-1-quick_strike';
      case CharacterClass.mage:
        return 'mage-1-arcane_bolt';
    }
  }
}

enum Rarity {
  common,
  uncommon,
  rare,
  epic,
  legendary;

  // Raise Rarity from this rarity to the next, in Q (one full quest's gold
  // in the item's tier; vault: Equipment/Forge, "Cost to Forge"): 1, 2, 4
  // and 8 Q. Null for Legendary, which can't be raised.
  int? get raiseRarityQuests {
    switch (this) {
      case Rarity.common:
        return 1;
      case Rarity.uncommon:
        return 2;
      case Rarity.rare:
        return 4;
      case Rarity.epic:
        return 8;
      case Rarity.legendary:
        return null;
    }
  }

  // The gold to raise this rarity, given [questGold] (Q) for the item's
  // tier. Null for Legendary.
  int? raiseRarityGoldCost(int questGold) {
    final quests = raiseRarityQuests;
    return quests == null ? null : quests * questGold;
  }

  // The item's tier's upgrade material needed for the same step: twice
  // the Q count (2, 4, 8, 16). Null for Legendary.
  int? get raiseRarityMaterialCost {
    final quests = raiseRarityQuests;
    return quests == null ? null : quests * 2;
  }

  // Raise Tier's rarity multiplier (vault: Equipment/Forge, "Raise Tier"):
  // the rarer the item, the more carrying it up a tier costs.
  double get raiseTierMultiplier {
    switch (this) {
      case Rarity.common:
        return 1;
      case Rarity.uncommon:
        return 1.5;
      case Rarity.rare:
        return 2;
      case Rarity.epic:
        return 3;
      case Rarity.legendary:
        return 4;
    }
  }

  // The rarity's Main/Light/Dark tones (the vault's Color Palette "Rarity
  // Level Colors" table).
  QvPixelColors get pixelColors {
    switch (this) {
      case Rarity.common:
        return QvPixelColors.rarityCommon;
      case Rarity.uncommon:
        return QvPixelColors.rarityUncommon;
      case Rarity.rare:
        return QvPixelColors.rarityRare;
      case Rarity.epic:
        return QvPixelColors.rarityEpic;
      case Rarity.legendary:
        return QvPixelColors.rarityLegendary;
    }
  }
}

// Mage's two mote colors — deliberately the same hexes as DamageType's
// fire/ice (the vault's Color Palette notes they're meant to match), kept
// as its own enum rather than reusing DamageType since a mote's element and
// a skill's damage type are conceptually distinct, even though every Tier 1
// skill happens to couple them 1:1.
enum MoteElement {
  fire,
  ice;

  Color get color {
    switch (this) {
      case MoteElement.fire:
        return FIRE_MOTE_COLOR;
      case MoteElement.ice:
        return ICE_MOTE_COLOR;
    }
  }
}

enum DamageType {
  physical,
  fire,
  ice,
  poison;

  String get label {
    switch (this) {
      case DamageType.physical:
        return 'Physical';
      case DamageType.fire:
        return 'Fire';
      case DamageType.ice:
        return 'Ice';
      case DamageType.poison:
        return 'Poison';
    }
  }

  Color get color {
    switch (this) {
      case DamageType.physical:
        return Color(0xffD4A373);
      case DamageType.fire:
        return Color(0xffFF6B3D);
      case DamageType.ice:
        return Color(0xff3DA9FF);
      // case DamageType.air:
      // return Color(0xffD8F4FF);
      case DamageType.poison:
        return Color(0xff9BDB3B);
      // case DamageType.holy:
      //   return Color(0xffFFF275);
      // case DamageType.dark:
      //   return Color(0xff8E5CFF);
      default:
        return Colors.grey;
    }
  }
}

// See the vault's Status Effects note. burn/slow/shield are implemented
// end-to-end (Skill System Foundations subtasks 3–4) — freeze/weakness
// exist here so the model/enum shape doesn't need revisiting when they're
// built later, per subtask 3's "model should support them generically"
// scope note. shield is appended last (not from the vault's Status Effects
// note, which predates it) rather than inserted alongside freeze/weakness,
// so no already-persisted StatusEffectInstance/ScheduledTimer row's
// `effectType.index` is reinterpreted.
enum StatusEffectType {
  burn,
  slow,
  freeze,
  // Weakness is typed, one form per damage type (B10). This slot (index 3)
  // was the untyped Weakness, which nothing ever applied, so it became the
  // Fire form without a migration.
  weaknessFire,
  shield,
  // Appended by C12 (B10's statuses) so no saved index moves.
  poison,
  weaknessPoison,
  // The Physical form lowers Armor by a % (the Warrior's Sunder).
  weaknessPhysical,
  exposed,
  // Self-buffs (vault: Status Effects, four kinds — self-buffs are defined
  // per skill). Appended by C10. Hoarfrost Burst's Mastery: an enemy whose
  // hit lands on your shield is Slowed.
  hoarfrostAegis,
  // Cadence (Tier 3 passive): stacks = the alternation streak (0–3),
  // magnitude = the MoteElement index of the last elemental cast.
  cadence,
  // Whiteout (Blizzard's Mastery): a lingering storm held by the caster.
  // It ticks every 3h on the shared tick engine, hitting every enemy for
  // magnitude raw Ice damage; stacks hold its % bonus against Slowed or
  // Frozen enemies (Blizzard's rule). Self-firing: no crit, no reactions.
  whiteout,
  // Frostfire Ascendance (Tier 5): for 12h every Fire or Ice hit you cast
  // gains the other element's part. magnitude = time Undying Ascendance
  // has added so far (ms).
  ascendance,
  // Warrior self-buffs (C7), appended. War Cry (Tier 1): magnitude = its
  // +% damage for 12h, added to every hit's +% pool.
  warCry,
  // Brace (Tier 1): marks the shield as Brace's, so hits that land on it
  // give +25% Rage. Ends with the shield (or its 12h).
  braced,
  // Retaliate (Tier 2): for 12h each direct enemy attack strikes back for
  // magnitude × its raw size (WarriorCombatHooks).
  retaliate,
  // Challenger's Mark (Challenge's Mastery): magnitude = +% damage for
  // 12h, added to every hit's pool, gained when the Marked enemy's hit
  // lands.
  challengersMark,
  // Sanguine Rush (Bloodletting's Mastery): lifesteal is doubled while it
  // lasts (3h → 6h).
  sanguineRush,
  // Momentum (Tier 3 passive): stacks = Openings spent (max 5), magnitude
  // = their +% damage, for 12h from the latest.
  momentum,
  // Frenzied Rampage (Rampage's Mastery): hits on you give double Rage.
  frenziedRampage,
  // Battle Trance (Second Wind's Mastery): immune to new DoTs.
  battleTrance,
  // Frenzy (Tier 4 passive): stacks = Frenzy stacks (max 5) from Rage past
  // the cap, magnitude = their +% damage; one shared 6h timer.
  frenzy,
  // Aegis Rebound (Earthshaker's Mastery): the Shield regrows. Magnitude =
  // HP per whole hour, stacks = hours already paid (vault: 6h).
  aegisRebound,
  // Unbreakable (Tier 5 stance): retaliation strikes back for the whole
  // raw hit, and the Shield regrows (magnitude = HP per hour, stacks =
  // hours paid; 12h).
  unbreakable,
  // Rallying Banner (Call to Arms' Mastery): every enemy that hits you is
  // left Open twice.
  rallyingBanner,
  // Rogue self-buffs (C11), appended. Shadowstep (Tier 1): for 12h the
  // next enemy attack on you deals 50% less (stacks 2 while that part is
  // unused, 1 once used) and your next damaging cast gets +magnitude crit
  // chance (0 once used). It ends when both are used.
  shadowstep,
  // Vanish (Tier 2): the next attack on you deals magnitude less (stacks
  // 1), or misses entirely with Smoke and Mirrors (stacks 2). Used up by
  // that attack.
  vanish,
  // Miasma (Toxic Cloud's Mastery): for 12h each enemy attack adds
  // magnitude Poison stacks to the attacker.
  miasma,
  // Vanishing Act (Smoke Bomb's Mastery): none of the Rogue's hits pause the Shadow refill.
  vanishingAct,
  // Puppet Master (Rogue Tier 5 stance): every enemy attack is turned onto another enemy.
  puppetMaster,
  // Ice Weakness (appended by C8): lowers Ice resist, like the other
  // forms. B11's undead and crystals put it on the player.
  weaknessIce;

  // A field the caster holds that hits enemies on its own clock.
  bool get isField => this == StatusEffectType.whiteout;

  // A temporary state a skill puts on its caster ("your next X does Y").
  // Status Duration and Tenacity never touch these.
  bool get isSelfBuff =>
      this == StatusEffectType.hoarfrostAegis ||
      this == StatusEffectType.cadence ||
      this == StatusEffectType.ascendance ||
      this == StatusEffectType.warCry ||
      this == StatusEffectType.braced ||
      this == StatusEffectType.retaliate ||
      this == StatusEffectType.challengersMark ||
      this == StatusEffectType.sanguineRush ||
      this == StatusEffectType.momentum ||
      this == StatusEffectType.frenziedRampage ||
      this == StatusEffectType.battleTrance ||
      this == StatusEffectType.frenzy ||
      this == StatusEffectType.aegisRebound ||
      this == StatusEffectType.unbreakable ||
      this == StatusEffectType.rallyingBanner ||
      this == StatusEffectType.shadowstep ||
      this == StatusEffectType.vanish ||
      this == StatusEffectType.miasma ||
      this == StatusEffectType.vanishingAct ||
      this == StatusEffectType.puppetMaster;

  // Whether this effect ticks on its own recurring ScheduledTimer
  // (statusEffectTick — deals periodic damage) vs. just sitting inert until
  // a one-shot statusEffectExpiry timer removes it (every other effect: a
  // rate modifier, a stat modifier, or a shield, not a DoT).
  bool get ticks =>
      this == StatusEffectType.burn ||
      this == StatusEffectType.poison ||
      this == StatusEffectType.whiteout;

  // The most stacks a stacking DoT holds by default (vault: Status
  // Effects). Burn and Poison are both 10; Eternal Flame and Pandemic
  // raise theirs to 15 through the apply call's stackCap.
  int get stackCap => 10;

  // The element a ticking effect's damage is, so each tick can go through
  // the target's resist % (B6), and so 100% resist to it blocks the DoT
  // (B10). Null for effects that deal no damage.
  DamageType? get damageType {
    switch (this) {
      case StatusEffectType.burn:
        return DamageType.fire;
      case StatusEffectType.poison:
        return DamageType.poison;
      default:
        return null;
    }
  }

  // The damage type a Weakness form lowers the defence against; null for
  // every other effect.
  DamageType? get weaknessDamageType {
    switch (this) {
      case StatusEffectType.weaknessFire:
        return DamageType.fire;
      case StatusEffectType.weaknessPoison:
        return DamageType.poison;
      case StatusEffectType.weaknessPhysical:
        return DamageType.physical;
      case StatusEffectType.weaknessIce:
        return DamageType.ice;
      default:
        return null;
    }
  }

  bool get isWeakness => weaknessDamageType != null;

  // Statuses that carry a charge (vault: Status Effects, Master Status
  // List): Burn, Slow and Freeze fuel the Mage's reactions.
  bool get chargeable =>
      this == StatusEffectType.burn ||
      this == StatusEffectType.slow ||
      this == StatusEffectType.freeze;

  // The Weakness form for [damageType] (Ice's appended by C8).
  static StatusEffectType? weaknessFor(DamageType damageType) {
    switch (damageType) {
      case DamageType.fire:
        return StatusEffectType.weaknessFire;
      case DamageType.poison:
        return StatusEffectType.weaknessPoison;
      case DamageType.physical:
        return StatusEffectType.weaknessPhysical;
      case DamageType.ice:
        return StatusEffectType.weaknessIce;
    }
  }

  // Status Duration gear and Tenacity touch every status except Shield
  // (vault: Equipment Modifiers — never self-buffs, markers or Shield).
  bool get durationGearApplies =>
      this != StatusEffectType.shield && !isSelfBuff && !isField;

  // Capitalized label for matching a skill's own description text (e.g.
  // "20% chance to apply Burn") — deliberately not the same as this enum's
  // built-in `.name`, which stays the raw lowercase value already
  // persisted as a ScheduledTimer payload (status_effect_service.dart)
  // and can't change without breaking that.
  String get label => {
        StatusEffectType.burn: 'Burn',
        StatusEffectType.slow: 'Slow',
        StatusEffectType.freeze: 'Freeze',
        StatusEffectType.weaknessFire: 'Fire Weakness',
        StatusEffectType.shield: 'Shield',
        StatusEffectType.poison: 'Poison',
        StatusEffectType.weaknessPoison: 'Poison Weakness',
        StatusEffectType.weaknessPhysical: 'Sunder',
        StatusEffectType.exposed: 'Exposed',
        StatusEffectType.hoarfrostAegis: 'Hoarfrost Aegis',
        StatusEffectType.cadence: 'Cadence',
        StatusEffectType.whiteout: 'Whiteout',
        StatusEffectType.ascendance: 'Frostfire Ascendance',
        StatusEffectType.warCry: 'War Cry',
        StatusEffectType.braced: 'Braced',
        StatusEffectType.retaliate: 'Retaliate',
        StatusEffectType.challengersMark: "Challenger's Mark",
        StatusEffectType.sanguineRush: 'Sanguine Rush',
        StatusEffectType.momentum: 'Momentum',
        StatusEffectType.frenziedRampage: 'Frenzied Rampage',
        StatusEffectType.battleTrance: 'Battle Trance',
        StatusEffectType.frenzy: 'Frenzy',
        StatusEffectType.aegisRebound: 'Aegis Rebound',
        StatusEffectType.unbreakable: 'Unbreakable',
        StatusEffectType.rallyingBanner: 'Rallying Banner',
        StatusEffectType.shadowstep: 'Shadowstep',
        StatusEffectType.vanish: 'Vanish',
        StatusEffectType.miasma: 'Miasma',
        StatusEffectType.vanishingAct: 'Vanishing Act',
        StatusEffectType.puppetMaster: 'Puppet Master',
        StatusEffectType.weaknessIce: 'Ice Weakness',
      }[this]!;

  // Same hex values as the damage type colours (vault: Color Palette) —
  // each elemental effect borrows its element's colour in chips and
  // description-text highlighting; Weakness takes the colour of the type
  // it weakens. Shield and Exposed aren't elemental, so null.
  Color? get color => {
        StatusEffectType.burn: const Color(0xffFF6B3D),
        StatusEffectType.slow: const Color(0xff3DA9FF),
        StatusEffectType.freeze: const Color(0xff3DA9FF),
        StatusEffectType.weaknessFire: const Color(0xffFF6B3D),
        StatusEffectType.shield: null,
        StatusEffectType.poison: const Color(0xff9BDB3B),
        StatusEffectType.weaknessPoison: const Color(0xff9BDB3B),
        StatusEffectType.weaknessPhysical: const Color(0xffD4A373),
        StatusEffectType.exposed: null,
        StatusEffectType.hoarfrostAegis: const Color(0xff3DA9FF),
        StatusEffectType.cadence: null,
        StatusEffectType.whiteout: const Color(0xff3DA9FF),
        StatusEffectType.ascendance: null,
        StatusEffectType.warCry: null,
        StatusEffectType.braced: null,
        StatusEffectType.retaliate: null,
        StatusEffectType.challengersMark: null,
        StatusEffectType.sanguineRush: null,
        StatusEffectType.momentum: null,
        StatusEffectType.frenziedRampage: null,
        StatusEffectType.battleTrance: null,
        StatusEffectType.frenzy: null,
        StatusEffectType.aegisRebound: null,
        StatusEffectType.unbreakable: null,
        StatusEffectType.rallyingBanner: null,
        StatusEffectType.shadowstep: null,
        StatusEffectType.vanish: null,
        StatusEffectType.miasma: null,
        StatusEffectType.vanishingAct: null,
        StatusEffectType.puppetMaster: null,
        StatusEffectType.weaknessIce: const Color(0xff3DA9FF),
      }[this];
}
