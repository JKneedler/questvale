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
  weakness,
  shield;

  // Whether this effect ticks on its own recurring ScheduledTimer
  // (statusEffectTick — deals periodic damage) vs. just sitting inert until
  // a one-shot statusEffectExpiry timer removes it (every other effect so
  // far — a rate modifier, a stat modifier, or a shield, not a DoT).
  bool get ticks => this == StatusEffectType.burn;

  // The most stacks a stacking effect can hold (vault: Status Effects,
  // Burn). Each effect sets its own; 10 is the default and Burn's.
  int get stackCap => 10;

  // The element a ticking effect's damage is, so each tick can go through
  // the target's resist % (B6). Null for effects that deal no damage.
  DamageType? get damageType =>
      this == StatusEffectType.burn ? DamageType.fire : null;

  // Capitalized label for matching a skill's own description text (e.g.
  // "20% chance to apply Burn") — deliberately not the same as this enum's
  // built-in `.name`, which stays the raw lowercase value already
  // persisted as a ScheduledTimer payload (status_effect_service.dart)
  // and can't change without breaking that.
  String get label => {
        StatusEffectType.burn: 'Burn',
        StatusEffectType.slow: 'Slow',
        StatusEffectType.freeze: 'Freeze',
        StatusEffectType.weakness: 'Weakness',
        StatusEffectType.shield: 'Shield',
      }[this]!;

  // Same hex values as SkillDamageType's fire/ice
  // (game_data_models/skill_data.dart) — burn and slow/freeze are
  // fire/ice-flavored effects respectively, so for now they borrow that
  // element's color in description-text highlighting rather than getting
  // a distinct color of their own. weakness/shield aren't elemental, so
  // null (no highlight) for those.
  Color? get color => {
        StatusEffectType.burn: const Color(0xffFF6B3D),
        StatusEffectType.slow: const Color(0xff3DA9FF),
        StatusEffectType.freeze: const Color(0xff3DA9FF),
        StatusEffectType.weakness: null,
        StatusEffectType.shield: null,
      }[this];
}
