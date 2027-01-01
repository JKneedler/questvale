// Achievement rows (C13, v47; vault: Achievements/Overview). Both are per
// character and part of its sync unit (CharacterUnit.tables).

// One per-character counter: events counted (quests cleared, enemies
// defeated), bests (biggest hit) and flags (a zone's boss killed, an enemy
// type defeated), each under its own key. Keys are free text so a new
// badge is mostly a catalogue entry plus a hook, with no migration.
class AchievementCounter {
  static const tableName = 'AchievementCounters';
  static const characterIdColumnName = 'characterId';
  static const keyColumnName = 'key';
  static const valueColumnName = 'value';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $characterIdColumnName VARCHAR NOT NULL,
      $keyColumnName VARCHAR NOT NULL,
      $valueColumnName INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY ($characterIdColumnName, $keyColumnName)
    )
  ''';
}

// How far a character has climbed one ladder. No row means no step yet.
// - [stepReached]: steps earned (1 = step I).
// - [announcedStep]: the last step shown as a toast or token sheet; earns
//   above it wait in the queue until the quest screen settles.
// - [seenStep]: the last step seen on the Achievements page; above it the
//   card shows a "New" dot.
class AchievementProgress {
  static const tableName = 'AchievementProgress';
  static const characterIdColumnName = 'characterId';
  static const achievementIdColumnName = 'achievementId';
  static const stepReachedColumnName = 'stepReached';
  static const earnedAtColumnName = 'earnedAt';
  static const announcedStepColumnName = 'announcedStep';
  static const seenStepColumnName = 'seenStep';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $characterIdColumnName VARCHAR NOT NULL,
      $achievementIdColumnName VARCHAR NOT NULL,
      $stepReachedColumnName INTEGER NOT NULL DEFAULT 0,
      $earnedAtColumnName INTEGER,
      $announcedStepColumnName INTEGER NOT NULL DEFAULT 0,
      $seenStepColumnName INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY ($characterIdColumnName, $achievementIdColumnName)
    )
  ''';

  final String characterId;
  final String achievementId;
  final int stepReached;
  final DateTime? earnedAt;
  final int announcedStep;
  final int seenStep;

  const AchievementProgress({
    required this.characterId,
    required this.achievementId,
    this.stepReached = 0,
    this.earnedAt,
    this.announcedStep = 0,
    this.seenStep = 0,
  });

  bool get isNew => stepReached > seenStep;

  factory AchievementProgress.fromMap(Map<String, Object?> map) {
    final earnedAt = map[earnedAtColumnName] as int?;
    return AchievementProgress(
      characterId: map[characterIdColumnName] as String,
      achievementId: map[achievementIdColumnName] as String,
      stepReached: map[stepReachedColumnName] as int,
      earnedAt: earnedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(earnedAt),
      announcedStep: map[announcedStepColumnName] as int,
      seenStep: map[seenStepColumnName] as int,
    );
  }

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        achievementIdColumnName: achievementId,
        stepReachedColumnName: stepReached,
        earnedAtColumnName: earnedAt?.millisecondsSinceEpoch,
        announcedStepColumnName: announcedStep,
        seenStepColumnName: seenStep,
      };

  AchievementProgress copyWith({
    int? stepReached,
    DateTime? earnedAt,
    int? announcedStep,
    int? seenStep,
  }) =>
      AchievementProgress(
        characterId: characterId,
        achievementId: achievementId,
        stepReached: stepReached ?? this.stepReached,
        earnedAt: earnedAt ?? this.earnedAt,
        announcedStep: announcedStep ?? this.announcedStep,
        seenStep: seenStep ?? this.seenStep,
      );
}
