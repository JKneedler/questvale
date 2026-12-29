import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';

// What a shop offer is.
enum ShopOfferKind { gear, rune }

/// One piece of the Town Shop's daily stock (C4, v44; vault: Buying &
/// Selling, "Gear Stock"). One row per (character, slot): slots 0–5 are
/// gear, 6–7 Common runes. The whole stock is re-rolled at the 2am
/// rollover, so every row carries the rollover period it was rolled in.
///
/// An offer isn't owned, so it isn't an Equipment or Rune row: it holds
/// what the item will be (rarity, type, tier, base stats, modifier types;
/// modifier values follow the tier), and buying makes the real row.
class ShopOffer {
  static const tableName = 'ShopStock';
  static const characterIdColumnName = 'characterId';
  static const slotColumnName = 'slot';
  static const periodStartColumnName = 'periodStart';
  static const kindColumnName = 'kind';
  static const rarityColumnName = 'rarity';
  static const tierColumnName = 'tier';
  static const equipmentTypeColumnName = 'equipmentType';
  static const attackPowerColumnName = 'attackPower';
  static const armorValueColumnName = 'armorValue';
  // Gear: the modifier types, as StatModifierType indexes joined by ','.
  // Rune: its one line.
  static const modifierTypesColumnName = 'modifierTypes';
  static const soldOutColumnName = 'soldOut';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $characterIdColumnName VARCHAR NOT NULL,
      $slotColumnName INTEGER NOT NULL,
      $periodStartColumnName INTEGER NOT NULL,
      $kindColumnName INTEGER NOT NULL,
      $rarityColumnName INTEGER NOT NULL,
      $tierColumnName INTEGER NOT NULL,
      $equipmentTypeColumnName INTEGER,
      $attackPowerColumnName INTEGER NOT NULL DEFAULT 0,
      $armorValueColumnName INTEGER NOT NULL DEFAULT 0,
      $modifierTypesColumnName VARCHAR NOT NULL DEFAULT '',
      $soldOutColumnName INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY ($characterIdColumnName, $slotColumnName)
    )
  ''';

  final String characterId;
  final int slot;
  final DateTime periodStart;
  final ShopOfferKind kind;
  final Rarity rarity;
  final int tier;
  final EquipmentType? equipmentType;
  final int attackPower;
  final int armorValue;
  final List<StatModifierType> modifierTypes;
  final bool soldOut;

  const ShopOffer({
    required this.characterId,
    required this.slot,
    required this.periodStart,
    required this.kind,
    required this.rarity,
    required this.tier,
    this.equipmentType,
    this.attackPower = 0,
    this.armorValue = 0,
    this.modifierTypes = const [],
    this.soldOut = false,
  });

  // The gear piece on offer, for showing (ids aren't real until bought).
  factory ShopOffer.ofGear(Equipment item,
          {required int slot, required DateTime periodStart}) =>
      ShopOffer(
        characterId: item.characterId,
        slot: slot,
        periodStart: periodStart,
        kind: ShopOfferKind.gear,
        rarity: item.rarity,
        tier: item.tier,
        equipmentType: item.type,
        attackPower: item.attackPower,
        armorValue: item.armorValue,
        modifierTypes: [for (final m in item.statModifiers) m.type],
      );

  factory ShopOffer.ofRune(Rune rune,
          {required int slot, required DateTime periodStart}) =>
      ShopOffer(
        characterId: rune.characterId,
        slot: slot,
        periodStart: periodStart,
        kind: ShopOfferKind.rune,
        rarity: rune.rarity,
        tier: Rune.valueTier(rune.rarity),
        modifierTypes: [rune.type],
      );

  // The item this offer is, with the ids given (placeholders for display;
  // fresh ones when bought).
  Equipment toEquipment({String? id, List<String>? modifierIds}) {
    final equipmentId = id ?? 'shop-$slot';
    return Equipment(
      id: equipmentId,
      characterId: characterId,
      rarity: rarity,
      type: equipmentType!,
      tier: tier,
      attackPower: attackPower,
      damageType: DamageType.physical,
      armorValue: armorValue,
      statModifiers: [
        for (var i = 0; i < modifierTypes.length; i++)
          StatModifier(
            id: modifierIds?[i] ?? '$equipmentId-$i',
            equipmentId: equipmentId,
            type: modifierTypes[i],
            location: StatModifierLocation.equipment,
          ),
      ],
    );
  }

  Rune toRune({String? id}) => Rune(
        id: id ?? 'shop-$slot',
        characterId: characterId,
        type: modifierTypes.first,
        rarity: rarity,
      );

  factory ShopOffer.fromMap(Map<String, Object?> map) {
    final types = (map[modifierTypesColumnName] as String? ?? '');
    final typeIndex = map[equipmentTypeColumnName] as int?;
    return ShopOffer(
      characterId: map[characterIdColumnName] as String,
      slot: map[slotColumnName] as int,
      periodStart: DateTime.fromMillisecondsSinceEpoch(
          map[periodStartColumnName] as int),
      kind: ShopOfferKind.values[map[kindColumnName] as int],
      rarity: Rarity.values[map[rarityColumnName] as int],
      tier: map[tierColumnName] as int,
      equipmentType: typeIndex == null ? null : EquipmentType.values[typeIndex],
      attackPower: map[attackPowerColumnName] as int,
      armorValue: map[armorValueColumnName] as int,
      modifierTypes: [
        for (final s in types.split(','))
          if (s.isNotEmpty) StatModifierType.values[int.parse(s)],
      ],
      soldOut: (map[soldOutColumnName] as int) == 1,
    );
  }

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        slotColumnName: slot,
        periodStartColumnName: periodStart.millisecondsSinceEpoch,
        kindColumnName: kind.index,
        rarityColumnName: rarity.index,
        tierColumnName: tier,
        equipmentTypeColumnName: equipmentType?.index,
        attackPowerColumnName: attackPower,
        armorValueColumnName: armorValue,
        modifierTypesColumnName: modifierTypes.map((t) => t.index).join(','),
        soldOutColumnName: soldOut ? 1 : 0,
      };
}
