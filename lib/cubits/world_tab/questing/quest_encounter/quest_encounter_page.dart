import 'dart:async';

import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/merchant_sheet.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_page.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_layout.dart';
import 'package:questvale/cubits/world_tab/questing/quest_rewards.dart';
import 'package:questvale/cubits/world_tab/questing/quest_sheets.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/cubits/world_tab/world_cubit.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_quest_vitals_and_skills_card.dart';
import 'package:sqflite/sqflite.dart';

class QuestEncounterPage extends StatelessWidget {
  const QuestEncounterPage({super.key, required this.quest});
  final Quest quest;

  @override
  Widget build(BuildContext context) {
    final gameData = context.read<GameData>();
    final questZone = gameData.zoneById(quest.zoneId)!;
    return BlocProvider<QuestEncounterCubit>(
      create: (context) => QuestEncounterCubit(
        quest: quest,
        initialQuestStatus: QuestStatus.loading,
        db: context.read<Database>(),
        gameData: gameData,
        questZone: questZone,
      ),
      child: const QuestEncounterView(),
    );
  }
}

class QuestEncounterView extends StatefulWidget {
  const QuestEncounterView({super.key});

  @override
  State<QuestEncounterView> createState() => _QuestEncounterViewState();
}

class _QuestEncounterViewState extends State<QuestEncounterView> {
  // The chest already being opened: the chest itself and the Open button
  // both open it, and a second tap before the first lands would pay out
  // the reward twice.
  String? _openingEncounterId;

  // Achievement earns wait while this screen is up and show when it
  // settles: the next room has arrived, or the summary shows (C13; vault:
  // Achievements/Overview, "Nothing pops up mid-fight").
  AchievementCubit? _achievements;
  Timer? _settleTimer;
  static const _settleDelay = Duration(milliseconds: 2500);

  @override
  void initState() {
    super.initState();
    _achievements = context.read<AchievementCubit?>();
    _achievements?.setQuestHold(true);
  }

  @override
  void dispose() {
    _settleTimer?.cancel();
    _achievements?.setQuestHold(false);
    super.dispose();
  }

  // After the arrival and any banner have played.
  void _settleSoon() {
    _settleTimer?.cancel();
    _settleTimer = Timer(_settleDelay, () => _achievements?.settle());
  }

  void _openChest(Encounter encounter) {
    if (_openingEncounterId == encounter.id) return;
    _openingEncounterId = encounter.id;
    context.read<QuestEncounterCubit>().completeEncounter();
  }

  // The same one-tap guard for a Shrine's blessing and a Campfire's rest.
  void _takeRoom(Encounter encounter, Future<void> Function() take) {
    if (_openingEncounterId == encounter.id) return;
    _openingEncounterId = encounter.id;
    take();
  }

  // The bottom panel's offer while a chest, Shrine or Campfire waits on the
  // player; null in a fight or once the room is done.
  QuestRoomAction? _roomAction(QuestEncounterState state) {
    final encounter = state.encounter;
    if (encounter == null ||
        state.questStatus != QuestStatus.encounterInProgress) {
      return null;
    }
    final cubit = context.read<QuestEncounterCubit>();
    final type = encounter.encounterType;
    if (type.isChestEncounter()) {
      return QuestRoomAction(title: 'You found a chest', choices: [
        QuestRoomChoice('Open chest', onTap: () => _openChest(encounter)),
      ]);
    }
    if (type.isShrineEncounter()) {
      return QuestRoomAction(
        title: 'A shrine',
        subtitle:
            'Choose a blessing for your next ${ShrineBlessing.fights} fights.',
        choices: [
          for (final blessing in ShrineBlessing.offerFor(encounter.id))
            QuestRoomChoice(blessing.label,
                detail: blessing.effect,
                onTap: () => _takeRoom(
                    encounter, () => cubit.receiveBlessing(blessing))),
        ],
      );
    }
    if (type.isCampfireEncounter()) {
      return QuestRoomAction(
        title: 'A campfire',
        subtitle:
            'Heal half your health, ready every cooldown and refill your flask.',
        choices: [
          QuestRoomChoice('Rest',
              onTap: () => _takeRoom(encounter, cubit.restAtCampfire)),
        ],
      );
    }
    if (type.isMerchantEncounter()) {
      return QuestRoomAction(
        title: 'A stranded merchant',
        subtitle: 'Rare and Epic gear and a rune, 25% off. '
            'Gone once you move on.',
        choices: [
          QuestRoomChoice('See wares',
              onTap: () => showMerchantSheet(context,
                  encounterId: encounter.id, zoneTier: cubit.questZone.tier)),
          QuestRoomChoice('Move on',
              onTap: () => _takeRoom(encounter, cubit.leaveMerchant)),
        ],
      );
    }
    return null;
  }

  // The scene above the bottom panel. Chest scenes keep one key from
  // closed to open, so the lid lifts in place instead of swapping pages.
  Widget _getScene(QuestEncounterState questState) {
    final encounter = questState.encounter;
    if (questState.questStatus == QuestStatus.questCompleted) {
      return const Align(
        key: ValueKey('summaryScene'),
        alignment: Alignment.topCenter,
        child: QuestPlayerSprite(),
      );
    }
    final completed = questState.questStatus == QuestStatus.encounterCompleted;
    final inProgress =
        questState.questStatus == QuestStatus.encounterInProgress;
    if (encounter == null || !(completed || inProgress)) {
      // Still loading: the player already stands on the zone's ground,
      // with the loader only if the wait drags on (vault: Animations and
      // Transitions, "Entering a quest").
      return const SceneStage(
        key: ValueKey('loadingScene'),
        player: QuestPlayerSprite(),
        object: Center(child: DelayedSceneLoader()),
      );
    }
    // A room made just now walks its contents in; reopening the app on an
    // older one shows it standing.
    final arrives =
        inProgress && SceneArrival.isFresh(encounter.createdAt, Clock.now());
    if (encounter.encounterType.isChestEncounter()) {
      return ChestScene(
        key: ValueKey('chest-${encounter.id}'),
        rarity: encounter.chestRarity ?? Rarity.common,
        opened: completed,
        onOpen: () => _openChest(encounter),
        arrives: arrives,
      );
    }
    if (encounter.encounterType.isRestRoom) {
      return RoomScene(
          key: ValueKey('room-${encounter.id}'),
          type: encounter.encounterType,
          arrives: arrives);
    }
    if (completed) {
      return VictoryScene(key: ValueKey('victory-${encounter.id}'));
    }
    // CombatCubit is provided above this view's whole body (see build()), so
    // it can also reach the vitals panel outside this swapped region.
    return encounter.encounterType.isCombatEncounter()
        ? const CombatView(key: ValueKey('combatPage'))
        : const SizedBox();
  }

  // What sits at the bottom once there's something to
  // collect; null leaves the vitals panel there.
  Widget? _getPanel(BuildContext context, QuestEncounterState state) {
    final encounter = state.encounter;
    if (state.questStatus == QuestStatus.questCompleted) {
      return QuestSummaryPanel(
        key: ValueKey('summary-${state.quest.id}'),
        quest: state.quest,
        zoneName: context.read<QuestEncounterCubit>().questZone.name,
      );
    }
    if (state.questStatus == QuestStatus.encounterCompleted &&
        encounter != null) {
      if (encounter.encounterType.isRestRoom) {
        return QuestRoomDonePanel(
          key: ValueKey('room-done-${encounter.id}'),
          encounter: encounter,
          isLastEncounter: state.quest.curFloor >= state.quest.numFloors &&
              state.quest.curEncounterNum >= state.quest.numEncountersCurFloor,
        );
      }
      return QuestRewardsPanel(
        key: ValueKey('rewards-${encounter.id}'),
        encounter: encounter,
        isLastEncounter: state.quest.curFloor >= state.quest.numFloors &&
            state.quest.curEncounterNum >= state.quest.numEncountersCurFloor,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Listens outside the builder: the tree inside it is rebuilt from
    // scratch when a fight starts or ends.
    return MultiBlocListener(
      listeners: [
        BlocListener<QuestEncounterCubit, QuestEncounterState>(
          listenWhen: (prev, next) =>
              (next.encounter != null &&
                  next.encounter!.id != prev.encounter?.id &&
                  next.questStatus == QuestStatus.encounterInProgress) ||
              (next.questStatus == QuestStatus.questCompleted &&
                  prev.questStatus != QuestStatus.questCompleted),
          listener: (context, _) => _settleSoon(),
        ),
        BlocListener<QuestEncounterCubit, QuestEncounterState>(
          listenWhen: (prev, next) => next.quest.curFloor > prev.quest.curFloor,
          listener: (context, questState) {
            showFloorBanner(
                context, questState.quest.curFloor, questState.quest.numFloors);
          },
        ),
        // A brand-new quest names its zone as the first room starts
        // (vault: Animations and Transitions, "Entering a quest"); not
        // when the app reopens on it.
        BlocListener<QuestEncounterCubit, QuestEncounterState>(
          listenWhen: (prev, next) =>
              next.encounter != null &&
              next.encounter!.id != prev.encounter?.id &&
              next.questStatus == QuestStatus.encounterInProgress &&
              isQuestStart(next.quest) &&
              SceneArrival.isFresh(next.encounter!.createdAt, Clock.now()),
          listener: (context, questState) {
            showZoneBanner(
                context,
                context.read<QuestEncounterCubit>().questZone.name,
                questState.quest.numFloors);
          },
        ),
        // An ambush says so as its room starts (vault: Quests/Overview,
        // "Player Ambush", "Enemy Ambush"). Only a room made just now: not
        // again when the app reopens on it.
        BlocListener<QuestEncounterCubit, QuestEncounterState>(
          listenWhen: (prev, next) =>
              next.encounter != null &&
              next.encounter!.id != prev.encounter?.id &&
              next.questStatus == QuestStatus.encounterInProgress &&
              ambushBanner(next.encounter!.encounterType) != null &&
              Clock.now().difference(next.encounter!.createdAt) <
                  const Duration(minutes: 1),
          listener: (context, questState) async {
            final banner = ambushBanner(questState.encounter!.encounterType)!;
            // A new floor's banner, or a new quest's, goes first.
            if (questState.quest.curEncounterNum == 1) {
              await Future.delayed(const Duration(milliseconds: 2000));
            }
            if (!context.mounted) return;
            showSceneBanner(context, banner[0], banner[1],
                duration: const Duration(milliseconds: 3000));
          },
        ),
      ],
      child: BlocBuilder<QuestEncounterCubit, QuestEncounterState>(
        builder: (context, questState) {
          // True only while a live combat encounter is actually in progress
          // (not its rewards, not chest encounters) — decides whether a
          // CombatCubit exists to provide/read below.
          final isLiveCombat =
              questState.questStatus == QuestStatus.encounterInProgress &&
                  (questState.encounter?.encounterType.isCombatEncounter() ??
                      false);

          final roomAction = _roomAction(questState);

          final playerState = context.watch<PlayerCubit>().state;
          final character = playerState.character;
          final playerSkills = playerState.playerSkills;

          // QuestVitalsAndSkillsCard is a constant presence across the whole
          // quest-encounter flow (see its own doc comment) — sits below the
          // swapped scene rather than inside it, so it never
          // slides/fades on transitions between quest steps the way that
          // content does. combatState is only non-null while isLiveCombat —
          // everywhere else the card renders its own placeholder in place of
          // the Skills row. Guards on character/playerSkills being loaded the
          // same way the old CombatView-local check did — in practice always
          // true here since HomeView's own IndexedStack doesn't mount this
          // page until PlayerCubit has a character.
          final vitalsPanel = character == null || playerSkills == null
              ? const SizedBox.shrink()
              : isLiveCombat
                  ? BlocBuilder<CombatCubit, CombatState>(
                      builder: (context, combatState) =>
                          QuestVitalsAndSkillsCard(
                        character: character,
                        mageMotes: playerState.mageMotes,
                        playerSkills: playerSkills,
                        combatState: combatState,
                      ),
                    )
                  : QuestVitalsAndSkillsCard(
                      character: character,
                      mageMotes: playerState.mageMotes,
                      playerSkills: playerSkills,
                      combatState: null,
                      roomAction: roomAction,
                    );

          Widget body = MultiBlocListener(
            listeners: [
              BlocListener<QuestEncounterCubit, QuestEncounterState>(
                listenWhen: (prev, next) =>
                    next.questStatus == QuestStatus.encounterDeleted,
                listener: (context, questState) {
                  context.read<WorldCubit>().loadQuest();
                },
              ),
              BlocListener<QuestEncounterCubit, QuestEncounterState>(
                listenWhen: (prev, next) =>
                    next.questStatus == QuestStatus.questDeleted,
                listener: (context, questState) {
                  context.read<WorldCubit>().onQuestFinished();
                },
              ),
              BlocListener<QuestEncounterCubit, QuestEncounterState>(
                listenWhen: (prev, next) =>
                    next.questStatus != prev.questStatus,
                listener: (context, questState) {
                  context.read<PlayerCubit>().loadCharacter();
                },
              ),
            ],
            child: QuestEncounterLayout(
              questState: questState,
              isLiveCombat: isLiveCombat,
              vitalsPanel: _getPanel(context, questState) ?? vitalsPanel,
              content: SceneHandOver(child: _getScene(questState)),
            ),
          );

          // CombatCubit lives here — one level above both the swapped
          // CombatView content and the persistent vitalsPanel above — rather
          // than being created by CombatView itself, so the panel can read
          // it too. Keyed by encounter id (rather than relying on
          // _getScene returning a different widget type in between) so a fresh
          // CombatCubit is created per combat encounter and disposed the
          // instant combat isn't live, regardless of what other quest steps
          // run in between.
          if (isLiveCombat) {
            body = BlocProvider<CombatCubit>(
              key: ValueKey('combat-${questState.encounter!.id}'),
              create: (context) => CombatCubit(
                encounterId: questState.encounter!.id,
                questZone: context.read<QuestEncounterCubit>().questZone,
                playerCubit: context.read<PlayerCubit>(),
                db: context.read<Database>(),
              ),
              child: body,
            );
          }

          return body;
        },
      ),
    );
  }
}

// An ambush room's banner: title and line; null for any other room.
List<String>? ambushBanner(EncounterType type) {
  switch (type) {
    case EncounterType.playerAmbush:
      return const [
        'Ambush!',
        'You caught them off guard: every cooldown is ready.'
      ];
    case EncounterType.enemyAmbush:
      return const [
        'Ambushed!',
        'They caught you off guard: they strike in 30 seconds.'
      ];
    default:
      return null;
  }
}

/// Whether [quest] stands in its very first room.
bool isQuestStart(Quest quest) =>
    quest.curFloor == 1 && quest.curEncounterNum == 1;
