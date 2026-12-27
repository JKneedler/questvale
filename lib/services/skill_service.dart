import 'package:questvale/data/models/character.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/arcane_bolt.dart';
import 'package:questvale/data/skills/blizzard.dart';
import 'package:questvale/data/skills/convergence.dart';
import 'package:questvale/data/skills/pyroclasm.dart';
import 'package:questvale/data/skills/absolute_zero.dart';
import 'package:questvale/data/skills/frostfire_ascendance.dart';
import 'package:questvale/data/skills/eternal_flame.dart';
import 'package:questvale/data/skills/rime_eternal.dart';
import 'package:questvale/data/skills/perfect_balance.dart';
import 'package:questvale/data/skills/hearthfire.dart';
import 'package:questvale/data/skills/inferno.dart';
import 'package:questvale/data/skills/thermal_overload.dart';
import 'package:questvale/data/skills/winters_heart.dart';
import 'package:questvale/data/skills/burning_veins.dart';
import 'package:questvale/data/skills/cadence.dart';
import 'package:questvale/data/skills/combust.dart';
import 'package:questvale/data/skills/deep_cold.dart';
import 'package:questvale/data/skills/frostfire_brand.dart';
import 'package:questvale/data/skills/permafrost.dart';
import 'package:questvale/data/skills/scorch.dart';
import 'package:questvale/data/skills/shatter.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/base_passive_skill.dart';
import 'package:questvale/data/skills/blazing_spirit.dart';
import 'package:questvale/data/skills/chilling_wave.dart';
import 'package:questvale/data/skills/crystal_skin.dart';
import 'package:questvale/data/skills/elemental_affinity.dart';
import 'package:questvale/data/skills/ember_burst.dart';
import 'package:questvale/data/skills/firebolt.dart';
import 'package:questvale/data/skills/flame_surge.dart';
import 'package:questvale/data/skills/frost_armor.dart';
import 'package:questvale/data/skills/frost_shard.dart';
import 'package:questvale/data/skills/frostfire_spark.dart';
import 'package:questvale/data/skills/hoarfrost_burst.dart';
import 'package:questvale/data/skills/ice_spike.dart';
import 'package:questvale/data/skills/kindle.dart';
import 'package:questvale/data/skills/kindling_spirit.dart';
import 'package:questvale/data/skills/thermal_shock.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/services/class_combat_hooks.dart';
import 'package:questvale/services/mage_combat_hooks.dart';
import 'package:questvale/services/rogue_combat_hooks.dart';
import 'package:questvale/services/warrior_combat_hooks.dart';
import 'package:questvale/data/skills/slash.dart';
import 'package:questvale/data/skills/quick_strike.dart';
import 'package:questvale/data/skills/assassinate.dart';
import 'package:questvale/data/skills/vanish.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';
import 'package:questvale/data/skills/toxic_cloud.dart';
import 'package:questvale/data/skills/mirror.dart';
import 'package:questvale/data/skills/snare.dart';
import 'package:questvale/data/skills/opportunist.dart';
import 'package:questvale/data/skills/venomcraft.dart';
import 'package:questvale/data/skills/death_mark.dart';
import 'package:questvale/data/skills/plague.dart';
import 'package:questvale/data/skills/puppet_master.dart';
import 'package:questvale/data/skills/executioner.dart';
import 'package:questvale/data/skills/pandemic.dart';
import 'package:questvale/data/skills/master_of_tricks.dart';
import 'package:questvale/data/skills/massacre.dart';
import 'package:questvale/data/skills/venom_storm.dart';
import 'package:questvale/data/skills/smoke_bomb.dart';
import 'package:questvale/data/skills/deep_shadows.dart';
import 'package:questvale/data/skills/creeping_venom.dart';
import 'package:questvale/data/skills/overflow.dart';
import 'package:questvale/data/skills/eviscerate.dart';
import 'package:questvale/data/skills/fester.dart';
import 'package:questvale/data/skills/corrode.dart';
import 'package:questvale/data/skills/backfire.dart';
import 'package:questvale/data/skills/spring.dart';
import 'package:questvale/data/skills/unseen.dart';
import 'package:questvale/data/skills/lethality.dart';
import 'package:questvale/data/skills/dirty_fighting.dart';
import 'package:questvale/data/skills/precise_strike.dart';
import 'package:questvale/data/skills/ambush.dart';
import 'package:questvale/data/skills/envenom.dart';
import 'package:questvale/data/skills/tripwire.dart';
import 'package:questvale/data/skills/shadowstep.dart';
import 'package:questvale/data/skills/keen_eye.dart';
import 'package:questvale/data/skills/cunning.dart';
import 'package:questvale/data/skills/provoke.dart';
import 'package:questvale/data/skills/heavy_blow.dart';
import 'package:questvale/data/skills/brace.dart';
import 'package:questvale/data/skills/reckless_swing.dart';
import 'package:questvale/data/skills/war_cry.dart';
import 'package:questvale/data/skills/hot_blooded.dart';
import 'package:questvale/data/skills/battle_hardened.dart';
import 'package:questvale/data/skills/battle_sense.dart';
import 'package:questvale/data/skills/bloodthirst.dart';
import 'package:questvale/data/skills/unbreakable.dart';
import 'package:questvale/data/skills/deathblow.dart';
import 'package:questvale/data/skills/call_to_arms.dart';
import 'package:questvale/data/skills/living_fortress.dart';
import 'package:questvale/data/skills/undying_rage.dart';
import 'package:questvale/data/skills/master_of_the_field.dart';
import 'package:questvale/data/skills/earthshaker.dart';
import 'package:questvale/data/skills/bloodstorm.dart';
import 'package:questvale/data/skills/onslaught.dart';
import 'package:questvale/data/skills/smoldering_wrath.dart';
import 'package:questvale/data/skills/frenzy.dart';
import 'package:questvale/data/skills/cold_fury.dart';
import 'package:questvale/data/skills/ironclad_opening.dart';
import 'package:questvale/data/skills/fortress.dart';
import 'package:questvale/data/skills/hold_the_line.dart';
import 'package:questvale/data/skills/momentum.dart';
import 'package:questvale/data/skills/rampage.dart';
import 'package:questvale/data/skills/second_wind.dart';
import 'package:questvale/data/skills/shield_slam.dart';
import 'package:questvale/data/skills/sundering_strike.dart';
import 'package:questvale/data/skills/bloodletting.dart';
import 'package:questvale/data/skills/bloodlust.dart';
import 'package:questvale/data/skills/challenge.dart';
import 'package:questvale/data/skills/cleave.dart';
import 'package:questvale/data/skills/punish.dart';
import 'package:questvale/data/skills/retaliate.dart';
import 'package:questvale/data/skills/unyielding.dart';
import 'package:questvale/services/mastery_service.dart';

// Both directions of a registry check between skills.json and a
// getSkillById/getPassiveSkillById switch: an id skills.json declares that
// the relevant switch has no case for, and (the rarer but still real
// direction) a case in the switch whose SkillData no longer exists — a
// stale entry left behind after a skill is renamed/removed from
// skills.json.
class SkillRegistryMismatch {
  final Set<String> missingFromRegistry;
  final Set<String> staleInRegistry;

  const SkillRegistryMismatch({
    required this.missingFromRegistry,
    required this.staleInRegistry,
  });

  bool get isEmpty => missingFromRegistry.isEmpty && staleInRegistry.isEmpty;

  @override
  String toString() =>
      'SkillService registry is out of sync with skills.json.\n'
      '${missingFromRegistry.isNotEmpty ? 'Missing a registry case for: ${missingFromRegistry.join(', ')}\n' : ''}'
      '${staleInRegistry.isNotEmpty ? 'Registered but no longer in skills.json: ${staleInRegistry.join(', ')}\n' : ''}';
}

class SkillService {
  final GameData gameData;

  // Every active-skill id getSkillById actually knows how to construct —
  // kept as an explicit set (not derived from the switch below, which code
  // can't introspect) so findRegistryMismatches can check both directions.
  // See the Skill System Foundations ticket's fail-fast-registry subtask.
  static const registeredActiveSkillIds = {
    'mage-1-arcane_bolt',
    'mage-1-firebolt',
    'mage-1-frost_shard',
    'mage-1-ember_burst',
    'mage-1-hoarfrost_burst',
    'mage-1-frost_armor',
    'mage-2-frostfire_spark',
    'mage-2-flame_surge',
    'mage-2-kindle',
    'mage-2-ice_spike',
    'mage-2-chilling_wave',
    'mage-3-scorch',
    'mage-3-combust',
    'mage-3-shatter',
    'mage-3-permafrost',
    'mage-3-frostfire_brand',
    'mage-4-inferno',
    'mage-4-blizzard',
    'mage-4-convergence',
    'mage-5-pyroclasm',
    'mage-5-absolute_zero',
    'mage-5-frostfire_ascendance',
    'warrior-1-slash',
    'warrior-1-provoke',
    'warrior-1-heavy_blow',
    'warrior-1-brace',
    'warrior-1-reckless_swing',
    'warrior-1-war_cry',
    'warrior-2-punish',
    'warrior-2-challenge',
    'warrior-2-cleave',
    'warrior-2-retaliate',
    'warrior-2-bloodletting',
    'warrior-3-sundering_strike',
    'warrior-3-shield_slam',
    'warrior-3-rampage',
    'warrior-3-second_wind',
    'warrior-3-hold_the_line',
    'warrior-4-earthshaker',
    'warrior-4-bloodstorm',
    'warrior-4-onslaught',
    'warrior-5-unbreakable',
    'warrior-5-deathblow',
    'warrior-5-call_to_arms',
    'rogue-1-quick_strike',
    'rogue-1-precise_strike',
    'rogue-1-ambush',
    'rogue-1-envenom',
    'rogue-1-tripwire',
    'rogue-1-shadowstep',
    'rogue-2-assassinate',
    'rogue-2-vanish',
    'rogue-2-dormant_toxin',
    'rogue-2-toxic_cloud',
    'rogue-2-mirror',
    'rogue-2-snare',
    'rogue-3-eviscerate',
    'rogue-3-fester',
    'rogue-3-corrode',
    'rogue-3-backfire',
    'rogue-3-spring',
    'rogue-4-massacre',
    'rogue-4-venom_storm',
    'rogue-4-smoke_bomb',
    'rogue-5-death_mark',
    'rogue-5-plague',
    'rogue-5-puppet_master',
  };

  // Same idea, for getPassiveSkillById.
  static const registeredPassiveSkillIds = {
    'mage-1-kindling_spirit',
    'mage-2-thermal_shock',
    'mage-1-elemental_affinity',
    'mage-2-blazing_spirit',
    'mage-2-crystal_skin',
    'mage-3-cadence',
    'mage-3-burning_veins',
    'mage-3-deep_cold',
    'mage-4-hearthfire',
    'mage-4-winters_heart',
    'mage-4-thermal_overload',
    'mage-5-eternal_flame',
    'mage-5-rime_eternal',
    'mage-5-perfect_balance',
    'warrior-1-hot_blooded',
    'warrior-1-battle_hardened',
    'warrior-2-battle_sense',
    'warrior-2-bloodlust',
    'warrior-2-unyielding',
    'warrior-3-momentum',
    'warrior-3-fortress',
    'warrior-3-bloodthirst',
    'warrior-4-smoldering_wrath',
    'warrior-4-frenzy',
    'warrior-4-cold_fury',
    'warrior-4-ironclad_opening',
    'warrior-5-living_fortress',
    'warrior-5-undying_rage',
    'warrior-5-master_of_the_field',
    'rogue-1-keen_eye',
    'rogue-1-cunning',
    'rogue-2-opportunist',
    'rogue-2-venomcraft',
    'rogue-3-unseen',
    'rogue-3-lethality',
    'rogue-3-dirty_fighting',
    'rogue-4-deep_shadows',
    'rogue-4-creeping_venom',
    'rogue-4-overflow',
    'rogue-5-executioner',
    'rogue-5-pandemic',
    'rogue-5-master_of_tricks',
  };

  SkillService({required this.gameData}) {
    // Debug-mode only (assert bodies are stripped from release builds) —
    // a mismatch should fail loudly the moment a SkillService is
    // constructed, not the first time a player happens to tap the one
    // button that exposes it.
    assert(() {
      final activeMismatch = findRegistryMismatches(_declaredActiveSkillIds());
      if (!activeMismatch.isEmpty) throw StateError(activeMismatch.toString());
      final passiveMismatch =
          findPassiveRegistryMismatches(_declaredPassiveSkillIds());
      if (!passiveMismatch.isEmpty) {
        throw StateError(passiveMismatch.toString());
      }
      return true;
    }());
  }

  Set<String> _declaredActiveSkillIds() => gameData.skills
      .where((skill) => skill.type == SkillType.active)
      .map((skill) => skill.id)
      .toSet();

  Set<String> _declaredPassiveSkillIds() => gameData.skills
      .where((skill) => skill.type == SkillType.passive)
      .map((skill) => skill.id)
      .toSet();

  // Pure — no GameData/asset loading required, unit testable on its own
  // (see skill_service_test.dart).
  static SkillRegistryMismatch findRegistryMismatches(
      Set<String> declaredActiveSkillIds) {
    return _mismatch(declaredActiveSkillIds, registeredActiveSkillIds);
  }

  static SkillRegistryMismatch findPassiveRegistryMismatches(
      Set<String> declaredPassiveSkillIds) {
    return _mismatch(declaredPassiveSkillIds, registeredPassiveSkillIds);
  }

  static SkillRegistryMismatch _mismatch(
      Set<String> declared, Set<String> registered) {
    return SkillRegistryMismatch(
      missingFromRegistry: declared.difference(registered),
      staleInRegistry: registered.difference(declared),
    );
  }

  // level defaults to 1 for callers that don't have a real CharacterSkill
  // row to read from yet (e.g. previewing a not-yet-unlocked skill on the
  // Skills Gear-Up screen) — an owned skill's actual level should always
  // be passed explicitly, same as getPassiveSkillById.
  // [mastery] is the owned skill's Mastery state (SkillMastery.of its
  // CharacterSkill); previews leave it at none.
  BaseActiveSkill getSkillById(String id,
      {int level = 1, SkillMastery mastery = SkillMastery.none}) {
    return _buildActive(id, level)..mastery = mastery;
  }

  // An owned skill, with its level and Mastery.
  BaseActiveSkill ownedSkill(CharacterSkill skill) =>
      getSkillById(skill.skillId,
          level: skill.level, mastery: SkillMastery.of(skill));

  BaseActiveSkill _buildActive(String id, int level) {
    final skillData = gameData.getSkillDataById(id);
    switch (skillData.id) {
      case 'mage-1-arcane_bolt':
        return ArcaneBolt(data: skillData, level: level);
      case 'mage-1-firebolt':
        return Firebolt(data: skillData, level: level);
      case 'mage-1-frost_shard':
        return FrostShard(data: skillData, level: level);
      case 'mage-1-ember_burst':
        return EmberBurst(data: skillData, level: level);
      case 'mage-1-hoarfrost_burst':
        return HoarfrostBurst(data: skillData, level: level);
      case 'mage-1-frost_armor':
        return FrostArmor(data: skillData, level: level);
      case 'mage-2-frostfire_spark':
        return FrostfireSpark(data: skillData, level: level);
      case 'mage-2-flame_surge':
        return FlameSurge(data: skillData, level: level);
      case 'mage-2-kindle':
        return Kindle(data: skillData, level: level);
      case 'mage-2-ice_spike':
        return IceSpike(data: skillData, level: level);
      case 'mage-2-chilling_wave':
        return ChillingWave(data: skillData, level: level);
      case 'mage-3-scorch':
        return Scorch(data: skillData, level: level);
      case 'mage-3-combust':
        return Combust(data: skillData, level: level);
      case 'mage-3-shatter':
        return Shatter(data: skillData, level: level);
      case 'mage-3-permafrost':
        return Permafrost(data: skillData, level: level);
      case 'mage-3-frostfire_brand':
        return FrostfireBrand(data: skillData, level: level);
      case 'mage-4-inferno':
        return Inferno(data: skillData, level: level);
      case 'mage-4-blizzard':
        return Blizzard(data: skillData, level: level);
      case 'mage-4-convergence':
        return Convergence(data: skillData, level: level);
      case 'mage-5-pyroclasm':
        return Pyroclasm(data: skillData, level: level);
      case 'mage-5-absolute_zero':
        return AbsoluteZero(data: skillData, level: level);
      case 'mage-5-frostfire_ascendance':
        return FrostfireAscendance(data: skillData, level: level);
      case 'warrior-1-slash':
        return Slash(data: skillData, level: level);
      case 'rogue-1-quick_strike':
        return QuickStrike(data: skillData, level: level);
      case 'rogue-1-precise_strike':
        return PreciseStrike(data: skillData, level: level);
      case 'rogue-1-ambush':
        return Ambush(data: skillData, level: level);
      case 'rogue-1-envenom':
        return Envenom(data: skillData, level: level);
      case 'rogue-1-tripwire':
        return Tripwire(data: skillData, level: level);
      case 'rogue-1-shadowstep':
        return Shadowstep(data: skillData, level: level);
      case 'rogue-2-assassinate':
        return Assassinate(data: skillData, level: level);
      case 'rogue-2-vanish':
        return Vanish(data: skillData, level: level);
      case 'rogue-2-dormant_toxin':
        return DormantToxin(data: skillData, level: level);
      case 'rogue-2-toxic_cloud':
        return ToxicCloud(data: skillData, level: level);
      case 'rogue-2-mirror':
        return Mirror(data: skillData, level: level);
      case 'rogue-2-snare':
        return Snare(data: skillData, level: level);
      case 'rogue-3-eviscerate':
        return Eviscerate(data: skillData, level: level);
      case 'rogue-3-fester':
        return Fester(data: skillData, level: level);
      case 'rogue-3-corrode':
        return Corrode(data: skillData, level: level);
      case 'rogue-3-backfire':
        return Backfire(data: skillData, level: level);
      case 'rogue-3-spring':
        return Spring(data: skillData, level: level);
      case 'rogue-4-massacre':
        return Massacre(data: skillData, level: level);
      case 'rogue-4-venom_storm':
        return VenomStorm(data: skillData, level: level);
      case 'rogue-4-smoke_bomb':
        return SmokeBomb(data: skillData, level: level);
      case 'rogue-5-death_mark':
        return DeathMark(data: skillData, level: level);
      case 'rogue-5-plague':
        return Plague(data: skillData, level: level);
      case 'rogue-5-puppet_master':
        return PuppetMaster(data: skillData, level: level);
      case 'warrior-1-provoke':
        return Provoke(data: skillData, level: level);
      case 'warrior-1-heavy_blow':
        return HeavyBlow(data: skillData, level: level);
      case 'warrior-1-brace':
        return Brace(data: skillData, level: level);
      case 'warrior-1-reckless_swing':
        return RecklessSwing(data: skillData, level: level);
      case 'warrior-1-war_cry':
        return WarCry(data: skillData, level: level);
      case 'warrior-2-punish':
        return Punish(data: skillData, level: level);
      case 'warrior-2-challenge':
        return Challenge(data: skillData, level: level);
      case 'warrior-2-cleave':
        return Cleave(data: skillData, level: level);
      case 'warrior-2-retaliate':
        return Retaliate(data: skillData, level: level);
      case 'warrior-2-bloodletting':
        return Bloodletting(data: skillData, level: level);
      case 'warrior-3-sundering_strike':
        return SunderingStrike(data: skillData, level: level);
      case 'warrior-3-shield_slam':
        return ShieldSlam(data: skillData, level: level);
      case 'warrior-3-rampage':
        return Rampage(data: skillData, level: level);
      case 'warrior-3-second_wind':
        return SecondWind(data: skillData, level: level);
      case 'warrior-3-hold_the_line':
        return HoldTheLine(data: skillData, level: level);
      case 'warrior-4-earthshaker':
        return Earthshaker(data: skillData, level: level);
      case 'warrior-4-bloodstorm':
        return Bloodstorm(data: skillData, level: level);
      case 'warrior-4-onslaught':
        return Onslaught(data: skillData, level: level);
      case 'warrior-5-unbreakable':
        return Unbreakable(data: skillData, level: level);
      case 'warrior-5-deathblow':
        return Deathblow(data: skillData, level: level);
      case 'warrior-5-call_to_arms':
        return CallToArms(data: skillData, level: level);
      default:
        throw Exception('Skill not found: $id');
    }
  }

  // Passives don't have an "active skill slot" the way actives do — a
  // character just has (or doesn't have) a CharacterSkill row for one; see
  // PlayerCubit.loadCharacter for where this actually gets called
  // (once per passive CharacterSkill row) to build the stat modifiers that
  // feed PlayerStatModifierStats.
  BasePassiveSkill getPassiveSkillById(String id, {required int level}) {
    final skillData = gameData.getSkillDataById(id);
    switch (skillData.id) {
      case 'mage-1-elemental_affinity':
        return ElementalAffinity(data: skillData, level: level);
      case 'mage-1-kindling_spirit':
        return KindlingSpirit(data: skillData, level: level);
      case 'mage-2-thermal_shock':
        return ThermalShock(data: skillData, level: level);
      case 'mage-2-blazing_spirit':
        return BlazingSpirit(data: skillData, level: level);
      case 'mage-2-crystal_skin':
        return CrystalSkin(data: skillData, level: level);
      case 'mage-3-cadence':
        return Cadence(data: skillData, level: level);
      case 'mage-3-burning_veins':
        return BurningVeins(data: skillData, level: level);
      case 'mage-3-deep_cold':
        return DeepCold(data: skillData, level: level);
      case 'mage-4-hearthfire':
        return Hearthfire(data: skillData, level: level);
      case 'mage-4-winters_heart':
        return WintersHeart(data: skillData, level: level);
      case 'mage-4-thermal_overload':
        return ThermalOverload(data: skillData, level: level);
      case 'mage-5-eternal_flame':
        return EternalFlame(data: skillData, level: level);
      case 'mage-5-rime_eternal':
        return RimeEternal(data: skillData, level: level);
      case 'mage-5-perfect_balance':
        return PerfectBalance(data: skillData, level: level);
      case 'warrior-1-hot_blooded':
        return HotBlooded(data: skillData, level: level);
      case 'warrior-1-battle_hardened':
        return BattleHardened(data: skillData, level: level);
      case 'rogue-1-keen_eye':
        return KeenEye(data: skillData, level: level);
      case 'rogue-1-cunning':
        return Cunning(data: skillData, level: level);
      case 'rogue-2-opportunist':
        return Opportunist(data: skillData, level: level);
      case 'rogue-2-venomcraft':
        return Venomcraft(data: skillData, level: level);
      case 'rogue-3-unseen':
        return Unseen(data: skillData, level: level);
      case 'rogue-3-lethality':
        return Lethality(data: skillData, level: level);
      case 'rogue-3-dirty_fighting':
        return DirtyFighting(data: skillData, level: level);
      case 'rogue-4-deep_shadows':
        return DeepShadows(data: skillData, level: level);
      case 'rogue-4-creeping_venom':
        return CreepingVenom(data: skillData, level: level);
      case 'rogue-4-overflow':
        return Overflow(data: skillData, level: level);
      case 'rogue-5-executioner':
        return Executioner(data: skillData, level: level);
      case 'rogue-5-pandemic':
        return Pandemic(data: skillData, level: level);
      case 'rogue-5-master_of_tricks':
        return MasterOfTricks(data: skillData, level: level);
      case 'warrior-2-battle_sense':
        return BattleSense(data: skillData, level: level);
      case 'warrior-2-bloodlust':
        return Bloodlust(data: skillData, level: level);
      case 'warrior-2-unyielding':
        return Unyielding(data: skillData, level: level);
      case 'warrior-3-momentum':
        return Momentum(data: skillData, level: level);
      case 'warrior-3-fortress':
        return Fortress(data: skillData, level: level);
      case 'warrior-3-bloodthirst':
        return Bloodthirst(data: skillData, level: level);
      case 'warrior-4-smoldering_wrath':
        return SmolderingWrath(data: skillData, level: level);
      case 'warrior-4-frenzy':
        return Frenzy(data: skillData, level: level);
      case 'warrior-4-cold_fury':
        return ColdFury(data: skillData, level: level);
      case 'warrior-4-ironclad_opening':
        return IroncladOpening(data: skillData, level: level);
      case 'warrior-5-living_fortress':
        return LivingFortress(data: skillData, level: level);
      case 'warrior-5-undying_rage':
        return UndyingRage(data: skillData, level: level);
      case 'warrior-5-master_of_the_field':
        return MasterOfTheField(data: skillData, level: level);
      default:
        throw Exception('Passive skill not found: $id');
    }
  }

  // Every stat modifier `character`'s equipped/invested passive skills
  // contribute — one BasePassiveSkill.statModifiers(...) call per passive
  // CharacterSkill row, concatenated. Lives here (not duplicated inline)
  // so both PlayerCubit and TodosOverviewCubit build a PlayerCombatStats
  // for the same character from the exact same gather-and-filter logic.
  List<PassiveStatModifier> passiveModifiersFor(Character character) {
    return [
      for (final characterSkill in character.skills)
        if (gameData.getSkillDataById(characterSkill.skillId).type ==
            SkillType.passive)
          ...getPassiveSkillById(characterSkill.skillId,
                  level: characterSkill.level)
              .statModifiers(),
    ];
  }

  // The class's event-driven rules for [character] (see ClassCombatHooks):
  // the engines call them on hits taken and enemy deaths. Built from the
  // owned active skills so Mastery effects can check isMastered.
  ClassCombatHooks combatHooksFor(
      Character character, PlayerCombatStats playerCombatStats) {
    switch (character.characterClass) {
      case CharacterClass.mage:
        return MageCombatHooks(
          character: character,
          playerCombatStats: playerCombatStats,
          ownedSkills: {
            for (final skill in character.skills)
              if (registeredActiveSkillIds.contains(skill.skillId))
                skill.skillId: ownedSkill(skill),
          },
        );
      case CharacterClass.warrior:
        return WarriorCombatHooks(
          character: character,
          playerCombatStats: playerCombatStats,
          ownedSkills: {
            for (final skill in character.skills)
              if (registeredActiveSkillIds.contains(skill.skillId))
                skill.skillId: ownedSkill(skill),
          },
        );
      case CharacterClass.rogue:
        return RogueCombatHooks(
          character: character,
          playerCombatStats: playerCombatStats,
          ownedSkills: {
            for (final skill in character.skills)
              if (registeredActiveSkillIds.contains(skill.skillId))
                skill.skillId: ownedSkill(skill),
          },
        );
      default:
        return ClassCombatHooks.none;
    }
  }
}
