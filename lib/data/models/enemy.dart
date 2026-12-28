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

// The enemies a fight shows, one per battlefield place, in place order:
// the living enemy there, or else the one that fell there last (a summon
// takes a fallen enemy's place, vault: Combat Overview, "Attack effects").
// The fallen it replaced stay in the encounter, so their rewards still pay.
List<Enemy> battlefieldEnemies(Iterable<Enemy> enemies) {
  final byPosition = <int, Enemy>{};
  for (final enemy in enemies) {
    final shown = byPosition[enemy.position];
    if (shown == null ||
        (enemy.currentHealth > 0 && shown.currentHealth <= 0) ||
        (shown.currentHealth <= 0 && enemy.isSummoned && !shown.isSummoned)) {
      byPosition[enemy.position] = enemy;
    }
  }
  final positions = byPosition.keys.toList()..sort();
  return [for (final p in positions) byPosition[p]!];
}
