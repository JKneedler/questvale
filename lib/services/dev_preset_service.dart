import 'dart:math';

import 'package:collection/collection.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/dev_character_service.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/gear_builder.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/services/skill_service.dart';
import 'package:sqflite/sqflite.dart';

// The developer presets (vault: Account Page, "Presets"). Not saved
// anywhere, so the order is free.
enum DevPreset {
  fresh,
  mid,
  endgame;

  String get label {
    switch (this) {
      case DevPreset.fresh:
        return 'Fresh';
      case DevPreset.mid:
        return 'Mid';
      case DevPreset.endgame:
        return 'Endgame';
    }
  }

  String get description {
    final plan = DevPresetPlan.of(this);
    switch (this) {
      case DevPreset.fresh:
        return 'Level 1, starter kit and weapon';
      case DevPreset.mid:
        return 'Level ${plan.level}, Tiers 1–${plan.maxSkillTier} Lv5 '
            'Mastered, Tier III Epic gear';
      case DevPreset.endgame:
        return 'Level ${plan.level}, every skill Lv5 Mastered with '
            '${plan.tokens} tokens, Tier VI Legendary gear, free casting';
    }
  }
}

// What a preset sets up. The same for every class: the class's own skills
// and gear fill it in, so Warrior and Rogue presets come for free once
// their skills exist (C7, C11).
class DevPresetPlan {
  final int level;
  // Skills in tiers up to this one are Lv5 and Mastered; 0 means only the
  // class's starter skill, at Lv1.
  final int maxSkillTier;
  final int tokens;
  // Null: the starter weapon only.
  final int? gearTier;
  final Rarity? gearRarity;
  final bool freeCasting;

  const DevPresetPlan({
    required this.level,
    required this.maxSkillTier,
    this.tokens = 0,
    this.gearTier,
    this.gearRarity,
    this.freeCasting = false,
  });

  static DevPresetPlan of(DevPreset preset) {
    switch (preset) {
      case DevPreset.fresh:
        return const DevPresetPlan(level: 1, maxSkillTier: 0);
      case DevPreset.mid:
        return const DevPresetPlan(
            level: 40, maxSkillTier: 3, gearTier: 3, gearRarity: Rarity.epic);
      case DevPreset.endgame:
        return const DevPresetPlan(
            level: 80,
            maxSkillTier: 5,
            tokens: SkillMastery.maxTokens,
            gearTier: 6,
            gearRarity: Rarity.legendary,
            freeCasting: true);
    }
  }

  // The skills the plan gives Lv5 and Mastered. Pure.
  List<SkillData> masteredSkills(Iterable<SkillData> classSkills) =>
      classSkills.where((s) => s.tier <= maxSkillTier).toList();

  // One item per slot, two rings, in the class's first type for each
  // slot (staff for a Mage). Pure.
  static List<EquipmentType> gearSet(CharacterClass characterClass) {
    final types = <EquipmentType>[];
    for (final slot in EquipmentSlot.values) {
      final type = EquipmentType.availableEquipmentTypes(characterClass)
          .firstWhereOrNull((t) => t.slot == slot);
      if (type == null) continue;
      types.add(type);
      if (slot == EquipmentSlot.ring) types.add(type);
    }
    return types;
  }

  // The active skills to put in the five slots: the highest tiers first,
  // so the newest kit is on the bar. Pure.
  static List<String> skillBar(Iterable<SkillData> owned) {
    final actives = owned.where((s) => s.type == SkillType.active).toList()
      ..sort((a, b) => b.tier.compareTo(a.tier));
    return actives.take(5).map((s) => s.id).toList();
  }
}

// Applies a preset to a test character: level, skills, gear, free casting,
// then full health and AP. Character only: no quest, no dummies.
class DevPresetService {
  final Database db;
  final GameData gameData;
  final CharacterRepository characterRepository;
  final EquipmentRepository equipmentRepository;
  final DevRepository devRepository;
  final DevCharacterService devCharacterService;

  DevPresetService({required this.db, required this.gameData})
      : characterRepository = CharacterRepository(db: db),
        equipmentRepository = EquipmentRepository(db: db),
        devRepository = DevRepository(db: db),
        devCharacterService = DevCharacterService(db: db);

  // Returns the character as saved, or null for a real character.
  Future<Character?> apply(String characterId, DevPreset preset,
      {Random? random}) async {
    if (!(await devRepository.getFlags(characterId)).isTest) return null;
    final plan = DevPresetPlan.of(preset);
    var character = await characterRepository.getCharacterById(characterId);
    final characterClass = character.characterClass;

    // Level.
    character = await characterRepository
        .updateCharacter(DevCharacterService.withLevel(character, plan.level));

    // Skills: the plan's at Lv5 and Mastered, the rest removed (the
    // starter stays, at Lv1).
    final classSkills = gameData.skills
        .where((s) => s.characterClass == characterClass)
        .toList();
    final mastered = plan.masteredSkills(classSkills).map((s) => s.id).toSet();
    for (final skill in classSkills) {
      final isStarter = characterClass.starterSkillId == skill.id;
      final master = mastered.contains(skill.id);
      character = await devCharacterService.setSkill(
        character,
        skillId: skill.id,
        level: master ? SkillMastery.requiredLevel : (isStarter ? 1 : 0),
        mastered: master,
        tokens: master ? plan.tokens : 0,
        isStarter: isStarter,
      );
    }

    // The skill bar.
    final owned = classSkills
        .where((s) => character.skills.any((owned) => owned.skillId == s.id));
    final bar = DevPresetPlan.skillBar(owned);
    for (var slot = 1; slot <= 5; slot++) {
      character = character.copyWithClearedActiveSkillSlot(slot);
    }
    for (var i = 0; i < bar.length; i++) {
      final row = character.skills.firstWhere((s) => s.skillId == bar[i]);
      character = character.copyWithActiveSkillSlot(i + 1, row);
    }

    // Gear: everything the character had goes; a fresh set is worn.
    character = DevCharacterService.unequipped(character);
    await characterRepository.updateCharacter(character);
    await equipmentRepository.deleteAllEquipmentForCharacter(characterId);
    if (plan.gearTier == null) {
      final weapon = EquipmentService.generateStarterWeapon(character);
      await equipmentRepository.insertEquipment(weapon);
      character =
          character.copyWithEquippedForSlot(EquipmentSlot.weapon, weapon);
    } else {
      var firstRing = true;
      for (final type in DevPresetPlan.gearSet(characterClass)) {
        final item = GearBuilder.build(
          character: character,
          type: type,
          tier: plan.gearTier!,
          rarity: plan.gearRarity!,
          modifiers: GearBuilder.fillRandom(
            characterClass: characterClass,
            type: type,
            rarity: plan.gearRarity!,
            picks: const [],
            random: random,
          ),
        );
        await equipmentRepository.insertEquipment(item);
        if (type.slot == EquipmentSlot.ring && !firstRing) {
          character = character.copyWith(equippedRing2: item);
        } else {
          character = character.copyWithEquippedForSlot(type.slot, item);
        }
        if (type.slot == EquipmentSlot.ring) firstRing = false;
      }
    }

    // Full health (with the new gear and passives) and full AP.
    final maxHealth = PlayerCombatStats(
      playerLevel: character.level,
      characterClass: characterClass,
      equipments: character.equippedEquipmentList,
      passiveModifiers:
          SkillService(gameData: gameData).passiveModifiersFor(character),
    ).maxHealth;
    character = await characterRepository.updateCharacter(character.copyWith(
      currentHealth: maxHealth,
      actionPoints: gameData.balance.apHoldingHardCap,
    ));

    await devRepository.setFreeCasting(characterId, plan.freeCasting);
    return characterRepository.getCharacterById(characterId);
  }
}
