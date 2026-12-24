import 'package:questvale/data/providers/game_data_models/material_data.dart';

/// What one entry in an enemy's drop table gives. Enemies drop only
/// materials and gear (vault: Equipment/Overview, "Gear Drops"); potions are
/// brewed from materials, never dropped.
enum DropKind {
  material,
  gear,
}

/// One entry in an enemy's drop table, rolled on its own when the enemy is
/// beaten. A material entry gives [quantityMin]–[quantityMax] of
/// [material]; a gear entry gives one item whose rarity follows the
/// enemy's rarity.
class EnemyDropData {
  final DropKind kind;
  final MaterialData? material;
  final int quantityMin;
  final int quantityMax;
  final double dropChance;

  const EnemyDropData({
    required this.kind,
    this.material,
    this.quantityMin = 1,
    this.quantityMax = 1,
    required this.dropChance,
  }) : assert(kind != DropKind.material || material != null);

  const EnemyDropData.gear({required this.dropChance})
      : kind = DropKind.gear,
        material = null,
        quantityMin = 1,
        quantityMax = 1;

  const EnemyDropData.material({
    required MaterialData this.material,
    required this.quantityMin,
    required this.quantityMax,
    required this.dropChance,
  }) : kind = DropKind.material;

  @override
  String toString() =>
      'EnemyDropData(kind: $kind, material: ${material?.id}, quantity: $quantityMin-$quantityMax, dropChance: $dropChance)';
}
