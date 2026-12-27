import 'package:equatable/equatable.dart';

class CharacterSkill extends Equatable {
  static const characterSkillTableName = 'CharacterSkill';

  static const idColumnName = 'id';
  static const characterIdColumnName = 'characterId';
  static const skillIdColumnName = 'skillId';
  static const levelColumnName = 'level';
  // Mastery (vault: Skills Overview → Mastery, cross-class): AP spent
  // casting this skill, from its first cast, and Mastery Tokens spent on
  // it (0–3; tokens come from Achievements, not built yet). Added in v25.
  static const masteryApColumnName = 'masteryAp';
  static const masteryTokensColumnName = 'masteryTokens';

  static const createTableSQL = '''
    CREATE TABLE $characterSkillTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $characterIdColumnName VARCHAR NOT NULL,
      $skillIdColumnName VARCHAR NOT NULL,
      $levelColumnName INTEGER NOT NULL,
      $masteryApColumnName INTEGER NOT NULL DEFAULT 0,
      $masteryTokensColumnName INTEGER NOT NULL DEFAULT 0
    );
  ''';

  final String id;
  final String characterId;
  final String skillId;
  final int level;
  final int masteryAp;
  final int masteryTokens;

  const CharacterSkill({
    required this.id,
    required this.characterId,
    required this.skillId,
    required this.level,
    this.masteryAp = 0,
    this.masteryTokens = 0,
  });

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      characterIdColumnName: characterId,
      skillIdColumnName: skillId,
      levelColumnName: level,
      masteryApColumnName: masteryAp,
      masteryTokensColumnName: masteryTokens,
    };
  }

  @override
  List<Object?> get props =>
      [id, characterId, skillId, level, masteryAp, masteryTokens];

  @override
  String toString() {
    return 'CharacterSkill(id: $id, characterId: $characterId, skillId: $skillId, level: $level, masteryAp: $masteryAp, masteryTokens: $masteryTokens)';
  }

  CharacterSkill copyWith({
    String? characterId,
    String? skillId,
    int? level,
    int? masteryAp,
    int? masteryTokens,
  }) {
    return CharacterSkill(
      id: id,
      characterId: characterId ?? this.characterId,
      skillId: skillId ?? this.skillId,
      level: level ?? this.level,
      masteryAp: masteryAp ?? this.masteryAp,
      masteryTokens: masteryTokens ?? this.masteryTokens,
    );
  }
}
