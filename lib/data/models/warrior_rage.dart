import 'package:equatable/equatable.dart';

// The Warrior's resource (vault: Warrior skill tree, "Core Resource: Rage"):
// a 0–100 bar that fills when enemies hit the Warrior and is spent by
// skills. Its own table keyed by characterId, like MageMotes (vault: App
// Structure, class resources get their own table).
class WarriorRage extends Equatable {
  static const tableName = 'WarriorRage';

  static const characterIdColumnName = 'characterId';
  static const rageColumnName = 'rage';

  static const createTableSQL = '''
    CREATE TABLE $tableName(
      $characterIdColumnName VARCHAR PRIMARY KEY,
      $rageColumnName INTEGER NOT NULL DEFAULT 0
    );
  ''';

  // Fixed at every tier (vault: Rage → Cap). Rare Artifacts may raise it by
  // at most +20 later.
  static const cap = 100;

  final String characterId;
  final int rage;

  const WarriorRage({required this.characterId, this.rage = 0});

  WarriorRage copyWith({int? rage}) =>
      WarriorRage(characterId: characterId, rage: rage ?? this.rage);

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        rageColumnName: rage,
      };

  @override
  List<Object?> get props => [characterId, rage];

  @override
  String toString() => 'WarriorRage(characterId: $characterId, rage: $rage)';
}
