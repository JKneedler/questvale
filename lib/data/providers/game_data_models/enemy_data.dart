import 'dart:math';

import 'package:questvale/data/providers/game_data_models/enemy_attack_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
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
  // Appended by C8 for B11's zones (stored by index: only append).
  aberration,
  construct,
  dragon,
  giant,
}

// An enemy's role in its zone (vault: Combat Overview, Attack Cadence and
// Enemy Vocabulary). Read from an optional "role" in the zone data;
// every enemy today is a normal one. Elite & Boss Damage % and boss
// Ultimates key off it.
enum EnemyRole {
  normal,
  elite,
  miniBoss,
  boss,
  // A final boss's companion (B11): designed for its boss, there from the
  // room's start, inside the room's health budget; pays nothing.
  companion;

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
      case EnemyRole.companion:
        return 'Companion';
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
  // A final boss's companions, by zone enemy id, there from the room's
  // start (up to 2; B11).
  final List<String> companions;
  // A final boss's breaks, highest first (EnemyBreak).
  final List<EnemyBreak> breaks;
  // A mini-boss's return specials, in order (vault: Quests/Overview,
  // "Mini-Boss"): the nth return adds the first n to its moves.
  final List<EnemyAttackData> returns;
  // Its nth return's opening move, if that return fixes one ("returns
  // open with Ride Down"), by the return's index; read from a return
  // attack's "opens": true.
  final Set<int> returnOpeners;
  // An old placeholder kept only so a saved quest that holds it still
  // loads: never spawned, never shown, never counted in a budget.
  final bool retired;
  // A boss's signature trait, for the enemy sheet (its rule is code in
  // BossTraits).
  final String? traitId;
  final String? traitName;
  final String? traitDescription;
  // The zone enemy that takes its place when it dies and pays the rest of
  // its rewards (the Hollow Echo's fragment; B11).
  final String? splitsInto;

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
    this.companions = const [],
    this.breaks = const [],
    this.returns = const [],
    this.returnOpeners = const {},
    this.retired = false,
    this.traitId,
    this.traitName,
    this.traitDescription,
    this.splitsInto,
  });

  // This mini-boss on its [returnCount]th return: its first [returnCount]
  // return specials join its moves.
  EnemyData withReturns(int returnCount) {
    final n = returnCount.clamp(0, returns.length);
    if (n == 0) return this;
    return copyWith(attacks: [...attacks, ...returns.take(n)]);
  }

  // The move it opens a fight with, if its current return fixes one.
  String? openingMoveFor(int returnCount) {
    final n = returnCount.clamp(0, returns.length);
    if (n == 0 || !returnOpeners.contains(n - 1)) return null;
    return returns[n - 1].name;
  }

  EnemyData copyWith({
    int? health,
    int? armor,
    Map<DamageType, double>? resists,
    List<EnemyAttackData>? attacks,
  }) =>
      EnemyData(
        id: id,
        name: name,
        rarity: rarity,
        enemyType: enemyType,
        experience: experience,
        health: health ?? this.health,
        minGold: minGold,
        maxGold: maxGold,
        spawnRate: spawnRate,
        armor: armor ?? this.armor,
        resists: resists ?? this.resists,
        role: role,
        attacks: attacks ?? this.attacks,
        drops: drops,
        companions: companions,
        breaks: breaks,
        returns: returns,
        returnOpeners: returnOpeners,
        retired: retired,
        traitId: traitId,
        traitName: traitName,
        traitDescription: traitDescription,
        splitsInto: splitsInto,
      );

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
        // Its trait and split stay its own (the Prism Sentinel's reflection,
        // the Hollow Echo's split).
        traitId: traitId,
        traitName: traitName,
        traitDescription: traitDescription,
        splitsInto: splitsInto,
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
