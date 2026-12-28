import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/helpers/shared_enums.dart';

enum EnemyType {
  humanoid,
  monster,
  undead,
  demon,
  celestial,
  beast,
  spirit,
  elemental,
  mechanical,
  plant,
}

// An enemy's role in its zone (vault: Combat Overview, Attack Cadence and
// Enemy Vocabulary). Read from an optional "role" in the zone data;
// every enemy today is a normal one. Elite & Boss Damage % and boss
// Ultimates key off it.
enum EnemyRole {
  normal,
  elite,
  miniBoss,
  boss;

  bool get isEliteOrBoss => this != EnemyRole.normal;

  bool get isBoss => this == EnemyRole.miniBoss || this == EnemyRole.boss;

  // How the Quest Board and enemy sheets name the role; null for a normal
  // enemy.
  String? get label {
    switch (this) {
      case EnemyRole.normal:
        return null;
      case EnemyRole.elite:
        return 'Elite';
      case EnemyRole.miniBoss:
        return 'Mini-boss';
      case EnemyRole.boss:
        return 'Boss';
    }
  }
}

class EnemyData {
  final String id;
  final String name;
  final Rarity rarity;
  final EnemyType enemyType;
  final int experience;
  final int health;
  final int minGold;
  final int maxGold;
  final double spawnRate;
  // Reduces Physical damage only (vault: Combat Formulas, Armor). Rare on
  // enemies; most have 0.
  final int armor;
  // Resist % per element: −0.5 weak, 0.5 resistant, 1.0 immune. Elements
  // not listed are 0. Replaces the old immunity/resistance/weakness lists.
  final Map<DamageType, double> resists;
  final EnemyRole role;
  final List<EnemyAttackData> attacks;
  final List<EnemyDropData> drops;

  const EnemyData({
    required this.id,
    required this.name,
    required this.rarity,
    required this.enemyType,
    required this.experience,
    required this.health,
    required this.minGold,
    required this.maxGold,
    required this.spawnRate,
    this.armor = 0,
    this.resists = const {},
    this.role = EnemyRole.normal,
    required this.attacks,
    required this.drops,
  });

  // This enemy's resist % to [damageType], clamped to the enemy range
  // (−100%..100%). Physical uses Armor instead, so it's 0.
  double resistFor(DamageType damageType) {
    if (damageType == DamageType.physical) return 0;
    return (resists[damageType] ?? 0).clamp(-1.0, 1.0).toDouble();
  }

  @override
  String toString() {
    return 'EnemyData(id: $id, name: $name, rarity: $rarity, enemyType: $enemyType, experience: $experience, health: $health, minGold: $minGold, maxGold: $maxGold, spawnRate: $spawnRate, armor: $armor, resists: $resists, role: $role, attacks: $attacks, drops: $drops)';
  }
}
