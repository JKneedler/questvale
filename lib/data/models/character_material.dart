/// The materials inventory: one row per character and material, holding
/// how many they have. Materials stack by id, so a new drop adds to the
/// row rather than making a new one (vault: 05_Development/Architecture/
/// App Structure, "Materials inventory").
class CharacterMaterial {
  static const tableName = 'CharacterMaterials';

  static const characterIdColumnName = 'characterId';
  static const materialIdColumnName = 'materialId';
  static const quantityColumnName = 'quantity';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName (
      $characterIdColumnName VARCHAR NOT NULL,
      $materialIdColumnName VARCHAR NOT NULL,
      $quantityColumnName INTEGER NOT NULL,
      PRIMARY KEY ($characterIdColumnName, $materialIdColumnName)
    );
  ''';
}

/// The materials one encounter reward gave, so the rewards panel, the bag
/// and the quest summary can show them. The inventory itself is
/// CharacterMaterials; these rows go when the quest is cleared away.
class EncounterRewardMaterial {
  static const tableName = 'EncounterRewardMaterials';

  static const idColumnName = 'id';
  static const encounterRewardIdColumnName = 'encounterRewardId';
  static const questIdColumnName = 'questId';
  static const materialIdColumnName = 'materialId';
  static const quantityColumnName = 'quantity';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $encounterRewardIdColumnName VARCHAR NOT NULL,
      $questIdColumnName VARCHAR NOT NULL,
      $materialIdColumnName VARCHAR NOT NULL,
      $quantityColumnName INTEGER NOT NULL
    );
  ''';
}
