import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The Runesmith: fuse, craft, salvage (C5, QUES-20; vault: Runes/Overview,
// "Rune Services").

GameData _data() => GameData.fromJson(
      materialsJson: jsonDecode(File('data/materials.json').readAsStringSync())
          as List<dynamic>,
      questZonesJson:
          jsonDecode(File('data/quest_zones.json').readAsStringSync())
              as List<dynamic>,
    );

Future<Database> _freshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: QuestvaleDB.version,
        singleInstance: false,
        onCreate: (db, _) => QuestvaleDB.createTables(db),
      ),
    );

void main() {
  sqfliteFfiInit();
  final data = _data();
  final zones = data.questZones;
  final materials = data.materials;

  group('prices', () {
    test('a fuse costs 1 Q + 3 shards of the target rarity\'s tier', () {
      final toUncommon = RuneService.fuseCost(Rarity.common,
          zones: zones, materials: materials)!;
      expect(toUncommon.gold, ForgeService.questGold(2, zones));
      expect(toUncommon.material?.id, 'granite-shard');
      expect(toUncommon.materialCount, 3);
      final toLegendary = RuneService.fuseCost(Rarity.epic,
          zones: zones, materials: materials)!;
      expect(toLegendary.gold, ForgeService.questGold(5, zones));
      expect(toLegendary.material?.id, 'frost-shard');
      expect(
          RuneService.fuseCost(Rarity.legendary,
              zones: zones, materials: materials),
          isNull);
    });

    test('a craft costs 10 Rune Dust + 1 Tier I Q', () {
      final cost = RuneService.craftCost(zones: zones, materials: materials);
      expect(cost.gold, ForgeService.questGold(1, zones));
      expect(cost.material?.id, 'rune-dust');
      expect(cost.materialCount, 10);
    });

    test('salvage pays 3, 9, 27, 81, 243 Dust', () {
      expect([for (final r in Rarity.values) RuneService.salvageDust(r)],
          [3, 9, 27, 81, 243]);
    });
  });

  group('services', () {
    late Database db;
    late String characterId;
    late RuneService service;

    setUp(() async {
      db = await _freshDb();
      final created = await CharacterCreationService(db: db).create(
          name: 'Smith',
          characterClass: CharacterClass.mage,
          themeId: 'sunrise-peach');
      characterId = created.id;
      await CharacterRepository(db: db)
          .updateCharacter(created.copyWith(gold: 1000));
      service = RuneService(db: db);
    });

    tearDown(() => db.close());

    Rune rune(String id,
            {StatModifierType type = StatModifierType.critChance,
            Rarity rarity = Rarity.common}) =>
        Rune(id: id, characterId: characterId, type: type, rarity: rarity);

    Future<int> gold() async =>
        (await CharacterRepository(db: db).getCharacterById(characterId)).gold;
    Future<int> held(String id) =>
        MaterialRepository(db: db).getQuantity(characterId, id);
    Future<void> give(String id, int n) =>
        MaterialRepository(db: db).addMaterials(
            characterId, [MaterialAmount(materialId: id, quantity: n)]);
    ForgeCost fuseCost(Rarity r) =>
        RuneService.fuseCost(r, zones: zones, materials: materials)!;

    test('fusing 3 identical runes makes 1 of the next rarity', () async {
      final three = [rune('a'), rune('b'), rune('c')];
      await service.addRunes([...three, rune('d')]);
      await give('granite-shard', 5);
      final cost = fuseCost(Rarity.common);
      final fused = await service.fuse(three, cost);
      expect(fused?.rarity, Rarity.uncommon);
      expect(fused?.type, StatModifierType.critChance);
      final bag = await service.bagRunes(characterId);
      expect(bag.map((r) => r.id).toSet(), {'d', fused!.id});
      expect(await gold(), 1000 - cost.gold);
      expect(await held('granite-shard'), 2);
    });

    test('a fuse needs 3 identical bag runes, and the shards', () async {
      await give('granite-shard', 5);
      final cost = fuseCost(Rarity.common);
      expect(await service.fuse([rune('a'), rune('b')], cost), isNull);
      expect(
          await service.fuse([
            rune('a'),
            rune('b'),
            rune('c', type: StatModifierType.attackPower)
          ], cost),
          isNull);
      expect(
          await service.fuse(
              [rune('a'), rune('b'), rune('c').socketedIn('item', 0)], cost),
          isNull);
      await MaterialRepository(db: db)
          .spendMaterial(characterId, 'granite-shard', 4);
      expect(
          await service.fuse([rune('a'), rune('b'), rune('c')], cost), isNull);
      expect(await gold(), 1000);
    });

    test('Legendary runes don\'t fuse', () async {
      final three = [
        for (final id in ['a', 'b', 'c']) rune(id, rarity: Rarity.legendary)
      ];
      expect(await service.fuse(three, fuseCost(Rarity.epic)), isNull);
    });

    test('crafting makes a Common rune of the chosen line', () async {
      await give('rune-dust', 12);
      final cost = RuneService.craftCost(zones: zones, materials: materials);
      final crafted =
          await service.craft(characterId, StatModifierType.fireDamage, cost);
      expect(crafted?.rarity, Rarity.common);
      expect(crafted?.type, StatModifierType.fireDamage);
      expect(await held('rune-dust'), 2);
      expect(await gold(), 1000 - cost.gold);
      expect(
          await service.craft(characterId, StatModifierType.fireDamage, cost),
          isNull);
    });

    test('salvaging a bag rune pays its Dust; a socketed one is refused',
        () async {
      await service.addRunes([rune('a', rarity: Rarity.rare)]);
      expect(await service.salvage(rune('a', rarity: Rarity.rare)), 27);
      expect(await held('rune-dust'), 27);
      expect(await service.bagRunes(characterId), isEmpty);
      expect(await service.salvage(rune('b').socketedIn('item', 0)), 0);
    });
  });
}
