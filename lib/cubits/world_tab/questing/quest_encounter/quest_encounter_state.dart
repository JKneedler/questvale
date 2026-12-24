import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/quest.dart';

enum QuestStatus {
  // Only the page's starting value, until loadQuest has read the quest.
  // There is no quest-begin or floor-begin screen: quests start at
  // encounter 1, and a new floor is meant to be a banner over the scene
  // (vault: Bubble Style), not its own state.
  loading,
  encounterInProgress,
  encounterCompleted,
  encounterDeleted,
  questCompleted,
  questDeleted;
}

class QuestEncounterState extends Equatable {
  final Quest quest;
  final QuestStatus questStatus;
  final Encounter? encounter;

  const QuestEncounterState({
    required this.quest,
    required this.questStatus,
    this.encounter,
  });

  QuestEncounterState copyWith({
    Quest? quest,
    QuestStatus? questStatus,
    Encounter? encounter,
  }) {
    return QuestEncounterState(
      quest: quest ?? this.quest,
      questStatus: questStatus ?? this.questStatus,
      encounter: encounter ?? this.encounter,
    );
  }

  @override
  List<Object?> get props => [quest, questStatus, encounter];
}
