import 'package:equatable/equatable.dart';

// How a quest ended, for the summary page's title. Fleeing and dying both
// end on the summary with every reward already earned kept (vault:
// Quests/Overview, "Failure & Death"); only the wording differs.
enum QuestEndReason { completed, fled, defeated }

class Quest extends Equatable {
  static const questTableName = 'Quests';

  static const idColumnName = 'id';
  static const characterIdColumnName = 'characterId';
  static const zoneColumnName = 'zone';
  static const numFloorsColumnName = 'numFloors';
  static const numEncountersCurFloorColumnName = 'numEncountersCurFloor';
  static const curFloorColumnName = 'curFloor';
  static const curEncounterNumColumnName = 'curEncounterNum';
  static const createdAtColumnName = 'createdAt';
  static const completedAtColumnName = 'completedAt';
  static const endReasonColumnName = 'endReason';
  static const shrineFloorColumnName = 'shrineFloor';
  static const campfireFloorColumnName = 'campfireFloor';
  static const merchantFloorColumnName = 'merchantFloor';
  // Health Flask charges this quest has used (C3, v41). Kept out of the
  // model and toMap: written only through PotionRepository, so saving a
  // quest object that was read earlier can't refill the flask.
  static const flaskChargesUsedColumnName = 'flaskChargesUsed';

  static const createTableSQL = '''
    CREATE TABLE ${Quest.questTableName}(
      ${Quest.idColumnName} VARCHAR PRIMARY KEY,
      ${Quest.characterIdColumnName} VARCHAR NOT NULL,
      ${Quest.zoneColumnName} VARCHAR NOT NULL,
      ${Quest.numFloorsColumnName} INTEGER NOT NULL,
      ${Quest.numEncountersCurFloorColumnName} INTEGER NOT NULL,
      ${Quest.curFloorColumnName} INTEGER NOT NULL,
      ${Quest.curEncounterNumColumnName} INTEGER NOT NULL,
      ${Quest.createdAtColumnName} INTEGER NOT NULL,
      ${Quest.completedAtColumnName} INTEGER,
      ${Quest.endReasonColumnName} INTEGER,
      ${Quest.shrineFloorColumnName} INTEGER,
      ${Quest.campfireFloorColumnName} INTEGER,
      ${Quest.merchantFloorColumnName} INTEGER,
      ${Quest.flaskChargesUsedColumnName} INTEGER NOT NULL DEFAULT 0
    );
  ''';

  final String id;
  final String zoneId;
  final String characterId;
  final int numFloors;
  final int numEncountersCurFloor;
  final int curFloor;
  final int curEncounterNum;
  final DateTime createdAt;
  final DateTime? completedAt;
  // Set together with completedAt. Null on a quest still running (and on
  // rows from before this column, which read as completed).
  final QuestEndReason? endReason;
  // The floor the quest's last Shrine / Campfire / Stranded Merchant was
  // on, or null: at most one of each per floor (vault: Quests/Overview,
  // "Room odds").
  final int? shrineFloor;
  final int? campfireFloor;
  final int? merchantFloor;

  const Quest({
    required this.id,
    required this.zoneId,
    required this.characterId,
    required this.numFloors,
    required this.numEncountersCurFloor,
    required this.curFloor,
    required this.curEncounterNum,
    required this.createdAt,
    this.completedAt,
    this.endReason,
    this.shrineFloor,
    this.campfireFloor,
    this.merchantFloor,
  });

  Map<String, Object?> toMap() {
    return {
      Quest.idColumnName: id,
      Quest.zoneColumnName: zoneId,
      Quest.characterIdColumnName: characterId,
      Quest.numFloorsColumnName: numFloors,
      Quest.numEncountersCurFloorColumnName: numEncountersCurFloor,
      Quest.curFloorColumnName: curFloor,
      Quest.curEncounterNumColumnName: curEncounterNum,
      Quest.createdAtColumnName: createdAt.millisecondsSinceEpoch,
      Quest.completedAtColumnName: completedAt?.millisecondsSinceEpoch,
      Quest.endReasonColumnName: endReason?.index,
      Quest.shrineFloorColumnName: shrineFloor,
      Quest.campfireFloorColumnName: campfireFloor,
      Quest.merchantFloorColumnName: merchantFloor,
    };
  }

  @override
  String toString() {
    return 'Quest(id: $id, zoneId: $zoneId, characterId: $characterId, numFloors: $numFloors, numEncountersCurFloor: $numEncountersCurFloor, curFloor: $curFloor, curEncounterNum: $curEncounterNum, createdAt: $createdAt, completedAt: $completedAt, endReason: $endReason, shrineFloor: $shrineFloor, campfireFloor: $campfireFloor, merchantFloor: $merchantFloor)';
  }

  Quest copyWith({
    String? zoneId,
    String? characterId,
    int? numFloors,
    int? numEncountersCurFloor,
    int? curFloor,
    int? curEncounterNum,
    DateTime? createdAt,
    DateTime? completedAt,
    QuestEndReason? endReason,
    int? shrineFloor,
    int? campfireFloor,
    int? merchantFloor,
  }) {
    return Quest(
      id: id,
      zoneId: zoneId ?? this.zoneId,
      characterId: characterId ?? this.characterId,
      numFloors: numFloors ?? this.numFloors,
      numEncountersCurFloor:
          numEncountersCurFloor ?? this.numEncountersCurFloor,
      curFloor: curFloor ?? this.curFloor,
      curEncounterNum: curEncounterNum ?? this.curEncounterNum,
      createdAt: createdAt ?? this.createdAt,
      completedAt: completedAt ?? this.completedAt,
      endReason: endReason ?? this.endReason,
      shrineFloor: shrineFloor ?? this.shrineFloor,
      campfireFloor: campfireFloor ?? this.campfireFloor,
      merchantFloor: merchantFloor ?? this.merchantFloor,
    );
  }

  @override
  List<Object?> get props => [
        id,
        zoneId,
        characterId,
        numFloors,
        numEncountersCurFloor,
        curFloor,
        curEncounterNum,
        createdAt,
        completedAt,
        endReason,
        shrineFloor,
        campfireFloor,
        merchantFloor,
      ];
}
