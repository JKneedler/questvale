import 'package:questvale/data/models/encounter.dart';
import 'package:flutter/material.dart';
import 'package:questvale/cubits/world_tab/potions/potions_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/settings/dev/combat_editor_sheet.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_sheets.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/widgets/qv_quest_vitals_and_skills_card.dart';

/// The layout for the whole quest flow. The painted scene runs
/// edge to edge, up under the status bar; a slim row of raised chips
/// floats over its top (Flee, progress, Potions, Bag), and the vitals and
/// skills panel sits at the bottom, joined to the nav bar.
class QuestEncounterLayout extends StatelessWidget {
  final QuestEncounterState questState;
  final bool isLiveCombat;
  final Widget vitalsPanel;
  final Widget content;

  const QuestEncounterLayout({
    super.key,
    required this.questState,
    required this.isLiveCombat,
    required this.vitalsPanel,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final inEncounter =
        questState.questStatus == QuestStatus.encounterInProgress ||
            questState.questStatus == QuestStatus.encounterCompleted;
    final isSummary = questState.questStatus == QuestStatus.questCompleted;
    // The scene runs up under the status bar, so its clock and icons
    // follow the zone's background, not the theme (QUES-51). Leaving the
    // quest hands back to HomePage's theme-driven style.
    final questZone = context.read<QuestEncounterCubit>().questZone;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: sceneOverlayStyle(questZone),
      child: Stack(
        children: [
          // Anchored to the scene's bottom edge (the panel's top), the same
          // edge the ground line is measured from.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: QuestVitalsAndSkillsCard.collapsedHeight,
            child: SceneBackground(zoneName: questZone.name),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: QuestVitalsAndSkillsCard.collapsedHeight,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (inEncounter)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: QuestTopBar(
                        quest: questState.quest,
                        isLiveCombat: isLiveCombat,
                        encounterType: questState.encounter?.encounterType,
                      ),
                    ),
                  Expanded(child: content),
                ],
              ),
            ),
          ),
          Positioned(
            // The summary is full height, leaving just the player in view.
            top: isSummary ? MediaQuery.of(context).padding.top + 106 : null,
            left: 0,
            right: 0,
            bottom: 0,
            child: vitalsPanel,
          ),
        ],
      ),
    );
  }
}

/// Flee on the left (far from the thumb: it ends the quest), where you are
/// in the quest in the middle, Potions and Bag on the right.
class QuestTopBar extends StatelessWidget {
  final Quest quest;
  final bool isLiveCombat;
  final EncounterType? encounterType;

  const QuestTopBar({
    super.key,
    required this.quest,
    required this.isLiveCombat,
    this.encounterType,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget iconButton(QvIconData icon, VoidCallback onTap) => QvButton(
          width: 46,
          height: 46,
          buttonColor: ButtonColor.surface,
          padding: EdgeInsets.zero,
          onTap: onTap,
          child: Center(
            child: QvIcon(icon, size: 32, color: colorScheme.onSurface),
          ),
        );

    final showDev = isLiveCombat &&
        context.watch<DeveloperModeCubit>().state &&
        context.watch<ActiveCharacterCubit>().state.activeIsTest;
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          // No Flee outside a fight: the progress chip takes its space.
          if (isLiveCombat)
            SizedBox(
              width: 100,
              child: Align(
                alignment: Alignment.centerLeft,
                child: QvButton(
                  height: 46,
                  buttonColor: ButtonColor.surface,
                  padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                  onTap: () => context.read<CombatCubit>().onFleeButtonTap(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QvIcon(GameIcons.flee,
                          size: 20, color: colorScheme.onSurface),
                      const SizedBox(width: 6),
                      Text('Flee',
                          style: QvType.body.copyWith(
                              color: colorScheme.onSurface, height: 1)),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: isLiveCombat ? 8 : 0, right: 8),
              child: _ProgressChip(quest: quest, encounterType: encounterType),
            ),
          ),
          SizedBox(
            width: showDev ? 154 : 100,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Developer test kit: the combat editor (vault: Account
                // Page, "Combat editor"), on a test character only.
                if (showDev) ...[
                  QvButton(
                    width: 46,
                    height: 46,
                    buttonColor: ButtonColor.surface,
                    padding: EdgeInsets.zero,
                    onTap: () => showCombatEditorSheet(context),
                    child: Center(
                      child: Text('Dev',
                          style: QvType.small.copyWith(
                              color: colorScheme.onSurface, height: 1)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                iconButton(GameIcons.potion, () {
                  // In a fight, settle anything due before drinking, and
                  // reload the fight after (its bars show health).
                  final combat =
                      isLiveCombat ? context.read<CombatCubit>() : null;
                  showPotionsSheet(context,
                      questZone: context.read<QuestEncounterCubit>().questZone,
                      beforeDrink: combat?.reload,
                      afterDrink: combat?.reload);
                }),
                const SizedBox(width: 8),
                iconButton(
                  GameIcons.bag,
                  () => showQuestBagSheet(context, quest),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where you are in the quest. "Fight 2 / 7" (or "Chest", "Boss"…) with one pip per encounter
/// on this floor (done, current, ahead); the pips share the chip's width,
/// so a 12-fight floor fits the same space. On a multi-floor quest the
/// floor goes on the same line, ahead of the fight.
class _ProgressChip extends StatelessWidget {
  final Quest quest;
  final EncounterType? encounterType;

  const _ProgressChip({required this.quest, this.encounterType});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final total = quest.numEncountersCurFloor;
    final current = quest.curEncounterNum;
    final floor = quest.curFloor;
    final floors = quest.numFloors;
    final kind = encounterType?.label ?? 'Fight';
    final text = QvType.body.copyWith(color: colorScheme.onSurface, height: 1);
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.surfaceColors,
      compact: true,
      padding: EdgeInsets.fromLTRB(10, 7, 10, 7 + depth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // One line either way; scales down a touch if a long multi-floor
          // label ("Floor 2/3  Fight 10/12") outgrows the chip.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (floors > 1) ...[
                  Text('Floor $floor/$floors',
                      style: text.copyWith(color: muted)),
                  const SizedBox(width: 10),
                  Text('$kind $current/$total', style: text),
                ] else
                  Text('$kind $current / $total', style: text),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (int i = 1; i <= total; i++)
                Expanded(
                  child: Container(
                    height: 6,
                    margin: EdgeInsets.only(left: i == 1 ? 0 : 3),
                    color: i < current
                        ? muted
                        : i == current
                            ? colorScheme.primary
                            : colorScheme.onSurface.withValues(alpha: 0.18),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
