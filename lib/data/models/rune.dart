import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';

// The five rune families (vault: Runes/Overview, "Rune Families"). Saved
// nowhere (a rune's family follows from its modifier), so the order is
// free, but keep it as the vault lists them.
enum RuneFamily {
  power,
  vitality,
  focus,
  fortune,
  affinity;

  String get displayName {
    switch (this) {
      case RuneFamily.power:
        return 'Power';
      case RuneFamily.vitality:
        return 'Vitality';
      case RuneFamily.focus:
        return 'Focus';
      case RuneFamily.fortune:
        return 'Fortune';
      case RuneFamily.affinity:
        return 'Affinity';
    }
  }

  // Every line the family can carry. Runes carry only lines every class
  // shares (B10); [modifiersFor] then drops what a class can't use.
  List<StatModifierType> get modifiers {
    switch (this) {
      case RuneFamily.power:
        return const [
          StatModifierType.attackPower,
          StatModifierType.critChance,
          StatModifierType.critDamage,
          StatModifierType.lifeSteal,
        ];
      case RuneFamily.vitality:
        return const [
          StatModifierType.armor,
          StatModifierType.health,
          StatModifierType.blockChance,
          StatModifierType.flaskPotency,
          StatModifierType.damageReflection,
        ];
      case RuneFamily.focus:
        return const [
          StatModifierType.cooldown,
          StatModifierType.statusEffectDuration,
          StatModifierType.tenacity,
          StatModifierType.penetration,
        ];
      case RuneFamily.fortune:
        return const [StatModifierType.expGain, StatModifierType.goldGain];
      case RuneFamily.affinity:
        return const [
          StatModifierType.physicalDamage,
          StatModifierType.fireDamage,
          StatModifierType.iceDamage,
          StatModifierType.poisonDamage,
        ];
    }
  }

  // The family's lines a class can use: rune drops follow gear's "no dead
  // rolls" rule (vault: Runes/Overview, B10). Affinity is Fire and Ice for
  // the Mage, Physical for the Warrior, Physical and Poison for the Rogue;
  // Status Duration never rolls for the Warrior.
  List<StatModifierType> modifiersFor(CharacterClass characterClass) => [
        for (final type in modifiers)
          if (_usableBy(type, characterClass)) type,
      ];

  static bool _usableBy(StatModifierType type, CharacterClass cls) {
    switch (type) {
      case StatModifierType.physicalDamage:
        return cls != CharacterClass.mage;
      case StatModifierType.fireDamage:
      case StatModifierType.iceDamage:
        return cls == CharacterClass.mage;
      case StatModifierType.poisonDamage:
        return cls == CharacterClass.rogue;
      case StatModifierType.statusEffectDuration:
        return cls != CharacterClass.warrior;
      default:
        return true;
    }
  }

  static RuneFamily? of(StatModifierType type) {
    for (final family in RuneFamily.values) {
      if (family.modifiers.contains(type)) return family;
    }
    return null;
  }

  // Every line a class can find as a rune, across all families.
  static List<StatModifierType> poolFor(CharacterClass characterClass) => [
        for (final family in RuneFamily.values)
          ...family.modifiersFor(characterClass),
      ];
}

// Rune sockets on gear (vault: Runes/Overview, "Gear Socket Unlocks"):
// sockets come from the item's rarity, not stored, so Raise Rarity opens
// them by itself and Raise Tier keeps them.
class RuneSockets {
  // Each socket's family, in order: the Primary, the Secondary, and Chest
  // Armor's third (Fortune).
  static List<RuneFamily> familiesFor(EquipmentSlot slot) {
    switch (slot) {
      case EquipmentSlot.weapon:
        return const [RuneFamily.power, RuneFamily.affinity];
      case EquipmentSlot.head:
        return const [RuneFamily.focus, RuneFamily.vitality];
      case EquipmentSlot.body:
        return const [
          RuneFamily.vitality,
          RuneFamily.affinity,
          RuneFamily.fortune,
        ];
      case EquipmentSlot.hands:
        return const [RuneFamily.power, RuneFamily.focus];
      case EquipmentSlot.feet:
        return const [RuneFamily.vitality, RuneFamily.focus];
      case EquipmentSlot.neck:
        return const [RuneFamily.affinity, RuneFamily.focus];
      case EquipmentSlot.ring:
        return const [RuneFamily.fortune, RuneFamily.focus];
    }
  }

  // 1 socket at Rare, 2 at Legendary; Chest Armor 1 at Rare, 2 at Epic, 3
  // at Legendary.
  static int countFor(EquipmentSlot slot, Rarity rarity) {
    final chest = slot == EquipmentSlot.body;
    switch (rarity) {
      case Rarity.common:
      case Rarity.uncommon:
        return 0;
      case Rarity.rare:
        return 1;
      case Rarity.epic:
        return chest ? 2 : 1;
      case Rarity.legendary:
        return chest ? 3 : 2;
    }
  }

  // The families of the sockets [equipment] has open now, by socket index.
  static List<RuneFamily> of(Equipment equipment) {
    final slot = equipment.type.slot;
    return familiesFor(slot).take(countFor(slot, equipment.rarity)).toList();
  }
}

// One rune: a single modifier at a rarity (vault: Runes/Overview). Rarity
// is a rune's only axis; it has no tier and doesn't follow its item.
// [equipmentId] and [socketIndex] are set while it's socketed, null while
// it's in the bag.
class Rune {
  static const tableName = 'Runes';

  static const idColumnName = 'id';
  static const characterIdColumnName = 'characterId';
  static const typeColumnName = 'type';
  static const rarityColumnName = 'rarity';
  static const equipmentIdColumnName = 'equipmentId';
  static const socketIndexColumnName = 'socketIndex';
  // The quest reward it came from (v40), so the reward panel and the quest
  // summary can show it; null for runes from anywhere else.
  static const rewardIdColumnName = 'rewardId';

  static const createTableSQL = '''
    CREATE TABLE $tableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $characterIdColumnName VARCHAR NOT NULL,
      $typeColumnName INTEGER NOT NULL,
      $rarityColumnName INTEGER NOT NULL,
      $equipmentIdColumnName VARCHAR,
      $socketIndexColumnName INTEGER,
      $rewardIdColumnName VARCHAR
    );
  ''';

  final String id;
  final String characterId;
  final StatModifierType type;
  final Rarity rarity;
  final String? equipmentId;
  final int? socketIndex;
  final String? rewardId;

  const Rune({
    required this.id,
    required this.characterId,
    required this.type,
    required this.rarity,
    this.equipmentId,
    this.socketIndex,
    this.rewardId,
  });

  bool get isSocketed => equipmentId != null;

  RuneFamily get family => RuneFamily.of(type)!;

  // A rarity is worth one gear line at a fixed tier (vault: Runes/Overview,
  // "Values", C5): Common = Tier I … Legendary = Tier V, on gear's curves.
  static int valueTier(Rarity rarity) => rarity.index + 1;

  static double valueAt(StatModifierType type, Rarity rarity) =>
      type.equipmentTierValue(valueTier(rarity));

  double get value => valueAt(type, rarity);

  // "+6% Crit Chance".
  String get valueString => type.valueString(value);

  // "Rare Crit Chance Rune".
  String get name => '${_rarityName(rarity)} ${type.displayName} Rune';

  static String _rarityName(Rarity rarity) =>
      rarity.name[0].toUpperCase() + rarity.name.substring(1);

  // Same modifier and rarity: the "identical" that fusing needs.
  bool sameKindAs(Rune other) => other.type == type && other.rarity == rarity;

  Map<String, Object?> toMap() => {
        idColumnName: id,
        characterIdColumnName: characterId,
        typeColumnName: type.index,
        rarityColumnName: rarity.index,
        equipmentIdColumnName: equipmentId,
        socketIndexColumnName: socketIndex,
        rewardIdColumnName: rewardId,
      };

  factory Rune.fromMap(Map<String, Object?> map) => Rune(
        id: map[idColumnName] as String,
        characterId: map[characterIdColumnName] as String,
        type: StatModifierType.values[map[typeColumnName] as int],
        rarity: Rarity.values[map[rarityColumnName] as int],
        equipmentId: map[equipmentIdColumnName] as String?,
        socketIndex: map[socketIndexColumnName] as int?,
        rewardId: map[rewardIdColumnName] as String?,
      );

  // In the bag: not in any socket.
  Rune unsocketed() => Rune(
      id: id,
      characterId: characterId,
      type: type,
      rarity: rarity,
      rewardId: rewardId);

  Rune socketedIn(String equipmentId, int socketIndex) => Rune(
        id: id,
        characterId: characterId,
        type: type,
        rarity: rarity,
        equipmentId: equipmentId,
        socketIndex: socketIndex,
        rewardId: rewardId,
      );

  Rune fromReward(String rewardId) => Rune(
        id: id,
        characterId: characterId,
        type: type,
        rarity: rarity,
        rewardId: rewardId,
      );

  // A random rune a [characterClass] can use, from any family, at
  // [rarity].
  static StatModifierType randomType(CharacterClass characterClass,
      {Random? random}) {
    final pool = poolFor(characterClass);
    return pool[(random ?? Random()).nextInt(pool.length)];
  }

  static List<StatModifierType> poolFor(CharacterClass characterClass) =>
      RuneFamily.poolFor(characterClass);

  @override
  String toString() =>
      'Rune(id: $id, type: $type, rarity: $rarity, equipmentId: $equipmentId, socketIndex: $socketIndex)';
}
