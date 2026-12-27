import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/models/character_stats.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/player_combat_stats.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

// Why a new character can't be made right now.
enum CharacterCreationBlock { atCap, emptyName, nameTooLong, classNotReady }

class CharacterCreationException implements Exception {
  final CharacterCreationBlock block;
  const CharacterCreationException(this.block);

  @override
  String toString() => 'CharacterCreationException($block)';
}

// Builds new characters (vault: Character Select, "New character page"):
// level 1, 0 gold, 0 AP, full health, the class's Tier I weapon equipped
// and its free basic attack in slot 1.
class CharacterCreationService {
  final Database db;
  final CharacterRepository characterRepository;
  final EquipmentRepository equipmentRepository;

  CharacterCreationService({required this.db})
      : characterRepository = CharacterRepository(db: db),
        equipmentRepository = EquipmentRepository(db: db);

  // The first rule a new character would break, or null if it can be made.
  // [existingCount] counts characters of the same kind: real ones against
  // the 5, or test ones against their own cap when [isTest].
  static CharacterCreationBlock? blockFor({
    required int existingCount,
    required String name,
    required CharacterClass characterClass,
    bool isTest = false,
  }) {
    if (existingCount >= (isTest ? maxTestCharacters : maxCharacters)) {
      return CharacterCreationBlock.atCap;
    }
    if (!characterClass.isPlayable || characterClass.starterSkillId == null) {
      return CharacterCreationBlock.classNotReady;
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) return CharacterCreationBlock.emptyName;
    if (trimmed.length > maxCharacterNameLength) {
      return CharacterCreationBlock.nameTooLong;
    }
    return null;
  }

  // Creates the character and makes it the active one. Throws
  // CharacterCreationException if [blockFor] says no.
  Future<Character> create({
    required String name,
    required CharacterClass characterClass,
    String themeId = DEFAULT_THEME_ID,
    bool isTest = false,
    DateTime? now,
  }) async {
    final block = blockFor(
      existingCount: await characterRepository.countCharacters(test: isTest),
      name: name,
      characterClass: characterClass,
      isTest: isTest,
    );
    if (block != null) throw CharacterCreationException(block);

    final at = now ?? DateTime.now();
    final characterId = const Uuid().v4();
    final starterSkill = CharacterSkill(
      id: const Uuid().v4(),
      characterId: characterId,
      skillId: characterClass.starterSkillId!,
      level: 1,
    );
    final starterWeapon =
        EquipmentService.starterWeaponFor(characterId, characterClass);
    final maxHealth = PlayerCombatStats(
      playerLevel: 1,
      characterClass: characterClass,
      equipments: [starterWeapon],
    ).maxHealth;

    // The parts first, the character row last: an interrupted create
    // leaves only unreachable rows, never a half-built character.
    await characterRepository.insertCharacterSkill(starterSkill);
    await equipmentRepository.insertEquipment(starterWeapon);
    await db.insert(CharacterStats.characterStatsTableName,
        CharacterStats(characterId: characterId).toMap());
    if (characterClass == CharacterClass.mage) {
      await db.insert(MageMotes.mageMotesTableName,
          MageMotes(characterId: characterId).toMap());
    }
    if (characterClass == CharacterClass.warrior) {
      await db.insert(
          WarriorRage.tableName, WarriorRage(characterId: characterId).toMap());
    }
    if (characterClass == CharacterClass.rogue) {
      await db.insert(
          RogueShadow.tableName, RogueShadow.full(characterId, at).toMap());
    }
    await characterRepository.insertCharacter(Character(
      id: characterId,
      name: name.trim(),
      characterClass: characterClass,
      level: 1,
      gold: 0,
      currentExp: 0,
      currentHealth: maxHealth,
      actionPoints: 0,
      activeSkillSlot1: starterSkill,
      equippedWeapon: starterWeapon,
      themeId: themeId,
    ));
    await db.update(
      Character.characterTableName,
      {
        Character.createdAtColumnName: at.millisecondsSinceEpoch,
        Character.lastPlayedAtColumnName: at.millisecondsSinceEpoch,
        // A test character is one from birth (vault: Account Page, "Test
        // characters"); nothing sets this later.
        if (isTest) Character.isTestColumnName: 1,
      },
      where: '${Character.idColumnName} = ?',
      whereArgs: [characterId],
    );
    return (await characterRepository.getCharacterById(characterId));
  }
}
