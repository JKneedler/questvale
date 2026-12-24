import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/material_amount.dart';

class QuestLootState extends Equatable {
  final int gold;
  final int xp;
  final List<Equipment> equipment;
  final List<MaterialAmount> materials;

  // The completion bonus's share of [gold] and [xp]; 0 until it's paid.
  final int bonusGold;
  final int bonusXp;

  const QuestLootState({
    required this.gold,
    required this.xp,
    required this.equipment,
    this.materials = const [],
    this.bonusGold = 0,
    this.bonusXp = 0,
  });

  bool get hasBonus => bonusGold > 0 || bonusXp > 0;

  QuestLootState copyWith({
    int? gold,
    int? xp,
    List<Equipment>? equipment,
    List<MaterialAmount>? materials,
    int? bonusGold,
    int? bonusXp,
  }) {
    return QuestLootState(
      gold: gold ?? this.gold,
      xp: xp ?? this.xp,
      equipment: equipment ?? this.equipment,
      materials: materials ?? this.materials,
      bonusGold: bonusGold ?? this.bonusGold,
      bonusXp: bonusXp ?? this.bonusXp,
    );
  }

  @override
  List<Object?> get props =>
      [gold, xp, equipment, materials, bonusGold, bonusXp];
}
