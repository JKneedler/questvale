import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/services/achievement_service.dart';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/habit_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// The Town Shop (C4; vault: Buying & Selling). Its daily stock, its
/// prices in Q (the Forge's unit) and buying.
class ShopService {
  // The stock: one Rare, five Common-or-Uncommon pieces, two Common runes.
  static const int gearSlots = 6;
  static const int runeSlots = 2;
  static const int rareSlot = 0;
  // The five other gear pieces roll Common or Uncommon at these weights
  // (the Common enemy drop table's 60/30 kept in proportion, a little
  // kinder to Uncommon).
  static const Map<Rarity, int> gearRarityWeights = {
    Rarity.common: 60,
    Rarity.uncommon: 40,
  };

  // The buy ladder, in Q of the item's tier: a Common plus what the Forge
  // charges to reach the rarity, shards counted at their play time.
  // Common 1, Uncommon 3, Rare 7 (Epic 15, Legendary 31 for the Merchant).
  static int buyQ(Rarity rarity) => (1 << (rarity.index + 1)) - 1;

  // Runes are priced in Tier I Q at every level (a rune's value is its
  // rarity only): 2 Q for a Common, ×3 per rarity step.
  static const int runeBuyQ = 2;

  // Selling pays 5% of the buy ladder (1/3/7/15/31 Q), so it never
  // undercuts buying: about +20% gold for a player who sells every drop
  // (vault: Buying & Selling, "Selling Gear"). Never below 1 gold.
  static const double sellShare = 0.05;

  static int gearSellPrice(Rarity rarity, int tier, List<QuestZone> zones) =>
      max(1, (sellShare * gearPrice(rarity, tier, zones)).round());

  // Runes: 5% of Tier I Q, ×3 per rarity step (Common 5 … Legendary 405 at
  // a Q of 100).
  static int runeSellPrice(Rarity rarity, List<QuestZone> zones) => max(
      1,
      (sellShare * ForgeService.questGold(1, zones) * pow(3, rarity.index))
          .round());

  final Database db;

  ShopService({required this.db});

  /// The player's current tier: that of the highest zone their level
  /// opens (the Quest Board's gate, not zones cleared). Dev zones don't
  /// count. Tier I when nothing is open.
  static int currentTier(int level, List<QuestZone> zones) => zones
      .where((z) => !z.isDev && z.requiredLevel <= level)
      .map((z) => z.tier)
      .fold(1, max);

  /// The rollover period [now] is in: the stock's "day" starts at 2am,
  /// as to-dos and habits do.
  static DateTime periodStart(DateTime now) =>
      HabitService.startOfPeriodContaining(now);

  static int gearPrice(Rarity rarity, int tier, List<QuestZone> zones) =>
      buyQ(rarity) * ForgeService.questGold(tier, zones);

  static int runePrice(Rarity rarity, List<QuestZone> zones) =>
      (runeBuyQ * ForgeService.questGold(1, zones) * pow(3, rarity.index))
          .round();

  static int priceOf(ShopOffer offer, List<QuestZone> zones) =>
      offer.kind == ShopOfferKind.gear
          ? gearPrice(offer.rarity, offer.tier, zones)
          : runePrice(offer.rarity, zones);

  /// A fresh day's stock for [character] at [tier]. Pure.
  static List<ShopOffer> rollStock(Character character,
      {required int tier, required DateTime periodStart, Random? random}) {
    final rng = random ?? Random();
    final total = gearRarityWeights.values.sum;
    Rarity rollRarity() {
      var roll = rng.nextInt(total);
      for (final entry in gearRarityWeights.entries) {
        if (roll < entry.value) return entry.key;
        roll -= entry.value;
      }
      return Rarity.common;
    }

    return [
      for (var slot = 0; slot < gearSlots; slot++)
        ShopOffer.ofGear(
          EquipmentService.generateDrop(character,
              rarity: slot == rareSlot ? Rarity.rare : rollRarity(),
              tier: tier,
              random: rng),
          slot: slot,
          periodStart: periodStart,
        ),
      for (var i = 0; i < runeSlots; i++)
        ShopOffer.ofRune(
          RuneService.generate(character.id, character.characterClass,
              rarity: Rarity.common, random: rng),
          slot: gearSlots + i,
          periodStart: periodStart,
        ),
    ];
  }

  Future<List<ShopOffer>> _saved(DatabaseExecutor executor, String id) async {
    final rows = await executor.query(ShopOffer.tableName,
        where: '${ShopOffer.characterIdColumnName} = ?',
        whereArgs: [id],
        orderBy: ShopOffer.slotColumnName);
    return rows.map(ShopOffer.fromMap).toList();
  }

  /// Today's stock for [character], rolling a new one when the saved one
  /// is from an earlier rollover period, or below the player's tier (a
  /// level-up that opens a new tier restocks straight away).
  Future<List<ShopOffer>> stockFor(Character character,
      {required List<QuestZone> zones, Random? random}) async {
    final period = periodStart(Clock.now());
    final tier = currentTier(character.level, zones);
    final saved = await _saved(db, character.id);
    final fresh = saved.length == gearSlots + runeSlots &&
        saved.every((o) => o.periodStart == period) &&
        saved
            .where((o) => o.kind == ShopOfferKind.gear)
            .every((o) => o.tier >= tier);
    if (fresh) return saved;
    final stock =
        rollStock(character, tier: tier, periodStart: period, random: random);
    await db.transaction((txn) async {
      await txn.delete(ShopOffer.tableName,
          where: '${ShopOffer.characterIdColumnName} = ?',
          whereArgs: [character.id]);
      for (final offer in stock) {
        await txn.insert(ShopOffer.tableName, offer.toMap());
      }
    });
    return stock;
  }

  // Puts what [offer] is into the bag, with fresh ids: an [Equipment] or a
  // [Rune].
  static Future<Object> _give(DatabaseExecutor txn, ShopOffer offer) async {
    if (offer.kind == ShopOfferKind.gear) {
      final item = offer.toEquipment(
        id: const Uuid().v4(),
        modifierIds: [for (final _ in offer.modifierTypes) const Uuid().v4()],
      );
      await EquipmentRepository(db: txn).insertEquipment(item);
      return item;
    }
    final rune = offer.toRune(id: const Uuid().v4());
    await RuneRepository(db: txn).insertRune(rune);
    return rune;
  }

  /// Buys the offer in [slot]: takes its price and puts the item in the
  /// bag, in one transaction. Returns the new item (an [Equipment] or a
  /// [Rune]), or null if it's sold out, gone or the character is short.
  Future<Object?> buy(String characterId, int slot,
      {required List<QuestZone> zones}) {
    return db.transaction<Object?>((txn) async {
      final offer = (await _saved(txn, characterId))
          .firstWhereOrNull((o) => o.slot == slot);
      if (offer == null || offer.soldOut) return null;
      final rows = await txn.query(Character.characterTableName,
          columns: [Character.goldColumnName],
          where: '${Character.idColumnName} = ?',
          whereArgs: [characterId]);
      if (rows.isEmpty) return null;
      final gold = rows.first[Character.goldColumnName] as int;
      final price = priceOf(offer, zones);
      if (gold < price) return null;

      final bought = await _give(txn, offer);
      await txn.update(Character.characterTableName,
          {Character.goldColumnName: gold - price},
          where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
      await txn.update(ShopOffer.tableName, {ShopOffer.soldOutColumnName: 1},
          where: '${ShopOffer.characterIdColumnName} = ? AND '
              '${ShopOffer.slotColumnName} = ?',
          whereArgs: [characterId, slot]);
      return bought;
    });
  }

  /// Sells [equipment] and [runes] from the bag for their sell prices, in
  /// one transaction. Equipped items, socketed runes and anything not the
  /// character's are skipped. A sold item's socketed runes go back to the
  /// bag. Returns the gold paid.
  Future<int> sell(
    String characterId, {
    List<Equipment> equipment = const [],
    List<Rune> runes = const [],
    required List<QuestZone> zones,
  }) async {
    var sold = 0;
    final paid = await db.transaction<int>((txn) async {
      final rows = await txn.query(Character.characterTableName,
          where: '${Character.idColumnName} = ?', whereArgs: [characterId]);
      if (rows.isEmpty) return 0;
      final row = rows.first;
      final equipped = {
        for (final column in const [
          Character.equippedWeaponColumnName,
          Character.equippedHelmetColumnName,
          Character.equippedChestplateColumnName,
          Character.equippedGlovesColumnName,
          Character.equippedBootsColumnName,
          Character.equippedAmuletColumnName,
          Character.equippedRing1ColumnName,
          Character.equippedRing2ColumnName,
        ])
          if (row[column] != null) row[column] as String,
      };
      final equipmentRepository = EquipmentRepository(db: txn);
      final runeRepository = RuneRepository(db: txn);
      var paid = 0;
      for (final item in equipment) {
        if (item.characterId != characterId || equipped.contains(item.id)) {
          continue;
        }
        final saved = await txn.query(Equipment.equipmentTableName,
            columns: [Equipment.idColumnName],
            where: '${Equipment.idColumnName} = ?',
            whereArgs: [item.id]);
        if (saved.isEmpty) continue;
        await equipmentRepository.deleteEquipment(item.id);
        paid += gearSellPrice(item.rarity, item.tier, zones);
        sold++;
      }
      final bag = {
        for (final rune in await runeRepository.getBagRunes(characterId))
          rune.id
      };
      for (final rune in runes) {
        if (!bag.contains(rune.id)) continue;
        await runeRepository.deleteRune(rune.id);
        paid += runeSellPrice(rune.rarity, zones);
        sold++;
      }
      if (paid > 0) {
        await txn.rawUpdate(
            'UPDATE ${Character.characterTableName} SET '
            '${Character.goldColumnName} = ${Character.goldColumnName} + ? '
            'WHERE ${Character.idColumnName} = ?',
            [paid, characterId]);
      }
      return paid;
    });
    // Achievements: items sold and the gold they paid.
    final achievements = GameAchievements(db);
    await achievements.count(characterId, AchievementMetrics.itemsSold,
        by: sold);
    await achievements.count(characterId, AchievementMetrics.goldEarned,
        by: paid);
    return paid;
  }

  /*

  ----------------------- The Stranded Merchant -------------------------

  A rare quest room (vault: Buying & Selling, "Stranded Merchant"; C4):
  three picks of what its zone can already drop, chosen instead of rolled,
  at 25% off town prices. Buy only, gone once the player moves on.

  */

  static const double merchantDiscount = 0.75;
  static const int merchantSlots = 3;

  // The rune is at the zone's own rarity, the rare drop in the rune table:
  // Tier I Common … Tier V Legendary, and Tier VI Legendary too.
  static Rarity merchantRuneRarity(int zoneTier) =>
      Rarity.values[min(max(zoneTier, 1), Rarity.values.length) - 1];

  // The same three picks every time the room is opened: rolled from the
  // encounter's id, so they needn't be saved.
  static int _seedOf(String encounterId) {
    var hash = 17;
    for (final unit in encounterId.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return hash;
  }

  /// The Merchant's three picks in encounter [encounterId], for
  /// [character] in a Tier [zoneTier] zone: a Rare and an Epic gear piece
  /// at the zone's tier, and a rune at its own rarity. Pure.
  static List<ShopOffer> merchantStock(Character character,
      {required String encounterId, required int zoneTier}) {
    final rng = Random(_seedOf(encounterId));
    final at = DateTime.fromMillisecondsSinceEpoch(0);
    return [
      for (final rarity in const [Rarity.rare, Rarity.epic])
        ShopOffer.ofGear(
          EquipmentService.generateDrop(character,
              rarity: rarity, tier: zoneTier, random: rng),
          slot: rarity == Rarity.rare ? 0 : 1,
          periodStart: at,
        ),
      ShopOffer.ofRune(
        RuneService.generate(character.id, character.characterClass,
            rarity: merchantRuneRarity(zoneTier), random: rng),
        slot: 2,
        periodStart: at,
      ),
    ];
  }

  static int merchantPrice(ShopOffer offer, List<QuestZone> zones) =>
      (priceOf(offer, zones) * merchantDiscount).round();

  /// Which of the Merchant's picks in [encounterId] were bought, by slot.
  Future<Set<int>> merchantBought(String encounterId) async {
    final rows = await db.query(Encounter.encounterTableName,
        columns: [Encounter.merchantBoughtColumnName],
        where: '${Encounter.idColumnName} = ?',
        whereArgs: [encounterId]);
    final bits = rows.isEmpty
        ? 0
        : rows.first[Encounter.merchantBoughtColumnName] as int;
    return {
      for (var slot = 0; slot < merchantSlots; slot++)
        if (bits & (1 << slot) != 0) slot
    };
  }

  /// Buys pick [slot] from the Merchant in [encounterId], while the room is
  /// still open: the gold, the item into the bag and the pick marked
  /// bought, in one transaction. Returns the item ([Equipment] or [Rune]),
  /// or null if it's bought, the room is done or the gold is short.
  Future<Object?> buyFromMerchant(Character character,
      {required String encounterId,
      required int zoneTier,
      required int slot,
      required List<QuestZone> zones}) {
    final offer =
        merchantStock(character, encounterId: encounterId, zoneTier: zoneTier)
            .firstWhereOrNull((o) => o.slot == slot);
    if (offer == null) return Future.value(null);
    return db.transaction<Object?>((txn) async {
      final encounters = await txn.query(Encounter.encounterTableName,
          where: '${Encounter.idColumnName} = ?', whereArgs: [encounterId]);
      if (encounters.isEmpty) return null;
      final row = encounters.first;
      if (row[Encounter.encounterTypeColumnName] !=
              EncounterType.strandedMerchant.index ||
          row[Encounter.completedAtColumnName] != null) {
        return null;
      }
      final bits = row[Encounter.merchantBoughtColumnName] as int;
      if (bits & (1 << slot) != 0) return null;
      final characters = await txn.query(Character.characterTableName,
          columns: [Character.goldColumnName],
          where: '${Character.idColumnName} = ?',
          whereArgs: [character.id]);
      if (characters.isEmpty) return null;
      final gold = characters.first[Character.goldColumnName] as int;
      final price = merchantPrice(offer, zones);
      if (gold < price) return null;

      final bought = await _give(txn, offer);
      await txn.update(Character.characterTableName,
          {Character.goldColumnName: gold - price},
          where: '${Character.idColumnName} = ?', whereArgs: [character.id]);
      await txn.update(Encounter.encounterTableName,
          {Encounter.merchantBoughtColumnName: bits | (1 << slot)},
          where: '${Encounter.idColumnName} = ?', whereArgs: [encounterId]);
      return bought;
    });
  }
}
