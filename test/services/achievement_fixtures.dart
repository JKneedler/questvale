import 'dart:convert';
import 'dart:io';

import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The shipped achievement, zone and skill data, and helpers, for the
// achievement tests.
final catalogue = AchievementData.listFromJson(
    jsonDecode(File('data/achievements.json').readAsStringSync()) as List);
final zones = GameData.fromJson(
  materialsJson:
      jsonDecode(File('data/materials.json').readAsStringSync()) as List,
  questZonesJson:
      jsonDecode(File('data/quest_zones.json').readAsStringSync()) as List,
).questZones;
final skills = [
  for (final s
      in jsonDecode(File('data/skills.json').readAsStringSync()) as List)
    SkillData.fromJson(s as Map<String, dynamic>),
];

AchievementData byId(String id) => catalogue.firstWhere((a) => a.id == id);

Future<void> addCharacter(Database db, String id,
    {CharacterClass characterClass = CharacterClass.mage,
    int level = 1,
    int totalCompleted = 0,
    int longestStreak = 0}) async {
  await db.insert(
      Character.characterTableName,
      Character(
        id: id,
        name: id,
        characterClass: characterClass,
        level: level,
        gold: 0,
        currentExp: 0,
        currentHealth: 10,
        actionPoints: 0,
      ).toMap());
  await db.insert('CharacterStats', {
    'characterId': id,
    'totalCompleted': totalCompleted,
    'longestStreakAchieved': longestStreak,
  });
}

List<String> ids(List<AchievementEarn> earns) =>
    [for (final e in earns) '${e.achievement.id} ${e.step}'];
