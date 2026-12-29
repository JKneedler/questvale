import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Town Shop (vault: Buying & Selling; C4): daily stock, prices in Q,
// and buying.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  final gameData = GameData.fromJson(
    materialsJson:
        jsonDecode(File('data/materials.json').readAsStringSync()) as List,
    questZonesJson:
        jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
  );
  final zones = gameData.questZones;
  int q(int tier) => ForgeService.questGold(tier, zones);

  group('prices', () {
    test('gear is 1/3/7 Q of its tier (15/31 for the Merchant ladder)', () {
      expect([for (final r in Rarity.values) ShopService.buyQ(r)],
          [1, 3, 7, 15, 31]);
      expect(ShopService.gearPrice(Rarity.common, 1, zones), q(1));
      expect(ShopService.gearPrice(Rarity.uncommon, 3, zones), 3 * q(3));
      expect(ShopService.gearPrice(Rarity.rare, 6, zones), 7 * q(6));
    });

    test('runes are 2 Tier I Q for a Common, ×3 a step, at any tier', () {
      expect(ShopService.runePrice(Rarity.common, zones), 2 * q(1));
      expect(ShopService.runePrice(Rarity.rare, zones), 18 * q(1));
    });
  });

  group('current tier', () {
    test('is the tier of the highest zone the level opens', () {
      expect(ShopService.currentTier(1, zones), 1);
      expect(ShopService.currentTier(19, zones), 1);
      expect(ShopService.currentTier(20, zones), 2);
      expect(ShopService.currentTier(79, zones), 4);
      expect(ShopService.currentTier(120, zones), 6);
    });
  });

  group('stock', () {
    late Database db;
    late String characterId;
    late CharacterRepository characters;
    late ShopService shop;

    setUp(() async {
      Clock.setOffset(Duration.zero);
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characterId = (await CharacterCreationService(db: db)
              .create(name: 'Shop', characterClass: CharacterClass.mage))
          .id;
      characters = CharacterRepository(db: db);
      shop = ShopService(db: db);
    });

    tearDown(() async {
      Clock.setOffset(Duration.zero);
      await db.close();
    });

    Future<void> setGold(int gold, {int? level}) async {
      final c = await characters.getCharacterById(characterId);
      await characters
          .updateCharacter(c.copyWith(gold: gold, level: level ?? c.level));
    }

    test(
        'six gear pieces (one Rare, the rest Common or Uncommon) and two '
        'Common runes, at the tier', () async {
      final c = await characters.getCharacterById(characterId);
      for (var seed = 0; seed < 20; seed++) {
        final stock = ShopService.rollStock(c,
            tier: 3, periodStart: DateTime(2026), random: Random(seed));
        expect(stock.map((o) => o.slot), [0, 1, 2, 3, 4, 5, 6, 7]);
        final gear = stock.where((o) => o.kind == ShopOfferKind.gear);
        expect(gear, hasLength(6));
        expect(gear.where((o) => o.rarity == Rarity.rare), hasLength(1));
        expect(
            gear.every(
                (o) => o.rarity.index <= Rarity.rare.index && o.tier == 3),
            isTrue);
        for (final o in gear) {
          expect(o.modifierTypes, hasLength(o.rarity.index));
          expect(o.modifierTypes.toSet(), hasLength(o.rarity.index));
        }
        final runes = stock.where((o) => o.kind == ShopOfferKind.rune);
        expect(runes, hasLength(2));
        expect(runes.every((o) => o.rarity == Rarity.common), isTrue);
      }
    });

    test('an offer survives a save and load', () async {
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      final again = await shop.stockFor(c, zones: zones);
      expect([for (final o in again) o.toMap()],
          [for (final o in stock) o.toMap()]);
    });

    test('re-rolls at the 2am rollover, not before', () async {
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      expect(stock.first.periodStart, ShopService.periodStart(Clock.now()));
      Clock.setOffset(const Duration(days: 1));
      final next = await shop.stockFor(c, zones: zones);
      expect(next.first.periodStart, isNot(stock.first.periodStart));
      expect(next.first.periodStart, ShopService.periodStart(Clock.now()));
    });

    test('restocks straight away when a level-up opens a new tier', () async {
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      expect(stock.first.tier, 1);
      final higher = await shop.stockFor(c.copyWith(level: 20), zones: zones);
      expect(higher.first.tier, 2);
    });

    test('buying gear takes its price, puts it in the bag and sells out',
        () async {
      await setGold(10000);
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      final rare = stock.first;
      final price = ShopService.priceOf(rare, zones);

      final bought = await shop.buy(characterId, rare.slot, zones: zones);
      expect(bought, isA<Equipment>());
      final item = bought as Equipment;
      expect(item.rarity, Rarity.rare);
      expect(
          (await characters.getCharacterById(characterId)).gold, 10000 - price);
      final saved = await EquipmentRepository(db: db).getEquipmentById(item.id);
      expect(saved.statModifiers.map((m) => m.type), rare.modifierTypes);
      expect(saved.type, rare.equipmentType);

      final after = await shop.stockFor(c, zones: zones);
      expect(after.first.soldOut, isTrue);
      expect(await shop.buy(characterId, rare.slot, zones: zones), isNull);
      expect(
          (await characters.getCharacterById(characterId)).gold, 10000 - price);
    });

    test('buying a rune puts it in the bag', () async {
      await setGold(10000);
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      final offer = stock.last;
      final bought = await shop.buy(characterId, offer.slot, zones: zones);
      expect(bought, isA<Rune>());
      final bag = await RuneRepository(db: db).getBagRunes(characterId);
      expect(bag.single.type, offer.modifierTypes.single);
      expect(bag.single.rarity, Rarity.common);
    });

    test('short of gold, nothing changes', () async {
      await setGold(5);
      final c = await characters.getCharacterById(characterId);
      final stock = await shop.stockFor(c, zones: zones);
      expect(await shop.buy(characterId, 0, zones: zones), isNull);
      expect((await characters.getCharacterById(characterId)).gold, 5);
      expect(
          await EquipmentRepository(db: db)
              .getEquipmentByCharacterId(characterId),
          hasLength(1)); // the starter weapon
      expect((await shop.stockFor(c, zones: zones)).first.soldOut, isFalse);
      expect(stock.first.soldOut, isFalse);
    });

    test('selling pays 5% of the buy ladder, runes 5% of Tier I Q x3 a step',
        () {
      expect(ShopService.gearSellPrice(Rarity.common, 1, zones),
          (0.05 * q(1)).round());
      expect(ShopService.gearSellPrice(Rarity.legendary, 4, zones),
          (0.05 * 31 * q(4)).round());
      expect(
          [for (final r in Rarity.values) ShopService.runeSellPrice(r, zones)],
          [for (var i = 0; i < 5; i++) (0.05 * q(1) * pow(3, i)).round()]);
      expect(ShopService.gearSellPrice(Rarity.common, 1, const []), 1);
    });

    test(
        'selling bag gear and runes pays their total, keeps worn gear and '
        'returns socketed runes to the bag', () async {
      await setGold(0);
      final equipment = EquipmentRepository(db: db);
      final runeRepo = RuneRepository(db: db);
      final c = await characters.getCharacterById(characterId);
      final worn = c.equippedWeapon!;
      final stock = ShopService.rollStock(c,
          tier: 2, periodStart: DateTime(2026), random: Random(3));
      final rare =
          stock.first.toEquipment(id: 'rare', modifierIds: ['m1', 'm2']);
      final common = stock[1].toEquipment(id: 'other', modifierIds: [
        for (var i = 0; i < stock[1].modifierTypes.length; i++) 'o$i'
      ]);
      await equipment.insertEquipment(rare);
      await equipment.insertEquipment(common);
      // A rune socketed in the rare item, and one in the bag.
      final socketed = Rune(
              id: 'socketed',
              characterId: characterId,
              type: stock[6].modifierTypes.single,
              rarity: Rarity.common)
          .socketedIn('rare', 0);
      final loose = Rune(
          id: 'loose',
          characterId: characterId,
          type: stock[7].modifierTypes.single,
          rarity: Rarity.uncommon);
      await runeRepo.insertRune(socketed);
      await runeRepo.insertRune(loose);

      final paid = await shop.sell(characterId,
          equipment: [rare, common, worn], runes: [loose], zones: zones);
      final expected = ShopService.gearSellPrice(rare.rarity, 2, zones) +
          ShopService.gearSellPrice(common.rarity, 2, zones) +
          ShopService.runeSellPrice(Rarity.uncommon, zones);
      expect(paid, expected);
      expect((await characters.getCharacterById(characterId)).gold, expected);
      final left = await equipment.getEquipmentByCharacterId(characterId);
      expect(left.map((e) => e.id), [worn.id]);
      expect(
          await db.query('StatModifiers',
              where: 'equipmentId = ?', whereArgs: ['rare']),
          isEmpty);
      final bag = await runeRepo.getBagRunes(characterId);
      expect(bag.map((r) => r.id), ['socketed']);
    });

    test('a socketed rune or another character\'s item is not sold', () async {
      await setGold(0);
      final runeRepo = RuneRepository(db: db);
      final c = await characters.getCharacterById(characterId);
      final socketed = Rune(
              id: 'in-weapon',
              characterId: characterId,
              type:
                  ShopService.rollStock(c, tier: 1, periodStart: DateTime(2026))
                      .last
                      .modifierTypes
                      .single,
              rarity: Rarity.common)
          .socketedIn(c.equippedWeapon!.id, 0);
      await runeRepo.insertRune(socketed);
      final stranger = c.equippedWeapon!;
      final paid = await shop.sell('someone-else',
          equipment: [stranger], runes: [socketed], zones: zones);
      expect(paid, 0);
      expect(await shop.sell(characterId, runes: [socketed], zones: zones), 0);
      expect((await characters.getCharacterById(characterId)).gold, 0);
    });

    group('the Stranded Merchant', () {
      Future<Encounter> room(
          {EncounterType type = EncounterType.strandedMerchant,
          bool done = false}) async {
        final encounter = Encounter(
            id: 'merchant-${type.index}-$done',
            encounterType: type,
            questId: 'quest',
            createdAt: DateTime(2026),
            completedAt: done ? DateTime(2026) : null);
        await EncounterRepository(db: db).insertEncounter(encounter);
        return encounter;
      }

      test(
          'sells a Rare and an Epic at the zone tier and a rune at its '
          'own rarity, the same picks every time', () async {
        final c = await characters.getCharacterById(characterId);
        for (var tier = 1; tier <= 6; tier++) {
          final stock = ShopService.merchantStock(c,
              encounterId: 'room-$tier', zoneTier: tier);
          expect(stock.map((o) => o.rarity).toList(), [
            Rarity.rare,
            Rarity.epic,
            [
              Rarity.common,
              Rarity.uncommon,
              Rarity.rare,
              Rarity.epic,
              Rarity.legendary,
              Rarity.legendary
            ][tier - 1],
          ]);
          expect(stock.take(2).every((o) => o.tier == tier), isTrue);
          expect(stock.last.kind, ShopOfferKind.rune);
          final again = ShopService.merchantStock(c,
              encounterId: 'room-$tier', zoneTier: tier);
          expect([for (final o in again) o.toMap()],
              [for (final o in stock) o.toMap()]);
        }
      });

      test('prices are 25% off the town\'s', () async {
        final c = await characters.getCharacterById(characterId);
        final stock =
            ShopService.merchantStock(c, encounterId: 'x', zoneTier: 3);
        expect(ShopService.merchantPrice(stock[1], zones),
            (15 * q(3) * 0.75).round());
        expect(ShopService.merchantPrice(stock[2], zones),
            (2 * q(1) * 9 * 0.75).round());
      });

      test('buying takes the price, gives the item and marks the pick',
          () async {
        await setGold(100000);
        final c = await characters.getCharacterById(characterId);
        final encounter = await room();
        final stock = ShopService.merchantStock(c,
            encounterId: encounter.id, zoneTier: 2);
        final bought = await shop.buyFromMerchant(c,
            encounterId: encounter.id, zoneTier: 2, slot: 1, zones: zones);
        expect(bought, isA<Equipment>());
        expect((bought as Equipment).rarity, Rarity.epic);
        expect(bought.statModifiers.map((m) => m.type), stock[1].modifierTypes);
        expect((await characters.getCharacterById(characterId)).gold,
            100000 - ShopService.merchantPrice(stock[1], zones));
        expect(await shop.merchantBought(encounter.id), {1});
        // Once bought, it's gone.
        expect(
            await shop.buyFromMerchant(c,
                encounterId: encounter.id, zoneTier: 2, slot: 1, zones: zones),
            isNull);
        final rune = await shop.buyFromMerchant(c,
            encounterId: encounter.id, zoneTier: 2, slot: 2, zones: zones);
        expect((rune as Rune).rarity, Rarity.uncommon);
        expect(await shop.merchantBought(encounter.id), {1, 2});
      });

      test(
          'nothing is sold once the room is done, outside a Merchant room '
          'or short of gold', () async {
        await setGold(100000);
        final c = await characters.getCharacterById(characterId);
        final done = await room(done: true);
        final chest = await room(type: EncounterType.chest);
        for (final id in [done.id, chest.id]) {
          expect(
              await shop.buyFromMerchant(c,
                  encounterId: id, zoneTier: 1, slot: 0, zones: zones),
              isNull);
        }
        await setGold(1);
        final open = await room();
        expect(
            await shop.buyFromMerchant(c,
                encounterId: open.id, zoneTier: 1, slot: 0, zones: zones),
            isNull);
        expect((await characters.getCharacterById(characterId)).gold, 1);
        expect(await shop.merchantBought(open.id), isEmpty);
      });
    });

    test('deleting the character deletes its stock', () async {
      final c = await characters.getCharacterById(characterId);
      await shop.stockFor(c, zones: zones);
      await characters.deleteCharacter(characterId);
      expect(await db.query(ShopOffer.tableName), isEmpty);
    });
  });

  test('migration v45 adds the Merchant columns and can run twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await db.execute('CREATE TABLE Quests(id VARCHAR PRIMARY KEY)');
    await db.execute('CREATE TABLE Encounters(id VARCHAR PRIMARY KEY)');
    await QuestvaleDB.migrateStrandedMerchant(db);
    await QuestvaleDB.migrateStrandedMerchant(db);
    Future<Set<String>> columns(String t) async =>
        (await db.rawQuery('PRAGMA table_info($t)'))
            .map((c) => c['name'] as String)
            .toSet();
    expect(await columns('Quests'), contains(Quest.merchantFloorColumnName));
    expect(await columns('Encounters'),
        contains(Encounter.merchantBoughtColumnName));
    await db.close();
  });

  test('migration v44 adds the stock table and can run twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await QuestvaleDB.migrateShopStock(db);
    await QuestvaleDB.migrateShopStock(db);
    final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE name = '${ShopOffer.tableName}'");
    expect(tables, hasLength(1));
    await db.close();
  });
}
