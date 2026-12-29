import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/lab_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Lab (vault: Potions/Overview; C3): the 12 potions, Brewing Rank,
// brew and flask upgrade costs, and paying for them.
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

  group('the 12 potions', () {
    test('one per zone, from its herb and two Common parts it drops', () {
      expect(Potion.all, hasLength(12));
      expect(Potion.all.map((p) => p.zoneId).toSet(), hasLength(12));
      for (final potion in Potion.all) {
        final zone = gameData.zoneById(potion.zoneId)!;
        expect(potion.herbId, zone.herbId, reason: potion.id);
        expect(potion.partIds, hasLength(2));
        for (final part in potion.partIds) {
          final droppers = zone.normalEnemies.where((e) => e.drops.any(
              (d) => d.kind == DropKind.material && d.material?.id == part));
          expect(droppers, hasLength(1), reason: '${potion.id} $part');
          expect(droppers.single.rarity, Rarity.common,
              reason: '${potion.id} $part');
        }
      }
    });

    test('levels raise potency linearly to 2x at Lv5', () {
      expect(Potion.potencyAt(0.10, 1), closeTo(0.10, 1e-9));
      expect(Potion.potencyAt(0.10, 3), closeTo(0.15, 1e-9));
      expect(Potion.potencyAt(0.10, 5), closeTo(0.20, 1e-9));
      expect([for (var l = 1; l <= 5; l++) Potion.cleanseCountAt(l)],
          [1, 1, 2, 2, null]);
    });

    test('descriptions read as the vault table', () {
      expect(Potion.byId('wildheart-tonic')!.describeAt(5),
          '+20% damage for 3 fights');
      expect(Potion.byId('frostcap-draught')!.describeAt(1),
          '+15% Ice resist and +15% Tenacity for 3 fights');
      expect(Potion.byId('brine-elixir')!.describeAt(5),
          'Grants a Shield of 20% max health for 3 fights');
      expect(Potion.byId('fieldgrass-tonic')!.describeAt(3),
          'Cleanses 2 enemy statuses on you');
      expect(
          Potion.byId('nightshade-purge')!.describeAt(1),
          'Cleanses every enemy status and mark on you, then +5% damage '
          'reduction for 3 fights');
    });
  });

  group('Brewing Rank', () {
    test('counts total potion levels: 1/10/25/40/60', () {
      expect(BrewingRank.rankFor(0), 0);
      expect(BrewingRank.rankFor(1), 1);
      expect(BrewingRank.rankFor(9), 1);
      expect(BrewingRank.rankFor(10), 2);
      expect(BrewingRank.rankFor(25), 3);
      expect(BrewingRank.rankFor(60), 5);
      expect(BrewingRank.nextThreshold(12), 25);
      expect(BrewingRank.nextThreshold(60), isNull);
    });

    test('slots: none before the Lab, then 1, 2 at Rank II, 3 at III', () {
      int slots(int level, int total) =>
          BrewingRank.slotsFor(characterLevel: level, totalLevels: total);
      expect(slots(19, 60), 0);
      expect(slots(20, 0), 1);
      expect(slots(20, 10), 2);
      expect(slots(40, 25), 3);
      expect(slots(120, 60), 3);
    });
  });

  group('costs', () {
    test('a brew costs 2/3/4/5/6 runs of ingredients and 1 Q x level', () {
      final potion = Potion.byId('mireleaf-antidote')!;
      final q = ForgeService.questGold(2, zones);
      final herbs = [
        for (var l = 1; l <= 5; l++)
          LabService.brewCost(potion, l, zones: zones)!.materials.first.quantity
      ];
      for (var i = 1; i < herbs.length; i++) {
        expect(herbs[i], greaterThan(herbs[i - 1]));
      }
      // About 10 Mireleaf a run: 2 runs to Lv1, 6 runs for Lv5.
      expect(herbs.first, inInclusiveRange(18, 24));
      expect(herbs.last, closeTo(herbs.first * 3, 2));
      expect(LabService.brewCost(potion, 3, zones: zones)!.gold, 3 * q);
      expect(LabService.brewCost(potion, 6, zones: zones), isNull);
      expect(LabService.brewCost(potion, 1, zones: zones)!.materials,
          hasLength(3));
    });

    test('every potion and level has a cost of at least 1 of each', () {
      for (final potion in Potion.all) {
        for (var l = 1; l <= 5; l++) {
          final cost = LabService.brewCost(potion, l, zones: zones)!;
          expect(cost.materials.every((m) => m.quantity >= 1), isTrue);
        }
      }
    });

    test('flask N: 2 runs of each Tier N herb and 6 Q', () {
      final cost = LabService.flaskUpgradeCost(2, zones: zones)!;
      expect(cost.materials.map((m) => m.materialId).toSet(),
          {'mireleaf', 'crag-thyme'});
      expect(cost.gold, 6 * ForgeService.questGold(2, zones));
      expect(LabService.flaskUpgradeCost(1, zones: zones), isNull);
      expect(LabService.flaskUpgradeCost(7, zones: zones), isNull);
      for (var t = 2; t <= 6; t++) {
        expect(LabService.flaskUpgradeCost(t, zones: zones)!.materials,
            hasLength(2));
      }
    });
  });

  group('with a character', () {
    late Database db;
    late String characterId;
    late LabService lab;
    late MaterialRepository materials;
    late CharacterRepository characters;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: QuestvaleDB.version,
            singleInstance: false,
            onCreate: (db, _) => QuestvaleDB.createTables(db),
          ));
      characterId = (await CharacterCreationService(db: db)
              .create(name: 'Lab', characterClass: CharacterClass.mage))
          .id;
      lab = LabService(db: db);
      materials = MaterialRepository(db: db);
      characters = CharacterRepository(db: db);
    });

    tearDown(() => db.close());

    Future<void> give(int gold, int each) async {
      final c = await characters.getCharacterById(characterId);
      await characters.updateCharacter(c.copyWith(gold: gold));
      await materials.addMaterials(characterId, [
        for (final p in Potion.all)
          for (final id in [p.herbId, ...p.partIds])
            MaterialAmount(materialId: id, quantity: each),
      ]);
    }

    test('short of anything: nothing is spent', () async {
      await give(10000, 0);
      final potion = Potion.all.first;
      expect(await lab.brew(characterId, potion, zones: zones), isNull);
      expect((await characters.getCharacterById(characterId)).gold, 10000);
      await give(0, 500);
      final c = await characters.getCharacterById(characterId);
      await characters.updateCharacter(c.copyWith(gold: 0));
      expect(await lab.brew(characterId, potion, zones: zones), isNull);
      expect(await materials.getQuantity(characterId, potion.herbId), 500);
    });

    test('brewing pays, levels up to Lv5, then stops', () async {
      await give(100000, 1000);
      final potion = Potion.byId('fieldgrass-tonic')!;
      final cost = LabService.brewCost(potion, 1, zones: zones)!;
      expect(await lab.brew(characterId, potion, zones: zones), 1);
      expect((await characters.getCharacterById(characterId)).gold,
          100000 - cost.gold);
      expect(await materials.getQuantity(characterId, potion.herbId),
          1000 - cost.materials.first.quantity);
      for (var l = 2; l <= 5; l++) {
        expect(await lab.brew(characterId, potion, zones: zones), l);
      }
      expect(await lab.brew(characterId, potion, zones: zones), isNull);
      expect(await PotionRepository(db: db).totalPotionLevels(characterId), 5);
    });

    test('upgrading the flask pays and raises the tier, to VI', () async {
      await give(100000, 0);
      await materials.addMaterials(characterId, [
        for (final z in zones)
          if (z.herbId != null)
            MaterialAmount(materialId: z.herbId!, quantity: 1000),
      ]);
      for (var t = 2; t <= 6; t++) {
        expect(await lab.upgradeFlask(characterId, zones: zones), t);
      }
      expect(await lab.upgradeFlask(characterId, zones: zones), isNull);
      expect(await PotionRepository(db: db).getFlaskTier(characterId), 6);
    });

    test('a rebrew keeps the loadout slot; deleting the character clears',
        () async {
      final repository = PotionRepository(db: db);
      await repository.setPotionLevel(characterId, 'wildheart-tonic', 1);
      await db.update(
          CharacterPotion.tableName, {CharacterPotion.slotColumnName: 0});
      await repository.setPotionLevel(characterId, 'wildheart-tonic', 2);
      final row = (await repository.getPotions(characterId)).single;
      expect(row.level, 2);
      expect(row.slot, 0);
      await characters.deleteCharacter(characterId);
      expect(await repository.getPotions(characterId), isEmpty);
    });
  });

  test('the v42 migration is safe twice', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false));
    await QuestvaleDB.migrateCharacterPotions(db);
    await QuestvaleDB.migrateCharacterPotions(db);
    expect(await PotionRepository(db: db).getPotions('x'), isEmpty);
    await db.close();
  });
}
