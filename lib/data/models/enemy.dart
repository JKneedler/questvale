class Enemy {
  static const String enemyTableName = 'Enemies';

  static const String idColumnName = 'id';
  static const String enemyDataIdColumnName = 'enemyDataId';
  static const String encounterIdColumnName = 'encounterId';
  static const String currentHealthColumnName = 'currentHealth';
  static const String positionColumnName = 'position';
  static const String isEliteColumnName = 'isElite';
  static const String isSummonedColumnName = 'isSummoned';

  static const createTableSQL = '''
    CREATE TABLE $enemyTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $enemyDataIdColumnName VARCHAR NOT NULL,
      $encounterIdColumnName VARCHAR NOT NULL,
      $currentHealthColumnName INTEGER NOT NULL,
      $positionColumnName INTEGER NOT NULL,
      $isEliteColumnName INTEGER NOT NULL DEFAULT 0,
      $isSummonedColumnName INTEGER NOT NULL DEFAULT 0
    );
  ''';

  final String id;
  final String enemyDataId;
  final String encounterId;
  final int currentHealth;
  final int position;
  // Rolled as an Elite when it spawned (vault: Quests/Overview, "Elites"):
  // its EnemyData is scaled by EnemyData.asElite wherever it's looked up
  // (QuestZone.dataFor).
  final bool isElite;
  // Called into the fight by another enemy's summon (C6): it pays no exp,
  // gold or drops, so a summoner can't be farmed.
  final bool isSummoned;

  const Enemy(
      {required this.id,
      required this.enemyDataId,
      required this.encounterId,
      required this.currentHealth,
      required this.position,
      this.isElite = false,
      this.isSummoned = false});

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      enemyDataIdColumnName: enemyDataId,
      encounterIdColumnName: encounterId,
      currentHealthColumnName: currentHealth,
      positionColumnName: position,
      isEliteColumnName: isElite ? 1 : 0,
      isSummonedColumnName: isSummoned ? 1 : 0,
    };
  }

  @override
  String toString() {
    return 'Enemy(id: $id, enemyDataId: $enemyDataId, encounterId: $encounterId, currentHealth: $currentHealth, position: $position, isElite: $isElite, isSummoned: $isSummoned)';
  }

  Enemy copyWith({
    String? id,
    String? enemyDataId,
    String? encounterId,
    int? currentHealth,
    int? position,
    bool? isElite,
    bool? isSummoned,
  }) {
    return Enemy(
      id: id ?? this.id,
      enemyDataId: enemyDataId ?? this.enemyDataId,
      encounterId: encounterId ?? this.encounterId,
      currentHealth: currentHealth ?? this.currentHealth,
      position: position ?? this.position,
      isElite: isElite ?? this.isElite,
      isSummoned: isSummoned ?? this.isSummoned,
    );
  }
}
