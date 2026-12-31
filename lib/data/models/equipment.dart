import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';

enum EquipmentType {
  swordAndShield,
  twoHandedSword,
  daggers,
  bow,
  wandAndFocus,
  staff,
  helmet,
  chestplate,
  gloves,
  boots,
  amulet,
  ring;

  String className(CharacterClass classType) {
    switch (classType) {
      case CharacterClass.warrior:
        if (this == helmet) {
          return 'Helmet';
        } else if (this == chestplate) {
          return 'Chestplate';
        } else if (this == gloves) {
          return 'Gauntlets';
        } else if (this == boots) {
          return 'Boots';
        }
        return '';
      case CharacterClass.rogue:
        if (this == helmet) {
          return 'Hood';
        } else if (this == chestplate) {
          return 'Cloak';
        } else if (this == gloves) {
          return 'Gloves';
        } else if (this == boots) {
          return 'Boots';
        }
        return '';
      case CharacterClass.mage:
        if (this == helmet) {
          return 'Hood';
        } else if (this == chestplate) {
          return 'Robe';
        } else if (this == gloves) {
          return 'Gloves';
        } else if (this == boots) {
          return 'Boots';
        }
        return '';
    }
  }

  // Weapon types (vault: Equipment Overview, "Weapon Types", B10): each
  // class has a high-attack type (~×1.2 of the tier's attack range) and a
  // lower-attack type (~×0.85) with a second base stat. 1 for non-weapons.
  double get attackFactor {
    switch (this) {
      case EquipmentType.staff:
      case EquipmentType.twoHandedSword:
      case EquipmentType.bow:
        return 1.2;
      case EquipmentType.wandAndFocus:
      case EquipmentType.swordAndShield:
      case EquipmentType.daggers:
        return 0.85;
      default:
        return 1;
    }
  }

  // Wand & focus: +5% cooldown reduction at Tier I on the percentage curve
  // (17.5% at Tier VI), counting toward the 50% cap.
  double baseCooldownReduction(int tier) =>
      this == EquipmentType.wandAndFocus ? _percentageCurve(0.05, tier) : 0;

  // Daggers: +5% crit chance at Tier I on the percentage curve.
  double baseCritChance(int tier) =>
      this == EquipmentType.daggers ? _percentageCurve(0.05, tier) : 0;

  // Sword & shield carries base Armor (rolled like an armor piece's).
  bool get hasBaseArmor =>
      this == EquipmentType.swordAndShield ||
      (slot != EquipmentSlot.weapon &&
          slot != EquipmentSlot.neck &&
          slot != EquipmentSlot.ring);

  // Vault: Tiers, percentage curve Base × (1 + (T − 1) × 0.5).
  static double _percentageCurve(double base, int tier) =>
      base * (1 + (tier - 1) * 0.5);

  EquipmentSlot get slot {
    switch (this) {
      case EquipmentType.swordAndShield:
        return EquipmentSlot.weapon;
      case EquipmentType.twoHandedSword:
        return EquipmentSlot.weapon;
      case EquipmentType.daggers:
        return EquipmentSlot.weapon;
      case EquipmentType.bow:
        return EquipmentSlot.weapon;
      case EquipmentType.wandAndFocus:
        return EquipmentSlot.weapon;
      case EquipmentType.staff:
        return EquipmentSlot.weapon;
      case EquipmentType.helmet:
        return EquipmentSlot.head;
      case EquipmentType.chestplate:
        return EquipmentSlot.body;
      case EquipmentType.gloves:
        return EquipmentSlot.hands;
      case EquipmentType.boots:
        return EquipmentSlot.feet;
      case EquipmentType.amulet:
        return EquipmentSlot.neck;
      case EquipmentType.ring:
        return EquipmentSlot.ring;
    }
  }

  static List<EquipmentType> availableEquipmentTypes(CharacterClass classType) {
    switch (classType) {
      case CharacterClass.warrior:
        return [
          EquipmentType.swordAndShield,
          EquipmentType.twoHandedSword,
          EquipmentType.helmet,
          EquipmentType.chestplate,
          EquipmentType.gloves,
          EquipmentType.boots,
          EquipmentType.amulet,
          EquipmentType.ring,
        ];
      case CharacterClass.rogue:
        return [
          EquipmentType.daggers,
          EquipmentType.bow,
          EquipmentType.helmet,
          EquipmentType.chestplate,
          EquipmentType.gloves,
          EquipmentType.boots,
          EquipmentType.amulet,
          EquipmentType.ring,
        ];
      case CharacterClass.mage:
        return [
          EquipmentType.wandAndFocus,
          EquipmentType.staff,
          EquipmentType.helmet,
          EquipmentType.chestplate,
          EquipmentType.gloves,
          EquipmentType.boots,
          EquipmentType.amulet,
          EquipmentType.ring,
        ];
    }
  }
}

enum EquipmentSlot {
  weapon,
  head,
  body,
  hands,
  feet,
  neck,
  ring;

  List<int> get slotTypes {
    switch (this) {
      case EquipmentSlot.weapon:
        return [
          EquipmentType.swordAndShield.index,
          EquipmentType.twoHandedSword.index,
          EquipmentType.daggers.index,
          EquipmentType.bow.index,
          EquipmentType.wandAndFocus.index,
          EquipmentType.staff.index,
        ];
      case EquipmentSlot.head:
        return [
          EquipmentType.helmet.index,
        ];
      case EquipmentSlot.body:
        return [
          EquipmentType.chestplate.index,
        ];
      case EquipmentSlot.hands:
        return [
          EquipmentType.gloves.index,
        ];
      case EquipmentSlot.feet:
        return [
          EquipmentType.boots.index,
        ];
      case EquipmentSlot.neck:
        return [
          EquipmentType.amulet.index,
        ];
      case EquipmentSlot.ring:
        return [
          EquipmentType.ring.index,
        ];
      default:
        return [];
    }
  }
}

// Gear names by tier (vault: Tiers — Mage, Warrior and Rogue Equipment).
// Six tiers; each track names one kind of item. Never saved: an item's
// name comes from its type, class and tier.
enum GearNameTrack {
  mageStaff(['Oak', 'Willow', 'Birch', 'Redwood', 'Crystalvine', 'Worldroot']),
  mageFocus(['Quartz', 'Jade', 'Garnet', 'Pearl', 'Moonstone', 'Voidstone']),
  mageRobe(
      ['Apprentice', 'Ashen', 'Verdant', 'Aether', 'Celestine', 'Voidweave']),
  warriorMetal(['Bronze', 'Iron', 'Steel', 'Obsidian', 'Mythril', 'Voidsteel']),
  rogueLeather([
    'Tanned',
    'Marshhide',
    'Wolfhide',
    'Sharkskin',
    'Shadowweave',
    'Voidhide'
  ]),
  rogueDaggers(
      ['Flint', 'Bog Iron', 'Steel', 'Obsidian', 'Wraithsteel', 'Voidsteel']),
  rogueBow(['Ash', 'Yew', 'Horn', 'Ironwood', 'Wraithbone', 'Voidwood']),
  // Amulets and rings, the same for every class (vault: Tiers, "Amulets and
  // rings"; QUES-41). One gem per tier, so one sprite per tier.
  jewellery(['Topaz', 'Peridot', 'Ruby', 'Sapphire', 'Diamond', 'Amethyst']);

  final List<String> names;
  const GearNameTrack(this.names);

  String nameAt(int tier) => names[(tier - 1).clamp(0, names.length - 1)];

  // The track an item's name comes from. Amulets and rings take the
  // jewellery track whatever the class; armor takes the class's armor track
  // ("one metal per tier for every Warrior item").
  static GearNameTrack forItem(EquipmentType type, CharacterClass cls) {
    switch (type) {
      case EquipmentType.amulet:
      case EquipmentType.ring:
        return GearNameTrack.jewellery;
      case EquipmentType.staff:
        return GearNameTrack.mageStaff;
      case EquipmentType.wandAndFocus:
        return GearNameTrack.mageFocus;
      case EquipmentType.daggers:
        return GearNameTrack.rogueDaggers;
      case EquipmentType.bow:
        return GearNameTrack.rogueBow;
      default:
        switch (cls) {
          case CharacterClass.mage:
            return GearNameTrack.mageRobe;
          case CharacterClass.warrior:
            return GearNameTrack.warriorMetal;
          case CharacterClass.rogue:
            return GearNameTrack.rogueLeather;
        }
    }
  }
}

class Equipment {
  static const equipmentTableName = 'Equipments';

  static const idColumnName = 'id';
  static const characterIdColumnName = 'characterId';
  static const rarityColumnName = 'rarity';
  static const typeColumnName = 'type';
  static const tierColumnName = 'tier';
  static const attackPowerColumnName = 'attackPower';
  static const damageTypeColumnName = 'damageType';
  static const armorValueColumnName = 'armorValue';

  static const createTableSQL = '''
    CREATE TABLE $equipmentTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $characterIdColumnName VARCHAR NOT NULL,
      $rarityColumnName INTEGER NOT NULL,
      $typeColumnName INTEGER NOT NULL,
      $tierColumnName INTEGER NOT NULL,
      $attackPowerColumnName INTEGER NOT NULL,
      $damageTypeColumnName INTEGER NOT NULL,
      $armorValueColumnName INTEGER NOT NULL
    );
  ''';

  final String id;
  final String characterId;
  final Rarity rarity;
  final EquipmentType type;
  final int tier;
  final int attackPower;
  // Unused: weapons have no damage type (vault: Combat Formulas,
  // 2026-12-26), so nothing reads it. Kept because the saved column is
  // NOT NULL; new items are always Physical.
  final DamageType damageType;
  final int armorValue;
  final List<StatModifier> statModifiers;
  // Runes socketed in the item (their own table, keyed by equipmentId, so
  // Raise Tier and Raise Rarity keep them; vault: Runes/Overview).
  final List<Rune> runes;

  const Equipment({
    required this.id,
    required this.characterId,
    required this.rarity,
    required this.type,
    required this.tier,
    required this.attackPower,
    required this.damageType,
    required this.armorValue,
    required this.statModifiers,
    this.runes = const [],
  });

  // The rune in socket [index], or null if it's empty.
  Rune? runeIn(int index) {
    for (final rune in runes) {
      if (rune.socketIndex == index) return rune;
    }
    return null;
  }

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      characterIdColumnName: characterId,
      rarityColumnName: rarity.index,
      typeColumnName: type.index,
      tierColumnName: tier,
      attackPowerColumnName: attackPower,
      damageTypeColumnName: damageType.index,
      armorValueColumnName: armorValue,
    };
  }

  @override
  String toString() {
    return 'Equipment(id: $id, characterId: $characterId, rarity: $rarity, type: $type, tier: $tier, attackPower: $attackPower, damageType: $damageType, armorValue: $armorValue)';
  }

  // The item's art: one image per type, class and tier. Art for most
  // tiers above I isn't drawn yet (QUES-15), so the UI falls back to
  // Tier I's ([QvEquipmentArt]).
  String iconPath(CharacterClass characterClass) =>
      iconPathAt(characterClass, tier);

  String iconPathAt(CharacterClass characterClass, int tier) {
    final classItemName = type.className(characterClass).toLowerCase();
    final itemName =
        classItemName == '' ? type.name.toLowerCase() : classItemName;
    final classString = characterClass.name.toLowerCase();
    return 'images/equipment/${classItemName != '' ? '$classString-' : ''}$itemName-$tier.png';
  }

  // "Oak Staff", "Quartz Focus", "Bronze Greatsword", "Tanned Cloak".
  String itemName(EquipmentType equipmentType, CharacterClass classType) =>
      itemNameAt(equipmentType, classType, tier);

  // The item's name at another [tier] ("Willow Staff" for an Oak Staff
  // raised to Tier II).
  String itemNameAt(
      EquipmentType equipmentType, CharacterClass classType, int tier) {
    final material =
        GearNameTrack.forItem(equipmentType, classType).nameAt(tier);
    return '$material ${_baseName(equipmentType, classType)}';
  }

  // "I" … "VI", as tiers are written to the player.
  static String tierNumeral(int tier) {
    const numerals = ['I', 'II', 'III', 'IV', 'V', 'VI'];
    return numerals[(tier - 1).clamp(0, numerals.length - 1)];
  }

  // The item's kind as shown to the player ("Staff", "Focus", "Robe").
  static String baseNameFor(EquipmentType type, CharacterClass cls) =>
      _baseName(type, cls);

  static String _baseName(EquipmentType type, CharacterClass cls) {
    switch (type) {
      case EquipmentType.staff:
        return 'Staff';
      case EquipmentType.wandAndFocus:
        return 'Focus';
      case EquipmentType.swordAndShield:
        return 'Sword';
      case EquipmentType.twoHandedSword:
        return 'Greatsword';
      case EquipmentType.daggers:
        return 'Daggers';
      case EquipmentType.bow:
        return 'Bow';
      case EquipmentType.amulet:
        return 'Amulet';
      case EquipmentType.ring:
        return 'Ring';
      case EquipmentType.chestplate:
        return cls == CharacterClass.warrior ? 'Plate' : type.className(cls);
      case EquipmentType.helmet:
      case EquipmentType.gloves:
      case EquipmentType.boots:
        return type.className(cls);
    }
  }

  Equipment copyWith({
    String? id,
    String? characterId,
    Rarity? rarity,
    EquipmentType? type,
    int? tier,
    int? attackPower,
    DamageType? damageType,
    int? armorValue,
    List<StatModifier>? statModifiers,
    List<Rune>? runes,
  }) {
    return Equipment(
      id: id ?? this.id,
      characterId: characterId ?? this.characterId,
      rarity: rarity ?? this.rarity,
      type: type ?? this.type,
      tier: tier ?? this.tier,
      attackPower: attackPower ?? this.attackPower,
      damageType: damageType ?? this.damageType,
      armorValue: armorValue ?? this.armorValue,
      statModifiers: statModifiers ?? this.statModifiers,
      runes: runes ?? this.runes,
    );
  }
}
