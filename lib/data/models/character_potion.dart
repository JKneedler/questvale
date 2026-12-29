// A potion a character has brewed (C3, v42): its level, 1–5, and the
// loadout slot it's equipped in (0-based, or null when it isn't). One row
// per (character, potion); the potion itself is code (Potion.all), saved
// by id.
class CharacterPotion {
  static const tableName = 'CharacterPotions';
  static const characterIdColumnName = 'characterId';
  static const potionIdColumnName = 'potionId';
  static const levelColumnName = 'level';
  static const slotColumnName = 'slot';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $characterIdColumnName VARCHAR NOT NULL,
      $potionIdColumnName VARCHAR NOT NULL,
      $levelColumnName INTEGER NOT NULL,
      $slotColumnName INTEGER,
      PRIMARY KEY ($characterIdColumnName, $potionIdColumnName)
    )
  ''';

  final String characterId;
  final String potionId;
  final int level;
  final int? slot;

  const CharacterPotion({
    required this.characterId,
    required this.potionId,
    required this.level,
    this.slot,
  });

  factory CharacterPotion.fromMap(Map<String, Object?> map) => CharacterPotion(
        characterId: map[characterIdColumnName] as String,
        potionId: map[potionIdColumnName] as String,
        level: map[levelColumnName] as int,
        slot: map[slotColumnName] as int?,
      );

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        potionIdColumnName: potionId,
        levelColumnName: level,
        slotColumnName: slot,
      };
}
