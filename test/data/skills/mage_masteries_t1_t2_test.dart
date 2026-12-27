import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/arcane_bolt.dart';
import 'package:questvale/data/skills/chilling_wave.dart';
import 'package:questvale/data/skills/ember_burst.dart';
import 'package:questvale/data/skills/frost_shard.dart';
import 'package:questvale/data/skills/frostfire_spark.dart';
import 'package:questvale/data/skills/hoarfrost_burst.dart';
import 'package:questvale/data/skills/ice_spike.dart';
import 'package:questvale/data/skills/kindle.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/mage_combat_hooks.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:questvale/services/status_effect_service.dart';

const _mastered = SkillMastery(level: 5, apSpent: 150);
const _maxTokens = SkillMastery(level: 5, apSpent: 150, tokens: 3);

Enemy _enemy(String id) => Enemy(
    id: id,
    enemyDataId: 'rat',
    encounterId: 'e',
    currentHealth: 10,
    position: 0);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SkillService skillService;
  setUpAll(() async {
    skillService = SkillService(gameData: await GameData.load());
  });

  T skill<T>(String id, SkillMastery mastery) =>
      skillService.getSkillById(id, level: 5, mastery: mastery) as T;

  test('every Tier 1 and Tier 2 active has its Mastery written', () async {
    final gameData = await GameData.load();
    final actives = gameData.skills.where((s) =>
        s.characterClass == CharacterClass.mage &&
        s.type == SkillType.active &&
        (s.tier == 1 || s.tier == 2));
    for (final s in actives) {
      expect(s.masteryName, isNotNull, reason: s.id);
      expect(s.masteryDescription, isNotNull, reason: s.id);
    }
  });

  group('Attuned Bolt', () {
    test('strikes with the last banked element, Physical before any', () {
      expect(ArcaneBolt.attunedType(null), SkillDamageType.physical);
      expect(ArcaneBolt.attunedType(MoteElement.fire), SkillDamageType.fire);
      expect(ArcaneBolt.attunedType(MoteElement.ice), SkillDamageType.ice);
    });

    test('the bank remembers the last mote it banked, not a fizzled one', () {
      var motes = const MageMotes(characterId: 'c');
      expect(motes.lastBanked, isNull);
      motes = motes.generate(MoteElement.fire, cap: 3);
      expect(motes.lastBanked, MoteElement.fire);
      motes = motes.generate(MoteElement.ice, cap: 3);
      expect(motes.lastBanked, MoteElement.ice);
      motes = motes.generate(MoteElement.fire, cap: 3); // full: 3
      motes = motes.generate(MoteElement.ice, cap: 3); // fizzles
      expect(motes.lastBanked, MoteElement.fire);
      // Spending keeps it.
      expect(motes.consumeAll(MoteElement.fire).motes.lastBanked,
          MoteElement.fire);
    });
  });

  group('token steps (Achievements add tokens later)', () {
    test('Splintering Shard Slows 1 → 3 others', () {
      expect(
          skill<FrostShard>('mage-1-frost_shard', _mastered).splinterCount, 1);
      expect(
          skill<FrostShard>('mage-1-frost_shard', _maxTokens).splinterCount, 3);
    });

    test('Hoarfrost Aegis lasts 12h → 24h', () {
      expect(
          skill<HoarfrostBurst>('mage-1-hoarfrost_burst', _mastered)
              .aegisDuration,
          const Duration(hours: 12));
      expect(
          skill<HoarfrostBurst>('mage-1-hoarfrost_burst', _maxTokens)
              .aegisDuration,
          const Duration(hours: 24));
    });

    test('Lingering Cold weakens 50% → 80%', () {
      expect(
          skill<IceSpike>('mage-2-ice_spike', _mastered).lingeringColdPercent,
          50);
      expect(
          skill<IceSpike>('mage-2-ice_spike', _maxTokens).lingeringColdPercent,
          80);
    });

    test('Bonfire spills onto 1 → 3 enemies', () {
      expect(skill<Kindle>('mage-2-kindle', _mastered).spillTargets, 1);
      expect(skill<Kindle>('mage-2-kindle', _maxTokens).spillTargets, 3);
    });

    test('Glacial Bulwark gives 6% → 10% max HP per enemy', () {
      expect(
          skill<ChillingWave>('mage-2-chilling_wave', _mastered)
              .bulwarkPerEnemy,
          closeTo(0.06, 1e-9));
      expect(
          skill<ChillingWave>('mage-2-chilling_wave', _maxTokens)
              .bulwarkPerEnemy,
          closeTo(0.10, 1e-9));
    });

    test('an unmastered skill has no tokens to step', () {
      final lv4 = skillService.getSkillById('mage-2-ice_spike',
          level: 4,
          mastery: const SkillMastery(level: 4, apSpent: 400, tokens: 3));
      expect(lv4.isMastered, isFalse);
      expect(lv4.mastery.tokenStep(50, 80), 50);
    });
  });

  group('kill, spill and seek rules', () {
    test('Wildfire Burst carries half the overkill, all of it at 3 tokens', () {
      expect(EmberBurst.wildfireJump(40, 0.5), 20);
      expect(EmberBurst.wildfireJump(40, 1.0), 40);
      expect(EmberBurst.wildfireJump(0, 1.0), 0);
    });

    test('Firestorm passes half the stacks, never less than 1', () {
      expect(MageCombatHooks.firestormStacks(10, 0.5), 5);
      expect(MageCombatHooks.firestormStacks(1, 0.5), 1);
      expect(MageCombatHooks.firestormStacks(7, 1.0), 7);
      expect(MageCombatHooks.firestormStacks(0, 1.0), 0);
    });

    test('Shatterguard is half of the shield, all of it at 3 tokens', () {
      expect(MageCombatHooks.shatterguardRaw(60, 0.5), 30);
      expect(MageCombatHooks.shatterguardRaw(60, 1.0), 60);
    });

    test('Bonfire only spills what is past the cap', () {
      expect(Kindle.overflow(6, 6, 10), 2);
      expect(Kindle.overflow(0, 6, 10), 0);
      expect(Kindle.overflow(10, 4, 10), 4);
    });

    test('Seeking Spark keeps the target if it can react, else seeks', () {
      final a = _enemy('a'), b = _enemy('b');
      expect(FrostfireSpark.seekTarget(a, [b, a]).id, 'a');
      expect(FrostfireSpark.seekTarget(a, [b]).id, 'b');
      expect(FrostfireSpark.seekTarget(a, []).id, 'a');
    });
  });

  group('new status kinds', () {
    test('Hoarfrost Aegis is a self-buff no duration gear touches', () {
      expect(StatusEffectType.hoarfrostAegis.isSelfBuff, isTrue);
      expect(StatusEffectType.hoarfrostAegis.durationGearApplies, isFalse);
      expect(
          StatusEffectService.scaledDuration(
              const Duration(hours: 12), StatusEffectType.hoarfrostAegis, 1.5),
          const Duration(hours: 12));
    });

    test('Lingering Cold clears with the enemy attack it weakened', () {
      expect(CombatMarkerType.lingeringCold.clearedByOwnAttack, isTrue);
      expect(
          CombatMarkerType.lingeringCold.maxStacks, greaterThanOrEqualTo(80));
    });

    test('saved indexes only grew at the end', () {
      expect(StatusEffectType.hoarfrostAegis.index, 9);
      expect(CombatMarkerType.lingeringCold.index, 5);
    });
  });
}
