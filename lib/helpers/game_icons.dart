import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/models/todo.dart';
import 'package:questvale/helpers/constants.dart';

/// Questvale's own pixel icons, shown with [QvIcon]. The basic controls
/// (plus, close, chevrons...) are [QvIcons], in jk_pixel_ui.
abstract class GameIcons {
  static const heart = QvIconData('images/icons/heart.png', nudgeY: 0.5);
  static const star =
      QvIconData('images/icons/star.png', nudgeX: 0.5, nudgeY: 0.5);
  static const timer = QvIconData('images/icons/timer.png', nudgeX: 0.5);
  static const lock = QvIconData('images/icons/lock.png');
  static const question = QvIconData('images/icons/question.png');
  static const swords = QvIconData('images/icons/swords.png');
  static const flee = QvIconData('images/icons/flee.png');
  static const goldCoin =
      QvIconData('images/icons/gold-coin.png', nudgeX: 0.5, nudgeY: 0.5);

  static const flame = QvIconData('images/icons/flame.png');
  static const trophy = QvIconData('images/icons/trophy.png');
  static const calendarDay = QvIconData('images/icons/calendar-day.png');
  static const calendarMonth = QvIconData('images/icons/calendar-month.png');
  static const list = QvIconData('images/icons/list.png');
  static const sort = QvIconData('images/icons/sort.png');
  static const bell = QvIconData('images/icons/bell.png');
  static const bin = QvIconData('images/icons/bin.png');

  static const navSword = QvIconData('images/icons/nav-sword.png', grid: 16);
  static const navHouse = QvIconData('images/icons/nav-house.png', grid: 16);
  static const navPerson = QvIconData('images/icons/nav-person.png', grid: 16);

  // Town and quest objects.
  static const scroll = QvIconData('images/icons/scroll.png', grid: 16);
  static const coins = QvIconData('images/icons/coins.png', grid: 16);
  static const letter = QvIconData('images/icons/letter.png', grid: 16);
  static const anvil = QvIconData('images/icons/anvil.png', grid: 16);
  static const potion = QvIconData('images/icons/potion.png', grid: 16);
  static const jewel = QvIconData('images/icons/jewel.png', grid: 16);
  // A rune stone (C5): the Runesmith, and runes in their family's colour.
  static const rune = QvIconData('images/icons/rune.png', grid: 16);
  static const artifact = slotArtifact;
  static const bag = QvIconData('images/icons/bag.png', grid: 16);

  // Shown faintly in empty equipment slots. The weapon, helmet and chest
  // differ by class; the plain ones are the mage's.
  static const slotWeapon =
      QvIconData('images/icons/slot-weapon.png', grid: 16);
  static const slotArtifact =
      QvIconData('images/icons/slot-artifact.png', grid: 16);
  static const slotHelmet =
      QvIconData('images/icons/slot-helmet.png', grid: 16);
  static const slotChest = QvIconData('images/icons/slot-chest.png', grid: 16);
  static const slotGloves =
      QvIconData('images/icons/slot-gloves.png', grid: 16);
  static const slotBoots = QvIconData('images/icons/slot-boots.png', grid: 16);
  static const slotAmulet =
      QvIconData('images/icons/slot-amulet.png', grid: 16);
  static const slotRing = QvIconData('images/icons/slot-ring.png', grid: 16);
  static const slotWeaponRogue =
      QvIconData('images/icons/slot-weapon-rogue.png', grid: 16);
  static const slotHelmetRogue =
      QvIconData('images/icons/slot-helmet-rogue.png', grid: 16);
  static const slotChestRogue =
      QvIconData('images/icons/slot-chest-rogue.png', grid: 16);
  static const slotWeaponWarrior =
      QvIconData('images/icons/slot-weapon-warrior.png', grid: 16);
  static const slotHelmetWarrior =
      QvIconData('images/icons/slot-helmet-warrior.png', grid: 16);
  static const slotChestWarrior =
      QvIconData('images/icons/slot-chest-warrior.png', grid: 16);

  static QvIconData slotWeaponFor(CharacterClass classType) {
    switch (classType) {
      case CharacterClass.warrior:
        return slotWeaponWarrior;
      case CharacterClass.rogue:
        return slotWeaponRogue;
      case CharacterClass.mage:
        return slotWeapon;
    }
  }

  static QvIconData slotHelmetFor(CharacterClass classType) {
    switch (classType) {
      case CharacterClass.warrior:
        return slotHelmetWarrior;
      case CharacterClass.rogue:
        return slotHelmetRogue;
      case CharacterClass.mage:
        return slotHelmet;
    }
  }

  static QvIconData slotChestFor(CharacterClass classType) {
    switch (classType) {
      case CharacterClass.warrior:
        return slotChestWarrior;
      case CharacterClass.rogue:
        return slotChestRogue;
      case CharacterClass.mage:
        return slotChest;
    }
  }

  // The crest of each quest zone, by zone id.
  static const zoneEmblems = {
    'fieldlands': QvIconData('images/icons/zone-fieldlands.png', grid: 16),
    'verdant-hollow':
        QvIconData('images/icons/zone-verdant-hollow.png', grid: 16),
    'ashfen-marsh': QvIconData('images/icons/zone-ashfen-marsh.png', grid: 16),
    'cragspire-foothills':
        QvIconData('images/icons/zone-cragspire-foothills.png', grid: 16),
    'ember-caverns':
        QvIconData('images/icons/zone-ember-caverns.png', grid: 16),
    'howling-steppe':
        QvIconData('images/icons/zone-howling-steppe.png', grid: 16),
    'shattered-coast':
        QvIconData('images/icons/zone-shattered-coast.png', grid: 16),
    'obsidian-depths':
        QvIconData('images/icons/zone-obsidian-depths.png', grid: 16),
    'frostbound-expanse':
        QvIconData('images/icons/zone-frostbound-expanse.png', grid: 16),
    'tomb-of-whispers':
        QvIconData('images/icons/zone-tomb-of-whispers.png', grid: 16),
    'eclipsed-citadel':
        QvIconData('images/icons/zone-eclipsed-citadel.png', grid: 16),
    'heart-of-the-abyss':
        QvIconData('images/icons/zone-heart-of-the-abyss.png', grid: 16),
  };

  static final all = [
    ...zoneEmblems.values,
    scroll,
    coins,
    letter,
    anvil,
    potion,
    jewel,
    rune,
    bag,
    slotWeapon,
    slotArtifact,
    slotHelmet,
    slotChest,
    slotGloves,
    slotBoots,
    slotAmulet,
    slotRing,
    slotWeaponRogue,
    slotHelmetRogue,
    slotChestRogue,
    slotWeaponWarrior,
    slotHelmetWarrior,
    slotChestWarrior,
    navSword,
    navHouse,
    navPerson,
    flame,
    trophy,
    calendarDay,
    calendarMonth,
    list,
    sort,
    bell,
    bin,
    heart,
    star,
    timer,
    lock,
    question,
    swords,
    flee,
    goldCoin,
  ];
}

/// The tint for gold and experience icons: the usual yellow, or a deeper gold
/// on light themes, where the yellow fades into the background.
Color goldIconColor(BuildContext context) =>
    Theme.of(context).colorScheme.brightness == Brightness.light
        ? const Color(0xffD6980F)
        : GOLD_COLOR;

/// The trophy tint for a difficulty: its own colour, or a deeper silver and
/// gold on light themes, for the same reason as [goldIconColor].
Color difficultyIconColor(BuildContext context, DifficultyLevel difficulty) {
  if (Theme.of(context).colorScheme.brightness == Brightness.light) {
    if (difficulty == DifficultyLevel.medium) return const Color(0xff8792A0);
    if (difficulty == DifficultyLevel.hard) return goldIconColor(context);
  }
  return difficulty.color;
}
