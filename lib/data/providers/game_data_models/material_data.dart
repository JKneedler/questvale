import 'package:questvale/helpers/shared_enums.dart';

enum DropItemUseCase {
  material,
  alchemy,
  blacksmithing,
  runesmithing, // was gemsmithing; Rune Dust (C5)
  crafting,
}

/// A stackable material from the catalogue in `data/materials.json`. The
/// player holds materials by [id] (vault: Items/Material List): enemy drops,
/// the tier upgrade materials, and Rune Dust.
class MaterialData {
  final String id;
  final String name;
  final Rarity rarity;
  final List<DropItemUseCase> useCases;
  final String image;
  // Set on the one upgrade material of each tier (vault: Tiers, "Upgrade
  // Materials"): the Forge spends it, and that tier's zones pay it in their
  // completion bonus. Null for every other material.
  final int? upgradeTier;

  const MaterialData({
    required this.id,
    required this.name,
    required this.rarity,
    required this.useCases,
    required this.image,
    this.upgradeTier,
  });

  factory MaterialData.fromJson(Map<String, dynamic> json) => MaterialData(
        id: json['id'] as String,
        name: json['name'] as String,
        rarity: Rarity.values[json['rarity'] as int],
        useCases: (json['useCases'] as List<dynamic>)
            .map((useCase) => DropItemUseCase.values[useCase as int])
            .toList(),
        image: json['image'] as String,
        upgradeTier: json['upgradeTier'] as int?,
      );

  @override
  String toString() => 'MaterialData(id: $id, name: $name)';
}
