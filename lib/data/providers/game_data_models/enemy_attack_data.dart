import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';
import 'package:questvale/helpers/shared_enums.dart';

class EnemyAttackData {
  final String name;
  final int damage;
  final DamageType damageType;
  final double cooldown;
  final double weight;
  // A boss's Ultimate (vault: Combat Overview, Enemy Vocabulary): unique per
  // boss, telegraphed rather than rolled, so it always gets an attack
  // warning. Read from an optional "ultimate": true in the zone data.
  final bool isUltimate;
  // Move choice (vault: Combat Overview, "Move choice"): after this attack
  // is used, it can't be picked again for this many of the enemy's
  // attacks. 0 = no limit. Read from an optional "gap".
  final int gap;
  // What it does besides the hit (EnemyAttackEffect). Read from an
  // optional "effects" list.
  final List<EnemyAttackEffect> effects;

  const EnemyAttackData({
    required this.name,
    required this.damage,
    required this.damageType,
    required this.cooldown,
    required this.weight,
    this.isUltimate = false,
    this.gap = 0,
    this.effects = const [],
  });

  @override
  String toString() {
    return 'EnemyAttackData(name: $name, damage: $damage, damageType: $damageType, cooldown: $cooldown, weight: $weight, isUltimate: $isUltimate, gap: $gap, effects: ${effects.length})';
  }

  EnemyAttackData copyWith({
    String? name,
    int? damage,
    DamageType? damageType,
    double? cooldown,
    double? weight,
    bool? isUltimate,
    int? gap,
    List<EnemyAttackEffect>? effects,
  }) {
    return EnemyAttackData(
      name: name ?? this.name,
      damage: damage ?? this.damage,
      damageType: damageType ?? this.damageType,
      cooldown: cooldown ?? this.cooldown,
      weight: weight ?? this.weight,
      isUltimate: isUltimate ?? this.isUltimate,
      gap: gap ?? this.gap,
      effects: effects ?? this.effects,
    );
  }
}
