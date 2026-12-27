import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/forge_service.dart';

enum ForgePageLocation {
  upgradeEquipment,
  selectEquipment,
}

// Why Raise Rarity can't be done right now, if it can't.
enum ForgeBlock {
  alreadyLegendary,
  notEnoughMaterials,
  notEnoughGold,
}

class ForgeState extends Equatable {
  final Equipment? selectedEquipment;
  final ForgePageLocation currentLocation;
  // Raise Rarity's price for the selected item; null when it's Legendary
  // or not loaded yet.
  final ForgeCost? cost;
  // How much of the cost's material the character holds.
  final int materialHeld;

  const ForgeState({
    this.selectedEquipment,
    this.currentLocation = ForgePageLocation.upgradeEquipment,
    this.cost,
    this.materialHeld = 0,
  });

  // [gold] is the character's gold, which PlayerCubit owns.
  ForgeBlock? blockFor(int gold) {
    final equipment = selectedEquipment;
    final cost = this.cost;
    if (equipment == null) return null;
    if (equipment.rarity == Rarity.legendary) {
      return ForgeBlock.alreadyLegendary;
    }
    // Price not loaded yet.
    if (cost == null) return null;
    if (materialHeld < cost.materialCount) return ForgeBlock.notEnoughMaterials;
    if (gold < cost.gold) return ForgeBlock.notEnoughGold;
    return null;
  }

  ForgeState copyWith({
    Equipment? selectedEquipment,
    ForgePageLocation? currentLocation,
    ForgeCost? Function()? cost,
    int? materialHeld,
  }) {
    return ForgeState(
      selectedEquipment: selectedEquipment ?? this.selectedEquipment,
      currentLocation: currentLocation ?? this.currentLocation,
      cost: cost != null ? cost() : this.cost,
      materialHeld: materialHeld ?? this.materialHeld,
    );
  }

  @override
  List<Object?> get props => [
        selectedEquipment,
        currentLocation,
        cost?.gold,
        cost?.material?.id,
        cost?.materialCount,
        materialHeld,
      ];
}
