import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/forge_service.dart';

enum ForgePageLocation {
  upgradeEquipment,
  selectEquipment,
}

// The Forge's two upgrades (vault: Equipment/Forge), picked with the
// Rarity | Tier toggle.
enum ForgeAction {
  rarity,
  tier,
}

// Why the chosen action can't be done right now, if it can't.
enum ForgeBlock {
  alreadyLegendary,
  highestTier,
  notEnoughMaterials,
  notEnoughGold,
}

class ForgeState extends Equatable {
  final Equipment? selectedEquipment;
  final ForgePageLocation currentLocation;
  final ForgeAction action;
  // The chosen action's price for the selected item; null when the item
  // is already at that action's ceiling or the price isn't loaded yet.
  final ForgeCost? cost;
  // How much of the cost's material the character holds.
  final int materialHeld;

  const ForgeState({
    this.selectedEquipment,
    this.currentLocation = ForgePageLocation.upgradeEquipment,
    this.action = ForgeAction.rarity,
    this.cost,
    this.materialHeld = 0,
  });

  // [gold] is the character's gold, which PlayerCubit owns.
  ForgeBlock? blockFor(int gold) {
    final equipment = selectedEquipment;
    final cost = this.cost;
    if (equipment == null) return null;
    if (atCeiling) {
      return action == ForgeAction.rarity
          ? ForgeBlock.alreadyLegendary
          : ForgeBlock.highestTier;
    }
    // Price not loaded yet.
    if (cost == null) return null;
    if (materialHeld < cost.materialCount) return ForgeBlock.notEnoughMaterials;
    if (gold < cost.gold) return ForgeBlock.notEnoughGold;
    return null;
  }

  // Whether the selected item can't go further on the chosen action.
  bool get atCeiling {
    final equipment = selectedEquipment;
    if (equipment == null) return false;
    return action == ForgeAction.rarity
        ? equipment.rarity == Rarity.legendary
        : equipment.tier >= ForgeService.maxTier;
  }

  ForgeState copyWith({
    Equipment? selectedEquipment,
    ForgePageLocation? currentLocation,
    ForgeAction? action,
    ForgeCost? Function()? cost,
    int? materialHeld,
  }) {
    return ForgeState(
      selectedEquipment: selectedEquipment ?? this.selectedEquipment,
      currentLocation: currentLocation ?? this.currentLocation,
      action: action ?? this.action,
      cost: cost != null ? cost() : this.cost,
      materialHeld: materialHeld ?? this.materialHeld,
    );
  }

  @override
  List<Object?> get props => [
        selectedEquipment,
        currentLocation,
        action,
        cost?.gold,
        cost?.material?.id,
        cost?.materialCount,
        materialHeld,
      ];
}
