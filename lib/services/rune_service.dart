import 'dart:math';

import 'package:questvale/data/models/equipment.dart';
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

  final RuneRepository runeRepository;

  RuneService({required Database db}) : runeRepository = RuneRepository(db: db);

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
