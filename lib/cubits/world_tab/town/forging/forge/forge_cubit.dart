import 'package:questvale/cubits/world_tab/town/forging/forge/forge_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/services/forge_service.dart';

class ForgeCubit extends Cubit<ForgeState> {
  final String characterId;
  final Database db;
  final GameData gameData;

  ForgeCubit(
      {required this.characterId, required this.db, required this.gameData})
      : super(const ForgeState());

  Future<void> onEquipmentSelected(Equipment equipment) async {
    if (!isClosed) {
      emit(state.copyWith(
          currentLocation: ForgePageLocation.upgradeEquipment,
          selectedEquipment: equipment,
          cost: () => null,
          materialHeld: 0));
    }
    await _loadCost(equipment);
  }

  void startSelectingEquipment() {
    if (!isClosed) {
      emit(state.copyWith(currentLocation: ForgePageLocation.selectEquipment));
    }
  }

  ForgeCost? _costOf(Equipment equipment) =>
      ForgeService.raiseRarityCost(equipment,
          zones: gameData.questZones, materials: gameData.materials);

  // Raise Rarity's price for [equipment] and how much of its material the
  // character holds.
  Future<void> _loadCost(Equipment equipment) async {
    final cost = _costOf(equipment);
    final material = cost?.material;
    final held = material == null
        ? 0
        : await MaterialRepository(db: db)
            .getQuantity(characterId, material.id);
    if (!isClosed && state.selectedEquipment?.id == equipment.id) {
      emit(state.copyWith(cost: () => cost, materialHeld: held));
    }
  }

  /// Raise Rarity on the selected item, if the character can pay both the
  /// gold and the materials. Materials are taken first with a checked
  /// update, so a short stack never forges.
  Future<void> upgradeEquipment() async {
    final equipment = state.selectedEquipment;
    if (equipment == null) return;
    final cost = _costOf(equipment);
    final material = cost?.material;
    if (cost == null || material == null) return;

    final characterRepository = CharacterRepository(db: db);
    final character = await characterRepository.getCharacterById(characterId);
    if (character.gold < cost.gold) return;
    final paid = await MaterialRepository(db: db)
        .spendMaterial(characterId, material.id, cost.materialCount);
    if (!paid) return;
    await EquipmentService(db: db)
        .upgradeEquipment(equipment, character.characterClass);
    await characterRepository
        .updateCharacter(character.copyWith(gold: character.gold - cost.gold));

    final newEquipment =
        await EquipmentRepository(db: db).getEquipmentById(equipment.id);
    if (!isClosed) {
      emit(state.copyWith(selectedEquipment: newEquipment));
    }
    await _loadCost(newEquipment);
  }
}
