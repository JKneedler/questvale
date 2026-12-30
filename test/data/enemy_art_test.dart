import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// The canvas of every enemy whose final art has landed (QUES-15 batches).
// A boss is 96px, a mini-boss 72px, others 48px or Small 36px (vault: Art
// Generation Guide, Sizes). Add each batch's enemies as it lands.
const Map<String, int> landedEnemyArt = {
  // QUES-56: Fieldlands and Verdant Hollow.
  'burrow-vole': 36,
  'bramble-badger': 48,
  'meadow-adder': 36,
  'kestrel': 48,
  'hornet-swarm': 48,
  'old-tusk': 96,
  'sporeling': 36,
  'bramble-bear': 48,
  'mossback-tortoise': 48,
  'glade-dryad': 48,
  'thorn-creeper': 48,
  'thornwarden': 72,
  'crystal-spriggan': 96,
  'verdant-pixie': 36,
  // QUES-57: Ashfen Marsh and Cragspire Foothills.
  'bog-leech': 36,
  'marsh-wisp': 36,
  'scree-kobold': 36,
  'mire-toad': 48,
  'bilespitter': 48,
  'reedstalker': 48,
  'shale-golem': 48,
  'crag-ogre': 48,
  'giantkin-slinger': 48,
  'ridge-harpy': 48,
  'cliff-ram': 48,
  'mirefang': 72,
  'skyrend': 72,
  'bog-hag': 96,
  'granitemaw': 96,
  // QUES-58: Ember Caverns and Howling Steppe, plus Forgeheart's look
  // after its first break (Shell Cracks).
  'cinder-bat': 36,
  'flame-imp': 36,
  'steppe-jackal': 36,
  'basalt-brute': 48,
  'kiln-keeper': 48,
  'cinder-hound': 48,
  'thunder-bison': 48,
  'dire-wolf': 48,
  'nomad-skirmisher': 48,
  'wind-shaman': 48,
  'greymanes-kin': 48,
  'cinderback': 72,
  'khara-the-outrider': 72,
  'forgeheart': 96,
  'forgeheart-break1': 96,
  'greymane': 96,
  // QUES-59: Shattered Coast and Obsidian Depths, plus the Obsidian
  // Colossus's looks after First Plate Falls and Heart Exposed.
  'wreck-gull': 48,
  'shellcracker-crab': 48,
  'reef-troll': 48,
  'drowned-deckhand': 48,
  'siren': 48,
  'captain-brine': 72,
  'the-kraken': 96,
  'kraken-tentacle': 48,
  'shard-mite': 36,
  'obsidian-golem': 48,
  'prism-sentinel': 48,
  'acid-crawler': 48,
  'shardfang-lurker': 48,
  'geodeheart': 72,
  'obsidian-colossus': 96,
  'obsidian-colossus-break1': 96,
  'obsidian-colossus-break2': 96,
  // QUES-60: Frostbound Expanse and Tomb of Whispers, plus the
  // Rimewyrm's and the Hollow Lich's looks after each of their two breaks.
  'rime-sprite': 36,
  'tundra-mammoth': 48,
  'frost-wraith': 48,
  'icebound-reaver': 48,
  'yeti-elder': 48,
  'the-pale-stalker': 72,
  'rimewyrm': 96,
  'rimewyrm-break1': 96,
  'rimewyrm-break2': 96,
  'bone-rattler': 48,
  'barrow-warden': 48,
  'whispering-shade': 48,
  'crypt-spider': 48,
  'grave-priest': 48,
  'bone-thrall': 48,
  'the-gravekeeper': 72,
  'the-hollow-lich': 96,
  'the-hollow-lich-break1': 96,
  'the-hollow-lich-break2': 96,
  // QUES-61: Eclipsed Citadel and Heart of the Abyss, plus the Eclipsed
  // King's and the Heart's looks after each of their two breaks.
  'citadel-squire': 48,
  'eclipse-knight': 48,
  'eclipse-priest': 48,
  'standard-bearer': 48,
  'tower-arbalest': 48,
  'kingsguard': 48,
  'the-inquisitor': 72,
  'the-eclipsed-king': 96,
  'the-eclipsed-king-break1': 96,
  'the-eclipsed-king-break2': 96,
  'void-spawn': 36,
  'echo-fragment': 36,
  'abyssal-behemoth': 48,
  'hollow-echo': 48,
  'dread-eye': 48,
  'abyss-caller': 48,
  'herald-of-the-void': 72,
  'the-heart': 96,
  'the-heart-break1': 96,
  'the-heart-break2': 96,
};

void main() {
  test('landed enemy art is on its canvas', () {
    landedEnemyArt.forEach((id, canvas) {
      final path = 'images/enemies/$id.png';
      // PNG IHDR: width and height, big-endian, at bytes 16 and 20.
      final data = ByteData.sublistView(File(path).readAsBytesSync());
      expect(data.getUint32(16), canvas, reason: path);
      expect(data.getUint32(20), canvas, reason: path);
    });
  });

  test('every live enemy in the 12 zones has final art', () {
    final zones = jsonDecode(File('data/quest_zones.json').readAsStringSync())
        as List<dynamic>;
    for (final zone in zones) {
      for (final enemy in zone['enemies'] as List<dynamic>) {
        if (enemy['retired'] == true) continue;
        expect(landedEnemyArt.containsKey(enemy['id']), isTrue,
            reason: enemy['id'] as String);
      }
    }
  });
}
