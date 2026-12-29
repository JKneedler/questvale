import 'package:questvale/data/models/potion.dart';

// A misc potion drunk in a quest (C3, v43): one row per (quest, potion),
// so each equipped potion is drunk at most once per quest and is ready
// again in the next one (a new quest has no rows). [level] is the level
// it was drunk at; [fightsLeft] counts down as each fight is won (the
// fight it's drunk in counts as the first; 0 = the buff is over, or a
// pure cleanse); [shieldLeft] is what's left of Brine Elixir's Shield,
// granted again at the start of each of its fights.
class QuestPotion {
  static const tableName = 'QuestPotions';
  static const questIdColumnName = 'questId';
  static const characterIdColumnName = 'characterId';
  static const potionIdColumnName = 'potionId';
  static const levelColumnName = 'level';
  static const fightsLeftColumnName = 'fightsLeft';
  static const shieldLeftColumnName = 'shieldLeft';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $questIdColumnName VARCHAR NOT NULL,
      $characterIdColumnName VARCHAR NOT NULL,
      $potionIdColumnName VARCHAR NOT NULL,
      $levelColumnName INTEGER NOT NULL,
      $fightsLeftColumnName INTEGER NOT NULL DEFAULT 0,
      $shieldLeftColumnName INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY ($questIdColumnName, $potionIdColumnName)
    )
  ''';

  final String questId;
  final String characterId;
  final String potionId;
  final int level;
  final int fightsLeft;
  final int shieldLeft;

  const QuestPotion({
    required this.questId,
    required this.characterId,
    required this.potionId,
    required this.level,
    this.fightsLeft = 0,
    this.shieldLeft = 0,
  });

  Potion? get potion => Potion.byId(potionId);

  bool get isActive => fightsLeft > 0;

  QuestPotion copyWith({int? fightsLeft, int? shieldLeft}) => QuestPotion(
        questId: questId,
        characterId: characterId,
        potionId: potionId,
        level: level,
        fightsLeft: fightsLeft ?? this.fightsLeft,
        shieldLeft: shieldLeft ?? this.shieldLeft,
      );

  factory QuestPotion.fromMap(Map<String, Object?> map) => QuestPotion(
        questId: map[questIdColumnName] as String,
        characterId: map[characterIdColumnName] as String,
        potionId: map[potionIdColumnName] as String,
        level: map[levelColumnName] as int,
        fightsLeft: map[fightsLeftColumnName] as int? ?? 0,
        shieldLeft: map[shieldLeftColumnName] as int? ?? 0,
      );

  Map<String, Object?> toMap() => {
        questIdColumnName: questId,
        characterIdColumnName: characterId,
        potionIdColumnName: potionId,
        levelColumnName: level,
        fightsLeftColumnName: fightsLeft,
        shieldLeftColumnName: shieldLeft,
      };
}

// What the player's running potion buffs add, summed (vault: Potions,
// "What a potion can do"): each line joins its usual pool under its usual
// cap; a potion never moves a cap.
class PotionBonuses {
  final double damage;
  final double damageReduction;
  final double fireResist;
  final double iceResist;
  final double poisonResist;
  final double tenacity;
  final double statusDuration;

  const PotionBonuses({
    this.damage = 0,
    this.damageReduction = 0,
    this.fireResist = 0,
    this.iceResist = 0,
    this.poisonResist = 0,
    this.tenacity = 0,
    this.statusDuration = 0,
  });

  static const none = PotionBonuses();

  bool get isEmpty =>
      damage == 0 &&
      damageReduction == 0 &&
      fireResist == 0 &&
      iceResist == 0 &&
      poisonResist == 0 &&
      tenacity == 0 &&
      statusDuration == 0;

  // Only the running ones count.
  factory PotionBonuses.of(Iterable<QuestPotion> drunk) {
    var damage = 0.0, reduction = 0.0, fire = 0.0, ice = 0.0, poison = 0.0;
    var tenacity = 0.0, duration = 0.0;
    for (final row in drunk) {
      final potion = row.potion;
      if (!row.isActive || potion == null) continue;
      for (final effect in potion.effects) {
        final value = effect.valueAt(row.level);
        switch (effect.kind) {
          case PotionEffectKind.damage:
            damage += value;
            break;
          case PotionEffectKind.damageReduction:
            reduction += value;
            break;
          case PotionEffectKind.fireResist:
            fire += value;
            break;
          case PotionEffectKind.iceResist:
            ice += value;
            break;
          case PotionEffectKind.poisonResist:
            poison += value;
            break;
          case PotionEffectKind.allResist:
            fire += value;
            ice += value;
            poison += value;
            break;
          case PotionEffectKind.tenacity:
            tenacity += value;
            break;
          case PotionEffectKind.statusDuration:
            duration += value;
            break;
          case PotionEffectKind.shield:
            break;
        }
      }
    }
    return PotionBonuses(
        damage: damage,
        damageReduction: reduction,
        fireResist: fire,
        iceResist: ice,
        poisonResist: poison,
        tenacity: tenacity,
        statusDuration: duration);
  }
}
