import 'package:questvale/helpers/shared_enums.dart';

enum DropItemUseCase {
  material,
  alchemy,
  blacksmithing,
  gemsmithing,
  crafting,
}

/// A stackable material from the catalogue in `data/materials.json`. The
/// player holds materials by [id] (vault: Items/Material List): enemy drops
/// now, tier upgrade materials and Rune Dust later.
class MaterialData {
  final String id;
  final String name;
  final Rarity rarity;
  final List<DropItemUseCase> useCases;
  final String image;

  const MaterialData({
    required this.id,
    required this.name,
    required this.rarity,
    required this.useCases,
    required this.image,
  });

  factory MaterialData.fromJson(Map<String, dynamic> json) => MaterialData(
        id: json['id'] as String,
        name: json['name'] as String,
        rarity: Rarity.values[json['rarity'] as int],
        useCases: (json['useCases'] as List<dynamic>)
            .map((useCase) => DropItemUseCase.values[useCase as int])
            .toList(),
        image: json['image'] as String,
      );

  @override
  String toString() => 'MaterialData(id: $id, name: $name)';
}
