import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/data/repositories/quest_repository.dart';
import 'package:questvale/services/combat_service.dart';
import 'package:sqflite/sqflite.dart';

// Why a drink didn't happen, or that it did.
enum FlaskDrinkOutcome { drank, noQuest, empty, fullHealth, defeated }

class FlaskDrinkResult {
  final FlaskDrinkOutcome outcome;
  // Health the drink restored (after zone heal modifiers); 0 if none.
  final int healed;
  final int chargesLeft;

  const FlaskDrinkResult(this.outcome, {this.healed = 0, this.chargesLeft = 0});

  bool get drank => outcome == FlaskDrinkOutcome.drank;
}

// What the flask looks like right now: its tier, and the charges left in
// the quest (all of them when there is no quest).
class FlaskStatus {
  final HealthFlask flask;
  final int chargesLeft;
  final bool inQuest;

  const FlaskStatus(
      {required this.flask, required this.chargesLeft, required this.inQuest});
}

// The Health Flask (vault: Potions/Overview, "Health Flask"; C3). Drunk by
// hand for no AP in any room of a running quest; heals one charge's share
// of max health, times Flask Potency, through CombatService.healCharacter
// so Eclipse (×1.5) and Condemn (×0.5) apply. Full again at every quest's
// start (a new quest row starts at 0 used) and at a Campfire.
class FlaskService {
  final Database db;
  final QuestZone? questZone;
  late final PotionRepository potionRepository;
  late final QuestRepository questRepository;
  late final CharacterRepository characterRepository;

  FlaskService({required this.db, this.questZone}) {
    potionRepository = PotionRepository(db: db);
    questRepository = QuestRepository(db: db);
    characterRepository = CharacterRepository(db: db);
  }

  Future<HealthFlask> flaskOf(String characterId) async =>
      HealthFlask.ofTier(await potionRepository.getFlaskTier(characterId));

  // The quest the flask can be drunk in: running, not yet finished.
  Future<Quest?> _runningQuest(String characterId) async {
    final quest = await questRepository.getQuest(characterId);
    if (quest == null || quest.completedAt != null) return null;
    return quest;
  }

  Future<FlaskStatus> statusOf(String characterId) async {
    final flask = await flaskOf(characterId);
    final quest = await _runningQuest(characterId);
    if (quest == null) {
      return FlaskStatus(
          flask: flask, chargesLeft: flask.charges, inQuest: false);
    }
    final used = await potionRepository.getFlaskChargesUsed(quest.id);
    return FlaskStatus(
        flask: flask,
        chargesLeft: (flask.charges - used).clamp(0, flask.charges),
        inQuest: true);
  }

  // Drinks one charge. [maxHealth] and [potency] (Flask Potency, summed
  // across gear and runes) come from the player's combat stats.
  Future<FlaskDrinkResult> drink(String characterId,
      {required int maxHealth, double potency = 0}) async {
    final quest = await _runningQuest(characterId);
    if (quest == null) {
      return const FlaskDrinkResult(FlaskDrinkOutcome.noQuest);
    }
    final flask = await flaskOf(characterId);
    final used = await potionRepository.getFlaskChargesUsed(quest.id);
    final left = flask.charges - used;
    if (left <= 0) return const FlaskDrinkResult(FlaskDrinkOutcome.empty);
    final character = await characterRepository.getCharacterById(characterId);
    if (character.currentHealth <= 0) {
      return FlaskDrinkResult(FlaskDrinkOutcome.defeated, chargesLeft: left);
    }
    if (character.currentHealth >= maxHealth) {
      return FlaskDrinkResult(FlaskDrinkOutcome.fullHealth, chargesLeft: left);
    }
    final combatService = CombatService(db: db, questZone: questZone);
    final healed = await combatService.healCharacter(
        character, flask.sipFor(maxHealth, potency: potency), maxHealth,
        cause: CombatEventCause.flask);
    await potionRepository.setFlaskChargesUsed(quest.id, used + 1);
    return FlaskDrinkResult(FlaskDrinkOutcome.drank,
        healed: healed.currentHealth - character.currentHealth,
        chargesLeft: left - 1);
  }

  // A Campfire (or a dev refill): every charge back for this quest.
  Future<void> refill(String characterId) async {
    final quest = await _runningQuest(characterId);
    if (quest == null) return;
    await potionRepository.setFlaskChargesUsed(quest.id, 0);
  }
}
