import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/background_page.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_state.dart';
import 'package:questvale/cubits/world_tab/town/town_square_bubble.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/widgets/qv_quest_vitals_and_skills_card.dart';

/// Soft Bubble layout for the whole quest flow. The painted scene runs
/// edge to edge, up under the status bar; a slim row of raised chips
/// floats over its top (Flee, progress, Potions, Bag), and the vitals and
/// skills panel sits at the bottom, joined to the nav bar.
class QuestEncounterBubbleLayout extends StatelessWidget {
  final QuestEncounterState questState;
  final bool isLiveCombat;
  final Widget vitalsPanel;
  final Widget content;

  const QuestEncounterBubbleLayout({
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
    // The scene's sky sits under the status bar: dark clock and icons.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Stack(
        children: [
          Positioned.fill(
            child: BackgroundPage(
              fit: BoxFit.cover,
              zoneName: context.read<QuestEncounterCubit>().questZone.name,
              darkened: questState.darkened,
              child: const SizedBox.shrink(),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: QuestVitalsAndSkillsCard.bubbleCollapsedHeight,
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
                      ),
                    ),
                  Expanded(child: content),
                ],
              ),
            ),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: vitalsPanel),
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

  const QuestTopBar({
    super.key,
    required this.quest,
    required this.isLiveCombat,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget iconButton(String iconPath, VoidCallback onTap) => QvButton(
          width: 44,
          height: 44,
          buttonColor: ButtonColor.surface,
          padding: EdgeInsets.zero,
          onTap: onTap,
          child: Center(
            child: Image.asset(iconPath,
                width: 24,
                height: 24,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.none),
          ),
        );

    return SizedBox(
      height: 48,
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Align(
              alignment: Alignment.centerLeft,
              child: !isLiveCombat
                  ? null
                  : QvButton(
                      height: 44,
                      buttonColor: ButtonColor.surface,
                      padding: const EdgeInsets.fromLTRB(10, 0, 14, 0),
                      onTap: () =>
                          context.read<CombatCubit>().onFleeButtonTap(),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset('images/pixel-icons/running-man.png',
                              width: 22,
                              height: 22,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.none),
                          const SizedBox(width: 6),
                          Text('Flee',
                              style: QvType.body.copyWith(
                                  color: colorScheme.onSurface, height: 1)),
                        ],
                      ),
                    ),
            ),
          ),
          Expanded(child: Center(child: _ProgressChip(quest: quest))),
          SizedBox(
            width: 96,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                iconButton(
                  'images/pixel-icons/potion-star.png',
                  () => showComingSoonSheet(context,
                      title: 'Potions',
                      iconPath: 'images/pixel-icons/potion-star.png'),
                ),
                const SizedBox(width: 8),
                iconButton(
                  'images/pixel-icons/bag.png',
                  () => showComingSoonSheet(context,
                      title: 'Bag', iconPath: 'images/pixel-icons/bag.png'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "2 / 7" plus one pip per encounter on this floor: done, current, ahead.
class _ProgressChip extends StatelessWidget {
  final Quest quest;

  const _ProgressChip({required this.quest});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final total = quest.numEncountersCurFloor;
    final current = quest.curEncounterNum;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.surfaceColors,
      compact: true,
      padding: EdgeInsets.fromLTRB(10, 6, 10, 6 + depth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            quest.numFloors > 1
                ? 'Floor ${quest.curFloor}  ·  $current / $total'
                : 'Fight $current / $total',
            style:
                QvType.small.copyWith(color: colorScheme.onSurface, height: 1),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 1; i <= total; i++)
                Container(
                  width: 8,
                  height: 6,
                  margin: EdgeInsets.only(left: i == 1 ? 0 : 3),
                  color: i < current
                      ? muted
                      : i == current
                          ? colorScheme.primary
                          : colorScheme.onSurface.withValues(alpha: 0.18),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
