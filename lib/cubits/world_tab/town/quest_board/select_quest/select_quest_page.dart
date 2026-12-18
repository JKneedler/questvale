import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board_bubble.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/select_quest/select_quest_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/select_quest/select_quest_state.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

// Renders inside TownVisitSheet's non-scrollable body slot (see
// QuestBoardPage/TownVisitSheet) — TownVisitSheet's own arrival header
// already shows "Quest Board", so this page contributes only its zone list,
// no Scaffold/AppBar of its own.
class SelectQuestPage extends StatelessWidget {
  const SelectQuestPage({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final questZones = context.read<GameData>().questZones;
    final character = context.read<PlayerCubit>().state.character;

    if (character == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (QvPixelStyleScope.of(context)?.bubbleLayout ?? false) {
      return const QuestBoardBubble();
    }

    // No background fill of its own — sits directly on TownVisitSheet's own
    // QvBackground, like every other Town Square destination's content, per
    // feedback that the flat colorScheme.surface fill this used to have read
    // as a visibly darker box against the sheet around it.
    return BlocProvider(
      create: (context) => SelectQuestCubit(questZones: questZones),
      child: BlocBuilder<SelectQuestCubit, SelectQuestState>(
          builder: (context, selectQuestState) {
        return QvFadingScrollable(
          child: ListView.builder(
            padding: const EdgeInsets.only(
              left: 4,
              right: 4,
              top: 10,
              bottom: 10,
            ),
            itemCount: questZones.length,
            itemBuilder: (context, index) {
              final isOpen = selectQuestState.selectedQuestZoneIndex == index;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: SelectQuestZoneCard(
                  questZone: questZones[index],
                  isOpen: isOpen,
                  onTap: () =>
                      context.read<SelectQuestCubit>().toggleQuestZone(index),
                ),
              );
            },
          ),
        );
      }),
    );
  }
}

class SelectQuestZoneCard extends StatelessWidget {
  const SelectQuestZoneCard({
    super.key,
    required this.questZone,
    required this.isOpen,
    required this.onTap,
  });

  final QuestZone questZone;
  final bool isOpen;
  final Function() onTap;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final themeId = context.watch<ThemeCubit>().state.theme.id;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      height: isOpen ? 300 : 120,
      child: Stack(
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: onTap,
                child: Center(
                  child: FractionallySizedBox(
                    widthFactor: .94,
                    child: Container(
                        margin: const EdgeInsets.only(top: 6),
                        height: 105,
                        padding: const EdgeInsets.only(
                          left: 40,
                          right: 40,
                          top: 20,
                          bottom: 20,
                        ),
                        decoration: BoxDecoration(
                          image: DecorationImage(
                            image: AssetImage(
                                'images/backgrounds/${questZone.id}.png'),
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.none,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    height: 30,
                                    child: Text(questZone.name,
                                        style: QvTextStyles.banner.copyWith(
                                            color: colorScheme.secondary)),
                                  ),
                                  Text('Level ${questZone.requiredLevel}',
                                      style: TextStyle(
                                        fontSize: 20,
                                        color: colorScheme.secondary,
                                      )),
                                ],
                              ),
                            ),
                            Center(
                              child: Text(
                                '>',
                                style: QvTextStyles.banner
                                    .copyWith(color: colorScheme.secondary),
                              ),
                            ),
                          ],
                        )),
                  ),
                ),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                height: isOpen ? 180 : 0,
                child: FractionallySizedBox(
                  widthFactor: .94,
                  child: Container(
                    color: colorScheme.secondary,
                    padding: const EdgeInsets.only(top: 20, bottom: 20),
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      clipBehavior: Clip.hardEdge,
                      child: Column(
                        children: [
                          isOpen
                              ? SizedBox(
                                  height: 80,
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 30,
                                        child: Center(
                                            child: Text(
                                          '<',
                                          style: QvTextStyles.title.copyWith(
                                              color: colorScheme.onSecondary),
                                        )),
                                      ),
                                      Expanded(
                                        child: QvFadingScrollable(
                                          direction: Axis.horizontal,
                                          child: ListView.builder(
                                            scrollDirection: Axis.horizontal,
                                            itemCount: questZone.enemies.length,
                                            itemBuilder: (context, index) {
                                              return ZoneEnemyCard(
                                                enemy: questZone.enemies[index],
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 30,
                                        child: Center(
                                            child: Text(
                                          '>',
                                          style: QvTextStyles.title.copyWith(
                                              color: colorScheme.onSecondary),
                                        )),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox(height: 80),
                          SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.only(left: 20, right: 20),
                            // Gear/skills are always current now (managed
                            // directly on Town Square), so this goes
                            // straight to starting the quest instead of
                            // routing through a Gear Up step first.
                            child: GestureDetector(
                              onTap: () => context
                                  .read<QuestBoardCubit>()
                                  .onBeginQuest(context, questZone),
                              child: Container(
                                width: double.infinity,
                                height: 40,
                                decoration: BoxDecoration(
                                  image: DecorationImage(
                                    centerSlice: STANDARD_BORDER_SLICE,
                                    image: jkAsset(
                                      'images/ui/buttons/$themeId/button-primary.png',
                                    ),
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    'Begin Quest',
                                    style: QvTextStyles.title
                                        .copyWith(color: colorScheme.secondary),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.only(
                  left: 40,
                  right: 40,
                  top: 30,
                  bottom: 30,
                ),
                foregroundDecoration: BoxDecoration(
                  image: DecorationImage(
                    image: jkAsset(
                        'images/ui/borders/$themeId/border-primary.png'),
                    centerSlice: STANDARD_BORDER_SLICE,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.none,
                  ),
                ),
                child: Column(
                  children: [],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ZoneEnemyCard extends StatelessWidget {
  const ZoneEnemyCard({
    super.key,
    required this.enemy,
  });

  final EnemyData enemy;

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;

    // TODO: Add discovered logic
    bool discovered = true;
    return GestureDetector(
      onTap: () =>
          discovered ? QvEnemyInfoModal.showModal(context, enemy) : null,
      child: QVGrayFilter(
        isEnabled: !discovered,
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          child: QvCardBorder(
            rarityBorderAssetPath: enemy.rarity.borderAssetPath,
            bgColor: colorScheme.surface,
            width: 70,
            height: 80,
            child: Image.asset(
                discovered
                    ? 'images/enemies/${enemy.name.toLowerCase().replaceAll(' ', '-')}.png'
                    : 'images/pixel-icons/question-mark.png',
                filterQuality: FilterQuality.none),
          ),
        ),
      ),
    );
  }
}
