import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/helpers/shared_enums.dart';

enum EncounterType {
  genericCombat,
  miniBoss,
  finalBoss,
  playerAmbush,
  enemyAmbush,
  chest,
  shrine,
  campfire,
  // Appended (C4): enum indexes are saved.
  strandedMerchant;

  // What the quest's progress chip calls the room ("Fight 2 / 7"). An
  // ambush names itself there: "First strike" (yours) or "Ambushed".
  String get label {
    switch (this) {
      case genericCombat:
        return 'Fight';
      case playerAmbush:
        return 'First strike';
      case enemyAmbush:
        return 'Ambushed';
      case miniBoss:
        return 'Mini-boss';
      case finalBoss:
        return 'Boss';
      case chest:
        return 'Chest';
      case shrine:
        return 'Shrine';
      case campfire:
        return 'Campfire';
      case strandedMerchant:
        return 'Merchant';
    }
  }

  bool get isBossEncounter => this == miniBoss || this == finalBoss;

  bool isCombatEncounter() {
    return [
      genericCombat,
      miniBoss,
      finalBoss,
      playerAmbush,
      enemyAmbush,
    ].contains(this);
  }

  bool isChestEncounter() {
    return this == chest;
  }

  bool isShrineEncounter() {
    return this == shrine;
  }

  bool isCampfireEncounter() {
    return this == campfire;
  }

  bool isMerchantEncounter() {
    return this == strandedMerchant;
  }

  // A room that pays nothing and holds no enemies: a Shrine, a Campfire or
  // a Stranded Merchant.
  bool get isRestRoom =>
      this == shrine || this == campfire || this == strandedMerchant;

  List<EncounterType> getCombatTypes() {
    return [
      genericCombat,
      miniBoss,
      finalBoss,
      playerAmbush,
      enemyAmbush,
    ];
  }

  List<EncounterType> getSpecialEncounterTypes() {
    return [chest, shrine, campfire, strandedMerchant];
  }
}

class Encounter {
  static const String encounterTableName = 'Encounters';

  static const String idColumnName = 'id';
  static const String encounterTypeColumnName = 'encounterType';
  static const String questIdColumnName = 'questId';
  static const String createdAtColumnName = 'createdAt';
  static const String completedAtColumnName = 'completedAt';
  static const String chestRarityColumnName = 'chestRarity';
  // A Stranded Merchant's picks already bought, as bits (C4, v45). Kept
  // out of the model and toMap: written only by ShopService, so saving an
  // encounter read earlier can't undo a purchase.
  static const String merchantBoughtColumnName = 'merchantBought';

  static const String createTableSQL = '''
    CREATE TABLE $encounterTableName (
      $idColumnName VARCHAR PRIMARY KEY,
      $encounterTypeColumnName INTEGER NOT NULL,
      $questIdColumnName VARCHAR NOT NULL,
      $createdAtColumnName INTEGER NOT NULL,
      $completedAtColumnName INTEGER,
      $chestRarityColumnName INTEGER,
      $merchantBoughtColumnName INTEGER NOT NULL DEFAULT 0
    );
  ''';

  final String id;
  final EncounterType encounterType;
  final String questId;
  final List<Enemy> enemies;
  final DateTime createdAt;
  final DateTime? completedAt;
  final Rarity? chestRarity;

  const Encounter({
    required this.id,
    required this.encounterType,
    required this.questId,
    this.enemies = const [],
    required this.createdAt,
    this.completedAt,
    this.chestRarity,
  });

  Map<String, Object?> toMap() {
    return {
      idColumnName: id,
      encounterTypeColumnName: encounterType.index,
      questIdColumnName: questId,
      createdAtColumnName: createdAt.millisecondsSinceEpoch,
      completedAtColumnName: completedAt?.millisecondsSinceEpoch,
      chestRarityColumnName: chestRarity?.index,
    };
  }

  @override
  String toString() {
    return 'Encounter(id: $id, encounterType: $encounterType, chestRarity: $chestRarity, questId: $questId, enemies: $enemies, createdAt: $createdAt, completedAt: $completedAt)';
  }

  Encounter copyWith({
    String? id,
    EncounterType? encounterType,
    String? questId,
    List<Enemy>? enemies,
    DateTime? createdAt,
    DateTime? completedAt,
    Rarity? chestRarity,
  }) {
    return Encounter(
      id: id ?? this.id,
      encounterType: encounterType ?? this.encounterType,
      questId: questId ?? this.questId,
      enemies: enemies ?? this.enemies,
      createdAt: createdAt ?? this.createdAt,
      completedAt: completedAt ?? this.completedAt,
      chestRarity: chestRarity ?? this.chestRarity,
    );
  }
}
