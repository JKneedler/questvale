import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board_state.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _slug(String s) => s.toLowerCase().replaceAll(' ', '-');

String _range(int min, int max) => min == max ? '$min' : '$min-$max';

/// Each zone's own colour (the middle value of its row in the vault's
/// Color Palette note). The zone's identity on the board: the old noise
/// texture PNGs were only this colour with grain.
const _zoneColors = <String, Color>{
  'fieldlands': Color(0xFFC49460),
  'verdant-hollow': Color(0xFF6A9E53),
  'ashfen-marsh': Color(0xFF7E9376),
  'cragspire-foothills': Color(0xFFA49B91),
  'ember-caverns': Color(0xFFD25B37),
  'howling-steppe': Color(0xFFA7C1C8),
  'shattered-coast': Color(0xFF55B9D6),
  'obsidian-depths': Color(0xFF8392C4),
  'frostbound-expanse': Color(0xFF92D2F1),
  'tomb-of-whispers': Color(0xFFAD91C3),
  'eclipsed-citadel': Color(0xFF8D77D6),
  'heart-of-the-abyss': Color(0xFFAA6EE9),
};

const _emblemInk = Color(0xFF1B1B1E);

/// Soft Bubble Quest Board. Two steps in one place, like the Forge: the
/// list of zones (what's open, what level each needs, who lives there),
/// then one zone in full (quest length, rewards, each enemy and its drops) with the
/// single Begin quest action pinned at the bottom.
class QuestBoardBubble extends StatefulWidget {
  const QuestBoardBubble({super.key});

  @override
  State<QuestBoardBubble> createState() => _QuestBoardBubbleState();
}

class _QuestBoardBubbleState extends State<QuestBoardBubble> {
  QuestZone? _zone;

  @override
  Widget build(BuildContext context) {
    final zones = context.read<GameData>().questZones;
    final level = context.watch<PlayerCubit>().state.character?.level ?? 1;
    final zone = _zone;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: zone == null
          ? _ZoneList(
              key: const ValueKey('zones'),
              zones: zones,
              level: level,
              onOpen: (z) => setState(() => _zone = z),
            )
          : _ZoneDetail(
              key: ValueKey(zone.id),
              zone: zone,
              number: zones.indexOf(zone) + 1,
              level: level,
              onBack: () => setState(() => _zone = null),
            ),
    );
  }
}

/// The zone's colour as a small raised tile holding its number.
class _ZoneEmblem extends StatelessWidget {
  final QuestZone zone;
  final int number;

  const _ZoneEmblem({
    required this.zone,
    required this.number,
  });

  @override
  Widget build(BuildContext context) {
    final style = QvPixelStyleScope.of(context)!;
    final main = _zoneColors[zone.id] ?? const Color(0xFF9A9A9A);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    return SizedBox(
      width: 48,
      height: 48,
      child: QvPixelBox(
        style: style.withRadius(5),
        colors: QvPixelColors(
          main: main,
          light: Color.lerp(main, Colors.white, 0.35)!,
          dark: Color.lerp(main, Colors.black, 0.35)!,
        ),
        padding: EdgeInsets.only(bottom: depth),
        child: Center(
          child: Text('$number',
              style: QvType.title.copyWith(color: _emblemInk, height: 1)),
        ),
      ),
    );
  }
}

class _EnemyArt extends StatelessWidget {
  final EnemyData enemy;

  const _EnemyArt({required this.enemy});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'images/enemies/${_slug(enemy.name)}.png',
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.none,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }
}

class _ZoneList extends StatelessWidget {
  final List<QuestZone> zones;
  final int level;
  final ValueChanged<QuestZone> onOpen;

  const _ZoneList({
    super.key,
    required this.zones,
    required this.level,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Text('Choose a zone',
                    style: QvType.body.copyWith(color: muted)),
              ),
              Text('You are level $level',
                  style: QvType.body.copyWith(color: muted)),
            ],
          ),
        ),
        Expanded(
          child: QvFadingScrollable(
            child: ListView.separated(
              padding: const EdgeInsets.only(top: 4, bottom: 16),
              itemCount: zones.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) => _ZoneCard(
                zone: zones[index],
                number: index + 1,
                level: level,
                onTap: () => onOpen(zones[index]),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ZoneCard extends StatelessWidget {
  final QuestZone zone;
  final int number;
  final int level;
  final VoidCallback onTap;

  const _ZoneCard({
    required this.zone,
    required this.number,
    required this.level,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final locked = level < zone.requiredLevel;

    return Opacity(
      opacity: locked ? 0.5 : 1,
      child: QvButton(
        buttonColor: ButtonColor.surfaceContainer,
        padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _ZoneEmblem(zone: zone, number: number),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(zone.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: QvType.title.copyWith(
                              color: colorScheme.onSurface, height: 1)),
                      const SizedBox(height: 6),
                      Text(
                        locked
                            ? 'Opens at level ${zone.requiredLevel}'
                            : 'Levels ${zone.requiredLevel}-${zone.maxLevel}',
                        style: QvType.small.copyWith(color: muted, height: 1),
                      ),
                    ],
                  ),
                ),
                Icon(
                  locked ? Symbols.lock_rounded : Symbols.chevron_right_rounded,
                  color: muted,
                  size: locked ? 18 : 22,
                  weight: 700,
                  fill: 1,
                ),
                const SizedBox(width: 4),
              ],
            ),
            if (!locked && zone.enemies.isNotEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  children: [
                    for (final enemy in zone.enemies.take(6))
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: QvPixelBox(
                            style: style.withRadius(4),
                            colors: theme.wellColors,
                            kind: QvPixelBoxKind.inset,
                            padding: const EdgeInsets.all(5),
                            child: _EnemyArt(enemy: enemy),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ZoneDetail extends StatelessWidget {
  final QuestZone zone;
  final int number;
  final int level;
  final VoidCallback onBack;

  const _ZoneDetail({
    super.key,
    required this.zone,
    required this.number,
    required this.level,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final boardState = context.watch<QuestBoardCubit>().state.questBoardState;
    final starting = boardState == QuestBoardStates.creatingQuest ||
        boardState == QuestBoardStates.questCreated;
    final failed = boardState == QuestBoardStates.questCreationFailed;

    final String? blocked = level < zone.requiredLevel
        ? 'Opens at level ${zone.requiredLevel}. You are level $level.'
        : zone.enemies.isEmpty
            ? 'Nothing to fight here yet.'
            : null;

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );

    Widget chip(String label, {Color? dot}) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(9, 6, 10, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[
                Container(width: 8, height: 8, color: dot),
                const SizedBox(width: 6),
              ],
              Text(label,
                  style: QvType.small
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ],
          ),
        );

    final floors = zone.minFloors == zone.maxFloors
        ? '${zone.minFloors} ${zone.minFloors == 1 ? 'floor' : 'floors'}'
        : '${zone.minFloors}-${zone.maxFloors} floors';
    final encounters =
        '${_range(zone.minEncountersPerFloor, zone.maxEncountersPerFloor)} '
        'fights${zone.maxFloors > 1 ? ' a floor' : ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: starting ? null : onBack,
            child: SizedBox(
              height: 44,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Symbols.chevron_left_rounded,
                      color: muted, size: 22, weight: 700),
                  Text('All zones',
                      style:
                          QvType.body.copyWith(color: colorScheme.onSurface)),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: QvFadingScrollable(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                QvPixelBox(
                  style: style,
                  colors: theme.surfaceContainerColors,
                  padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + depth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _ZoneEmblem(zone: zone, number: number),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(zone.name,
                                    style: QvType.title.copyWith(
                                        color: colorScheme.onSurface,
                                        height: 1)),
                                const SizedBox(height: 6),
                                Text(
                                  'Levels ${zone.requiredLevel}-${zone.maxLevel}',
                                  style: QvType.small
                                      .copyWith(color: muted, height: 1),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          chip(floors),
                          chip(encounters),
                          if (zone.maxGold > 0)
                            chip('${_range(zone.minGold, zone.maxGold)} gold',
                                dot: GOLD_COLOR),
                          if (zone.experience > 0)
                            chip('${zone.experience} exp', dot: EXP_COLOR),
                        ],
                      ),
                    ],
                  ),
                ),
                if (zone.enemies.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                    child: Text('Nothing is known about this zone yet.',
                        style:
                            QvType.body.copyWith(color: colorScheme.onSurface)),
                  ),
                if (zone.enemies.isNotEmpty) ...[
                  sectionLabel('Enemies and what they drop'),
                  for (final enemy in zone.enemies)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _EnemyRow(enemy: enemy),
                    ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (failed && blocked == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('The quest could not be started. Try again.',
                textAlign: TextAlign.center,
                style: QvType.small.copyWith(color: colorScheme.error)),
          ),
        if (blocked != null)
          QvPixelBox(
            style: style.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
            child: Center(
              child: Text(blocked,
                  textAlign: TextAlign.center,
                  style: QvType.body.copyWith(color: muted)),
            ),
          )
        else
          QvButton(
            width: double.infinity,
            height: 56,
            buttonColor: ButtonColor.primary,
            darkened: starting,
            onTap: starting
                ? null
                : () =>
                    context.read<QuestBoardCubit>().onBeginQuest(context, zone),
            child: Center(
              child: Text('Begin quest',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
      ],
    );
  }
}

class _EnemyRow extends StatelessWidget {
  final EnemyData enemy;

  const _EnemyRow({required this.enemy});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return QvButton(
      buttonColor: ButtonColor.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
      onTap: () => QvEnemyInfoModal.showModal(context, enemy),
      child: Row(
        children: [
          QvCardBorder(
            rarityBorderAssetPath: enemy.rarity.borderAssetPath,
            rarityColors: enemy.rarity.pixelColors,
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(7),
            bgColor: theme.wellColors.main,
            child: _EnemyArt(enemy: enemy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(enemy.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                        width: 8,
                        height: 8,
                        color: enemy.rarity.pixelColors.main),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${_capitalized(enemy.rarity.name)} '
                        '${enemy.enemyType.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: QvType.small.copyWith(color: muted, height: 1),
                      ),
                    ),
                  ],
                ),
                if (enemy.drops.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final drop in enemy.drops)
                        _DropLine(enemy: enemy, drop: drop),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Icon(Symbols.favorite_rounded,
              size: 14, color: HEALTH_COLOR, fill: 1),
          const SizedBox(width: 4),
          Text('${enemy.health}',
              style: QvType.body
                  .copyWith(color: colorScheme.onSurface, height: 1)),
          const SizedBox(width: 6),
          Icon(Symbols.chevron_right_rounded,
              color: muted, size: 22, weight: 700),
        ],
      ),
    );
  }
}

/// One of an enemy's drops, inline on its row: art, name, chance.
class _DropLine extends StatelessWidget {
  final EnemyData enemy;
  final EnemyDropData drop;

  const _DropLine({required this.enemy, required this.drop});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 20,
          height: 20,
          child: Image.asset(
            'images/enemies/drops/${_slug(enemy.name)}-${_slug(drop.itemName)}.png',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.none,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(drop.itemName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: QvType.small
                  .copyWith(color: colorScheme.onSurface, height: 1)),
        ),
        const SizedBox(width: 6),
        Text('${(drop.dropChance * 100).toStringAsFixed(0)}%',
            style: QvType.small.copyWith(color: muted, height: 1)),
      ],
    );
  }
}
