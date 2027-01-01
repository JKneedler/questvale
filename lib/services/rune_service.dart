import 'package:questvale/services/game_achievements.dart';
import 'package:questvale/services/achievement_service.dart';
import 'dart:math';

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

// Why a rune can't go into a socket (null = it can).
enum SocketBlock {
  noSuchSocket,
  wrongFamily,
  notYourRune,
}

// Runes in the inventory (vault: Runes/Overview, "Rune Services"):
// socketing and unsocketing at any level, both free.
class RuneService {
  static const runeDustId = RewardService.runeDustId;

  final Database db;
  final RuneRepository runeRepository;

  RuneService({required this.db}) : runeRepository = RuneRepository(db: db);

  /*

  --------------------------- Runesmith ---------------------------------

  The Runesmith's three services (vault: Runes/Overview, "Rune Services";
  Runes/Runesmith), with the numbers settled in C5.

  */

  // Fusing: 3 identical runes (same line and rarity) → 1 of the next
  // rarity, plus 1 Q and 3 shards, both at the target rarity's tier (a
  // rarity is worth a tier: Uncommon = II … Legendary = V).
  static const int fuseCount = 3;
  static const int fuseShards = 3;
  // Crafting: 10 Rune Dust + 1 Tier I Q → a Common rune of a chosen line.
  static const int craftDust = 10;

  static ForgeCost? fuseCost(
    Rarity from, {
    required List<QuestZone> zones,
    required List<MaterialData> materials,
  }) {
    if (from == Rarity.legendary) return null;
    final targetTier = Rune.valueTier(Rarity.values[from.index + 1]);
    return ForgeCost(
      gold: ForgeService.questGold(targetTier, zones),
      material: materials.firstWhereOrNull((m) => m.upgradeTier == targetTier),
      materialCount: fuseShards,
    );
  }

  static ForgeCost craftCost({
    required List<QuestZone> zones,
    required List<MaterialData> materials,
  }) =>
      ForgeCost(
        gold: ForgeService.questGold(1, zones),
        material: materials.firstWhereOrNull((m) => m.id == runeDustId),
        materialCount: craftDust,
      );

  // Salvage: Common 3, Uncommon 9, Rare 27, Epic 81, Legendary 243 (×3 a
  // step, in step with fusing).
  static int salvageDust(Rarity rarity) =>
      3 * math.pow(3, rarity.index).toInt();

  // Pays [cost] if the character has it all: the material first with a
  // checked update, then the gold. Returns whether it was paid.
  Future<bool> _pay(String characterId, ForgeCost cost) async {
    final material = cost.material;
    if (material == null) return false;
    final characterRepository = CharacterRepository(db: db);
    final character = await characterRepository.getCharacterById(characterId);
    if (character.gold < cost.gold) return false;
    final paid = await MaterialRepository(db: db)
        .spendMaterial(characterId, material.id, cost.materialCount);
    if (!paid) return false;
    await characterRepository
        .updateCharacter(character.copyWith(gold: character.gold - cost.gold));
    return true;
  }

  // Fuses [runes] (exactly 3 identical runes from the bag) into one of the
  // next rarity, if [cost] is paid. Returns the new rune, or null.
  Future<Rune?> fuse(List<Rune> runes, ForgeCost cost) async {
    if (runes.length != fuseCount) return null;
    final first = runes.first;
    if (first.rarity == Rarity.legendary) return null;
    if (runes.any((r) => !r.sameKindAs(first) || r.isSocketed)) return null;
    if (runes.map((r) => r.id).toSet().length != fuseCount) return null;
    if (!await _pay(first.characterId, cost)) return null;
    for (final rune in runes) {
      await runeRepository.deleteRune(rune.id);
    }
    final fused = Rune(
      id: Uuid().v4(),
      characterId: first.characterId,
      type: first.type,
      rarity: Rarity.values[first.rarity.index + 1],
    );
    await runeRepository.insertRune(fused);
    await GameAchievements(db)
        .count(first.characterId, AchievementMetrics.runesFused);
    return fused;
  }

  // Crafts a Common rune of [type] for the character, if [cost] is paid.
  Future<Rune?> craft(
      String characterId, StatModifierType type, ForgeCost cost) async {
    if (RuneFamily.of(type) == null) return null;
    if (!await _pay(characterId, cost)) return null;
    final rune = Rune(
        id: Uuid().v4(),
        characterId: characterId,
        type: type,
        rarity: Rarity.common);
    await runeRepository.insertRune(rune);
    return rune;
  }

  // Destroys a rune from the bag for its Rune Dust. Returns the Dust paid,
  // or 0 if it's socketed (take it out first).
  Future<int> salvage(Rune rune) async {
    if (rune.isSocketed) return 0;
    final dust = salvageDust(rune.rarity);
    await runeRepository.deleteRune(rune.id);
    await MaterialRepository(db: db).addMaterials(rune.characterId,
        [MaterialAmount(materialId: runeDustId, quantity: dust)]);
    return dust;
  }

  // A new rune a [characterClass] can use: a random line from its rune
  // pool (class gating, B10) at [rarity]. Pure.
  static Rune generate(
    String characterId,
    CharacterClass characterClass, {
    required Rarity rarity,
    Random? random,
  }) =>
      Rune(
        id: Uuid().v4(),
        characterId: characterId,
        type: Rune.randomType(characterClass, random: random),
        rarity: rarity,
      );

  // Whether [rune] fits socket [index] of [equipment]: the socket is open
  // at the item's rarity and takes the rune's family. Pure.
  static SocketBlock? socketBlock(Rune rune, Equipment equipment, int index) {
    if (rune.characterId != equipment.characterId) {
      return SocketBlock.notYourRune;
    }
    final sockets = RuneSockets.of(equipment);
    if (index < 0 || index >= sockets.length) return SocketBlock.noSuchSocket;
    if (sockets[index] != rune.family) return SocketBlock.wrongFamily;
    return null;
  }

  // Puts [rune] in socket [index] of [equipment]. A rune already there
  // goes back to the bag (a swap); [rune] leaves wherever it was. Returns
  // whether it was socketed.
  Future<bool> socket(Rune rune, Equipment equipment, int index) async {
    if (socketBlock(rune, equipment, index) != null) return false;
    final current = equipment.runeIn(index);
    if (current != null && current.id != rune.id) {
      await runeRepository.updateRune(current.unsocketed());
    }
    await runeRepository.updateRune(rune.socketedIn(equipment.id, index));
    return true;
  }

  // Takes [rune] out of its socket, into the bag. Free (C5).
  Future<void> unsocket(Rune rune) async {
    await runeRepository.updateRune(rune.unsocketed());
  }

  Future<List<Rune>> bagRunes(String characterId) =>
      runeRepository.getBagRunes(characterId);

  Future<void> addRunes(List<Rune> runes) async {
    for (final rune in runes) {
      await runeRepository.insertRune(rune);
    }
  }
}
