import 'package:questvale/combat_events/combat_events.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/services/dev_preset_service.dart';
import 'package:questvale/cubits/character_select/active_character_state.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:sqflite/sqflite.dart';

// Decides between the character select page and the game, at the app's
// root (vault: App Structure, "Multiple characters"). The game is keyed by
// characterId, so a switch rebuilds every cubit from scratch.
class ActiveCharacterCubit extends Cubit<ActiveCharacterState> {
  final CharacterRepository characterRepository;
  final CharacterCreationService creationService;
  final DevRepository devRepository;
  final Database db;

  ActiveCharacterCubit({required this.db})
      : characterRepository = CharacterRepository(db: db),
        creationService = CharacterCreationService(db: db),
        devRepository = DevRepository(db: db),
        super(const ActiveCharacterState()) {
    load();
  }

  // Opens the last played character, or the select page if there is none.
  Future<void> load() async {
    final active = await characterRepository.getActiveCharacter();
    final characters = await characterRepository.getCharacterSummaries();
    NotificationService().characterLabel =
        characters.length > 1 ? active?.name : null;
    // A test character runs on its own skipped clock and stays silent;
    // a real character always runs on the real clock (QUES-33).
    final flags = active == null
        ? TestCharacterFlags.real
        : await devRepository.getFlags(active.id);
    Clock.setOffset(flags.clockOffset);
    if (CombatEvents.characterId != active?.id) CombatEvents.clear();
    CombatEvents.characterId = active?.id;
    NotificationService().muted = flags.isTest;
    if (isClosed) return;
    emit(ActiveCharacterState(
      status: active == null
          ? ActiveCharacterStatus.selecting
          : ActiveCharacterStatus.playing,
      characterId: active?.id,
      themeId: active?.themeId,
      characters: characters,
    ));
  }

  // Account → Switch character.
  Future<void> showSelect() async {
    final characters = await characterRepository.getCharacterSummaries();
    if (isClosed) return;
    emit(state.copyWith(
        status: ActiveCharacterStatus.selecting, characters: characters));
  }

  Future<void> play(String characterId) async {
    await characterRepository.markPlayed(characterId);
    await load();
  }

  // Creates a character and starts playing it. Throws
  // CharacterCreationException when it can't be made.
  Future<void> create({
    required String name,
    required CharacterClass characterClass,
    required String themeId,
    bool isTest = false,
    DevPreset? preset,
  }) async {
    final created = await creationService.create(
      name: name,
      characterClass: characterClass,
      themeId: themeId,
      isTest: isTest,
    );
    // A new test character can start as a preset (vault: Account Page,
    // "Presets"). Fresh is what creating already gives.
    if (isTest && preset != null && preset != DevPreset.fresh) {
      await DevPresetService(db: db, gameData: await GameData.load())
          .apply(created.id, preset);
    }
    await load();
  }

  // Account → Delete character: removes the active character and every
  // row it owns, cancels its notifications, then shows the select page
  // (vault: Character Select, "Deleting a character").
  Future<void> deleteCharacter(String characterId) async {
    final deletion = await characterRepository.deleteCharacter(characterId);
    await afterRemoval([deletion]);
  }

  // Sign-out removed the account's characters (vault: Accounts and Data
  // Ownership, "Signing out clears the device"); test characters stay.
  Future<void> afterSignOut(List<CharacterDeletion> deletions) =>
      afterRemoval(deletions);

  // Cancels the removed characters' notifications, then shows the select
  // page.
  Future<void> afterRemoval(List<CharacterDeletion> deletions) async {
    final notifications = NotificationService();
    for (final deletion in deletions) {
      for (final id in deletion.reminderIds) {
        await notifications.cancelReminder(id);
      }
      for (final id in deletion.enemyWarningTimerIds) {
        await notifications.cancelEnemyAttackWarning(id);
      }
    }
    final characters = await characterRepository.getCharacterSummaries();
    Clock.setOffset(Duration.zero);
    CombatEvents.clear();
    CombatEvents.characterId = null;
    NotificationService().muted = false;
    if (isClosed) return;
    emit(ActiveCharacterState(
      status: ActiveCharacterStatus.selecting,
      characters: characters,
    ));
  }
}
