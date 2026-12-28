import 'package:questvale/data/providers/game_data_models/enemy_attack_effect.dart';

// A final boss's break (vault: Combat Overview, Enemy Vocabulary, "Kit
// shape"; B11): crossing [at] of its max health fires a move at once,
// outside its attack timer. The nameplate shows it in advance ("At 50%:
// Mud Wallow"). Never the Ultimate. Read from a boss's optional "breaks"
// list in zone data.
class EnemyBreak {
  // The health share it fires at, e.g. 0.5.
  final double at;
  final String name;
  // One plain line for the enemy sheet ("Heals itself 8 and shakes off
  // one of your statuses").
  final String description;
  // Its effects. Unlike an attack's, statuses on the player land without a
  // hit (a break is not an attack), and Shield, heal, summon and cleanse
  // land as usual.
  final List<EnemyAttackEffect> effects;
  // The move its pending attack becomes ("its next attack is Glacial
  // Breath"), keeping the attack's timing. Null: unchanged.
  final String? nextMove;
  // A boss-specific rule this break sets off, by name (BossTraits), for
  // what the effects can't say.
  final String? hook;

  const EnemyBreak({
    required this.at,
    required this.name,
    this.description = '',
    this.effects = const [],
    this.nextMove,
    this.hook,
  });

  factory EnemyBreak.fromJson(Map<String, dynamic> json) => EnemyBreak(
        at: (json['at'] as num).toDouble(),
        name: json['name'] as String,
        description: (json['description'] as String?) ?? '',
        effects: [
          for (final effect in (json['effects'] as List<dynamic>?) ?? const [])
            EnemyAttackEffect.fromJson(effect as Map<String, dynamic>),
        ],
        nextMove: json['nextMove'] as String?,
        hook: json['hook'] as String?,
      );

  // "50%"
  String get atLabel => '${(at * 100).round()}%';
}
