import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:questvale/data/models/rune.dart';

class EncounterReward {
  static const encounterRewardTableName = 'EncounterRewards';

  static const idColumnName = 'id';
  static const encounterIdColumnName = 'encounterId';
  static const questIdColumnName = 'questId';
  static const xpColumnName = 'xp';
  static const goldColumnName = 'gold';

  static const createTableSQL = '''
    CREATE TABLE $encounterRewardTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $encounterIdColumnName VARCHAR NOT NULL,
      $questIdColumnName VARCHAR NOT NULL,
      $xpColumnName INTEGER NOT NULL,
      $goldColumnName INTEGER NOT NULL
    );
  ''';

  final String id;
  final String encounterId;
  final String questId;
  final int xp;
  final int gold;
  final List<Equipment> equipmentRewards;
  final List<MaterialAmount> materialRewards;
  // Runes it paid (C5), saved in the Runes table with this reward's id.
  final List<Rune> runeRewards;

  // The completion bonus is stored as a reward like any encounter's, under
  // this made-up encounter id, so the bag and the summary add it in with
  // everything else and can still pick it out.
  static String completionEncounterId(String questId) => '$questId:completion';

  bool get isCompletionBonus => encounterId == completionEncounterId(questId);

  const EncounterReward({
    required this.id,
    required this.encounterId,
    required this.questId,
    required this.xp,
    required this.gold,
    required this.equipmentRewards,
    this.materialRewards = const [],
    this.runeRewards = const [],
  });

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      encounterIdColumnName: encounterId,
      questIdColumnName: questId,
      xpColumnName: xp,
      goldColumnName: gold,
    };
  }

  @override
  String toString() {
    return 'EncounterReward(id: $id, encounterId: $encounterId, questId: $questId, xp: $xp, gold: $gold, equipmentRewards: $equipmentRewards, materialRewards: $materialRewards)';
  }

  EncounterReward copyWith({
    String? id,
    String? encounterId,
    String? questId,
    int? xp,
    int? gold,
    List<Equipment>? equipmentRewards,
    List<MaterialAmount>? materialRewards,
    List<Rune>? runeRewards,
  }) {
    return EncounterReward(
      id: id ?? this.id,
      encounterId: encounterId ?? this.encounterId,
      questId: questId ?? this.questId,
      xp: xp ?? this.xp,
      gold: gold ?? this.gold,
      equipmentRewards: equipmentRewards ?? this.equipmentRewards,
      materialRewards: materialRewards ?? this.materialRewards,
      runeRewards: runeRewards ?? this.runeRewards,
    );
  }
}
