import 'dart:math';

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

  // An Elite is a normal enemy powered up when it spawns (vault: Quests/
  // Overview, "Elites"; decided 2026-12-28, C6): ×2.5 health, hits ×2 on a
  // ×2 timer (the same damage per hour, in bigger hits), ×2.5 exp and gold,
  // ×2 drop chances. It keeps its id, so its art and drop table are its own.
  static const double eliteHealthMultiplier = 2.5;
  static const double eliteHitMultiplier = 2;
  static const double eliteCooldownMultiplier = 2;
  static const double eliteRewardMultiplier = 2.5;
  static const double eliteDropChanceMultiplier = 2;

  EnemyData asElite() => EnemyData(
        id: id,
        name: name,
        rarity: rarity,
        enemyType: enemyType,
        experience: (experience * eliteRewardMultiplier).round(),
        health: (health * eliteHealthMultiplier).round(),
        minGold: (minGold * eliteRewardMultiplier).round(),
        maxGold: (maxGold * eliteRewardMultiplier).round(),
        spawnRate: spawnRate,
        armor: armor,
        resists: resists,
        role: role == EnemyRole.normal ? EnemyRole.elite : role,
        attacks: [
          for (final attack in attacks)
            attack.copyWith(
              damage: (attack.damage * eliteHitMultiplier).round(),
              cooldown: attack.cooldown * eliteCooldownMultiplier,
              effects: [
                for (final effect in attack.effects)
                  effect.scaled(eliteHitMultiplier),
              ],
            ),
        ],
        drops: [
          for (final drop in drops)
            EnemyDropData(
              kind: drop.kind,
              material: drop.material,
              quantityMin: drop.quantityMin,
              quantityMax: drop.quantityMax,
              dropChance: min(1.0, drop.dropChance * eliteDropChanceMultiplier),
            ),
        ],
      );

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
