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

  const EnemyAttackData({
    required this.name,
    required this.damage,
    required this.damageType,
    required this.cooldown,
    required this.weight,
    this.isUltimate = false,
  });

  @override
  String toString() {
    return 'EnemyAttackData(name: $name, damage: $damage, damageType: $damageType, cooldown: $cooldown, weight: $weight, isUltimate: $isUltimate)';
  }

  EnemyAttackData copyWith({
    String? name,
    int? damage,
    DamageType? damageType,
    double? cooldown,
    double? weight,
    bool? isUltimate,
  }) {
    return EnemyAttackData(
      name: name ?? this.name,
      damage: damage ?? this.damage,
      damageType: damageType ?? this.damageType,
      cooldown: cooldown ?? this.cooldown,
      weight: weight ?? this.weight,
      isUltimate: isUltimate ?? this.isUltimate,
    );
  }
}
