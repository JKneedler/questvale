import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_stat_modifier_stats.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Runes (C5, QUES-20; vault: Runes/Overview).

Future<Database> _freshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: QuestvaleDB.version,
        singleInstance: false,
        onCreate: (db, _) => QuestvaleDB.createTables(db),
      ),
    );

Equipment _item(
  EquipmentType type, {
  Rarity rarity = Rarity.legendary,
  int tier = 1,
  String id = 'item',
  String characterId = 'character',
  List<Rune> runes = const [],
}) =>
    Equipment(
      id: id,
      characterId: characterId,
      rarity: rarity,
      type: type,
      tier: tier,
      attackPower: type.slot == EquipmentSlot.weapon ? 6 : 0,
      damageType: DamageType.physical,
      armorValue: type.hasBaseArmor ? 6 : 0,
      statModifiers: const [],
      runes: runes,
    );

Rune _rune(StatModifierType type,
        {Rarity rarity = Rarity.common,
        String id = 'rune',
        String characterId = 'character'}) =>
    Rune(id: id, characterId: characterId, type: type, rarity: rarity);

void main() {
  sqfliteFfiInit();

  group('rune values', () {
    test(
        'a rarity is worth one gear line at a fixed tier (Common = I … '
        'Legendary = V)', () {
      const attack = [4.0, 6.0, 9.0, 14.0, 20.0];
      const crit = [0.03, 0.045, 0.06, 0.075, 0.09];
      for (final rarity in Rarity.values) {
        expect(Rune.valueAt(StatModifierType.attackPower, rarity),
            attack[rarity.index]);
        expect(Rune.valueAt(StatModifierType.critChance, rarity),
            closeTo(crit[rarity.index], 1e-9));
      }
    });

    test('a rune is worth the same in any tier of item', () {
      final rune = _rune(StatModifierType.attackPower, rarity: Rarity.rare)
          .socketedIn('item', 0);
      for (final tier in [1, 6]) {
        final stats = PlayerStatModifierStats.fromStatModifiers([
          _item(EquipmentType.staff, tier: tier, runes: [rune])
        ]);
        expect(stats.baseAttackPower, 6 + 9);
      }
    });
  });

  group('families and pools', () {
    test('runes carry only shared lines, gated by class', () {
      final mage = RuneFamily.poolFor(CharacterClass.mage);
      final warrior = RuneFamily.poolFor(CharacterClass.warrior);
      final rogue = RuneFamily.poolFor(CharacterClass.rogue);
      expect(
          mage,
          containsAll(
              [StatModifierType.fireDamage, StatModifierType.iceDamage]));
      expect(mage, isNot(contains(StatModifierType.poisonDamage)));
      expect(mage, isNot(contains(StatModifierType.physicalDamage)));
      expect(warrior, contains(StatModifierType.physicalDamage));
      expect(warrior, isNot(contains(StatModifierType.statusEffectDuration)));
      expect(warrior, isNot(contains(StatModifierType.fireDamage)));
      expect(
          rogue,
          containsAll([
            StatModifierType.physicalDamage,
            StatModifierType.poisonDamage
          ]));
      // No class-only gear lines.
      for (final pool in [mage, warrior, rogue]) {
        expect(pool, isNot(contains(StatModifierType.burnDamage)));
        expect(pool, isNot(contains(StatModifierType.ambushDamage)));
        expect(pool, isNot(contains(StatModifierType.shieldStrength)));
      }
    });

    test('every line belongs to exactly one family', () {
      final all = [for (final f in RuneFamily.values) ...f.modifiers];
      expect(all.toSet().length, all.length);
      expect(RuneFamily.of(StatModifierType.goldGain), RuneFamily.fortune);
    });

    test('a generated rune is one the class can use', () {
      final rng = Random(3);
      for (var i = 0; i < 200; i++) {
        final rune = RuneService.generate('c', CharacterClass.mage,
            rarity: Rarity.common, random: rng);
        expect(RuneFamily.poolFor(CharacterClass.mage), contains(rune.type));
      }
    });
  });

  group('sockets', () {
    test('1 at Rare, 2 at Legendary; Chest Armor 2 at Epic, 3 at Legendary',
        () {
      int count(EquipmentSlot slot, Rarity r) => RuneSockets.countFor(slot, r);
      expect(count(EquipmentSlot.weapon, Rarity.uncommon), 0);
      expect(count(EquipmentSlot.weapon, Rarity.rare), 1);
      expect(count(EquipmentSlot.weapon, Rarity.epic), 1);
      expect(count(EquipmentSlot.weapon, Rarity.legendary), 2);
      expect(count(EquipmentSlot.body, Rarity.rare), 1);
      expect(count(EquipmentSlot.body, Rarity.epic), 2);
      expect(count(EquipmentSlot.body, Rarity.legendary), 3);
    });

    test('each slot takes the per-slot families in order', () {
      expect(RuneSockets.of(_item(EquipmentType.staff)),
          [RuneFamily.power, RuneFamily.affinity]);
      expect(RuneSockets.of(_item(EquipmentType.chestplate)),
          [RuneFamily.vitality, RuneFamily.affinity, RuneFamily.fortune]);
      expect(RuneSockets.of(_item(EquipmentType.ring, rarity: Rarity.rare)),
          [RuneFamily.fortune]);
    });

    test('a rune only fits an open socket of its family', () {
      final staff = _item(EquipmentType.staff, rarity: Rarity.rare);
      final crit = _rune(StatModifierType.critChance);
      final fire = _rune(StatModifierType.fireDamage);
      expect(RuneService.socketBlock(crit, staff, 0), isNull);
      expect(RuneService.socketBlock(fire, staff, 0), SocketBlock.wrongFamily);
      expect(RuneService.socketBlock(fire, staff, 1), SocketBlock.noSuchSocket);
      expect(
          RuneService.socketBlock(
              _rune(StatModifierType.critChance, characterId: 'other'),
              staff,
              0),
          SocketBlock.notYourRune);
    });
  });

  group('socketing in the database', () {
    late Database db;
    late String characterId;
    late EquipmentRepository equipmentRepository;
    late RuneService runeService;

    setUp(() async {
      db = await _freshDb();
      final created = await CharacterCreationService(db: db).create(
          name: 'Runes',
          characterClass: CharacterClass.mage,
          themeId: 'sunrise-peach');
      characterId = created.id;
      equipmentRepository = EquipmentRepository(db: db);
      runeService = RuneService(db: db);
    });

    tearDown(() => db.close());

    Future<Equipment> insertStaff(Rarity rarity) async {
      final staff = _item(EquipmentType.staff,
          rarity: rarity, id: 'staff', characterId: characterId);
      await equipmentRepository.insertEquipment(staff);
      return equipmentRepository.getEquipmentById('staff');
    }

    test('socketing moves a rune from the bag into the item, and it counts',
        () async {
      final staff = await insertStaff(Rarity.rare);
      final rune = _rune(StatModifierType.attackPower,
          rarity: Rarity.uncommon, characterId: characterId);
      await runeService.addRunes([rune]);
      expect(await runeService.socket(rune, staff, 0), isTrue);
      final loaded = await equipmentRepository.getEquipmentById('staff');
      expect(loaded.runeIn(0)?.id, rune.id);
      expect(await runeService.bagRunes(characterId), isEmpty);
      final stats = PlayerStatModifierStats.fromStatModifiers([loaded]);
      expect(stats.baseAttackPower, 6 + 6);
    });

    test('socketing over a rune swaps it back to the bag; unsocketing is free',
        () async {
      final staff = await insertStaff(Rarity.rare);
      final first = _rune(StatModifierType.attackPower,
          id: 'a', characterId: characterId);
      final second =
          _rune(StatModifierType.critChance, id: 'b', characterId: characterId);
      await runeService.addRunes([first, second]);
      await runeService.socket(first, staff, 0);
      var loaded = await equipmentRepository.getEquipmentById('staff');
      await runeService.socket(second, loaded, 0);
      loaded = await equipmentRepository.getEquipmentById('staff');
      expect(loaded.runes.map((r) => r.id), ['b']);
      expect((await runeService.bagRunes(characterId)).map((r) => r.id), ['a']);
      await runeService.unsocket(loaded.runes.single);
      expect((await runeService.bagRunes(characterId)).length, 2);
      expect(
          (await equipmentRepository.getEquipmentById('staff')).runes, isEmpty);
    });

    test('Raise Tier keeps sockets and runes, at their own value', () async {
      final staff = await insertStaff(Rarity.rare);
      final rune =
          _rune(StatModifierType.attackPower, characterId: characterId);
      await runeService.addRunes([rune]);
      await runeService.socket(rune, staff, 0);
      await EquipmentService(db: db)
          .raiseTier(await equipmentRepository.getEquipmentById('staff'));
      final raised = await equipmentRepository.getEquipmentById('staff');
      expect(raised.tier, 2);
      expect(raised.runes.single.id, rune.id);
      expect(raised.runes.single.value, 4);
    });

    test('Raise Rarity to Legendary opens the second socket', () async {
      final staff = await insertStaff(Rarity.epic);
      expect(RuneSockets.of(staff).length, 1);
      await EquipmentService(db: db)
          .upgradeEquipment(staff, CharacterClass.mage);
      final raised = await equipmentRepository.getEquipmentById('staff');
      expect(RuneSockets.of(raised), [RuneFamily.power, RuneFamily.affinity]);
      final fire = _rune(StatModifierType.fireDamage, characterId: characterId);
      await runeService.addRunes([fire]);
      expect(await runeService.socket(fire, raised, 1), isTrue);
    });

    test('deleting an item returns its runes to the bag', () async {
      final staff = await insertStaff(Rarity.rare);
      final rune =
          _rune(StatModifierType.attackPower, characterId: characterId);
      await runeService.addRunes([rune]);
      await runeService.socket(rune, staff, 0);
      await equipmentRepository.deleteEquipment('staff');
      final bag = await runeService.bagRunes(characterId);
      expect(bag.single.id, rune.id);
      expect(bag.single.isSocketed, isFalse);
    });

    test('deleting the character deletes its runes', () async {
      await runeService
          .addRunes([_rune(StatModifierType.armor, characterId: characterId)]);
      await CharacterRepository(db: db).deleteCharacter(characterId);
      expect(await RuneRepository(db: db).getRunesForCharacter(characterId),
          isEmpty);
    });

    test('the v39 migration is safe to run twice', () async {
      await QuestvaleDB.migrateRunes(db);
      await QuestvaleDB.migrateRunes(db);
      expect(await RuneRepository(db: db).getRunesForCharacter(characterId),
          isEmpty);
    });
  });
}
