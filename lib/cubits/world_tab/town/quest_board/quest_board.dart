import 'package:flutter/material.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/services/quest_service.dart';
import 'package:questvale/services/reward_service.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/training_setup.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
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

String _range(int min, int max) => min == max ? '$min' : '$min-$max';

/// Each zone's own colour (the middle value of its row in the vault's
/// Color Palette note), behind its emblem on the board.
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

/// The Quest Board. Two steps in one place, like the Forge: the
/// list of zones (what's open, what level each needs, who lives there),
/// then one zone in full (quest length, rewards, each enemy and its drops) with the
/// single Begin quest action pinned at the bottom.
class QuestBoard extends StatefulWidget {
  const QuestBoard({super.key});

  @override
  State<QuestBoard> createState() => _QuestBoardState();
}

class _QuestBoardState extends State<QuestBoard> {
  QuestZone? _zone;

  @override
  Widget build(BuildContext context) {
    final gameData = context.read<GameData>();
    final showDev = context.watch<DeveloperModeCubit>().state &&
        context.watch<ActiveCharacterCubit>().state.activeIsTest;
    final zones = [
      ...gameData.questZones,
      if (showDev) ...gameData.devZones,
    ];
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
              level: level,
              onBack: () => setState(() => _zone = null),
            ),
    );
  }
}

/// The zone's colour as a small raised tile holding its emblem.
class _ZoneEmblem extends StatelessWidget {
  final QuestZone zone;

  const _ZoneEmblem({
    required this.zone,
  });

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final icon = GameIcons.zoneEmblems[zone.id];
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
          child:
              icon == null ? null : QvIcon(icon, size: 32, color: _emblemInk),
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
      // By id, like combat (a name may hold an apostrophe).
      'images/enemies/${enemy.id.toLowerCase()}.png',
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
  final int level;
  final VoidCallback onTap;

  const _ZoneCard({
    required this.zone,
    required this.level,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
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
                _ZoneEmblem(zone: zone),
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
                if (locked)
                  QvIcon(GameIcons.lock, color: muted, size: 16)
                else
                  QvIcon(QvIcons.chevronRight, color: muted, size: 12),
                const SizedBox(width: 4),
              ],
            ),
            if (!locked && zone.shownEnemies.isNotEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Row(
                  children: [
                    for (final enemy in zone.shownEnemies.take(6))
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
  final int level;
  final VoidCallback onBack;

  const _ZoneDetail({
    super.key,
    required this.zone,
    required this.level,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final boardState = context.watch<QuestBoardCubit>().state.questBoardState;
    final starting = boardState == QuestBoardStates.creatingQuest ||
        boardState == QuestBoardStates.questCreated;
    final failed = boardState == QuestBoardStates.questCreationFailed;

    final String? blocked = level < zone.requiredLevel
        ? 'Opens at level ${zone.requiredLevel}. You are level $level.'
        : zone.shownEnemies.isEmpty
            ? 'Nothing to fight here yet.'
            : null;

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );

    Widget chip(String label,
            {QvIconData? icon, Color? iconColor, Widget? leading}) =>
        QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(9, 6, 10, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: 5),
              ] else if (icon != null) ...[
                QvIcon(icon, size: 12, color: iconColor ?? muted),
                const SizedBox(width: 5),
              ],
              Text(label,
                  style: QvType.small
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ],
          ),
        );

    final completionMaterial =
        zone.completionMaterialId == null || zone.completionMaxMaterials <= 0
            ? null
            : context.read<GameData>().materialById(zone.completionMaterialId!);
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
                  QvIcon(QvIcons.chevronLeft, color: muted, size: 12),
                  const SizedBox(width: 6),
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
                          _ZoneEmblem(zone: zone),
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
                        ],
                      ),
                      // The zone's modifier, on every room (B11).
                      if (zone.modifier != null) ...[
                        const SizedBox(height: 12),
                        Text('Modifier',
                            style:
                                QvType.small.copyWith(color: muted, height: 1)),
                        const SizedBox(height: 6),
                        chip(zone.modifier!.name),
                        const SizedBox(height: 6),
                        Text(zone.modifier!.description,
                            style: QvType.small
                                .copyWith(color: muted, height: 1.1)),
                      ],
                      // The completion bonus only, paid for a full clear;
                      // enemy rewards come on top and aren't counted here.
                      // One label covers the row so each chip stays short.
                      if (zone.completionMaxGold > 0 ||
                          zone.completionExp > 0 ||
                          completionMaterial != null) ...[
                        const SizedBox(height: 12),
                        Text('Clear reward',
                            style:
                                QvType.small.copyWith(color: muted, height: 1)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (zone.completionMaxGold > 0)
                              chip(
                                  '${_range(zone.completionMinGold, zone.completionMaxGold)} gold',
                                  icon: GameIcons.goldCoin,
                                  iconColor: goldIconColor(context)),
                            if (zone.completionExp > 0)
                              chip('${zone.completionExp} exp',
                                  icon: GameIcons.star,
                                  iconColor: goldIconColor(context)),
                            if (completionMaterial != null)
                              chip(
                                  '${_range(zone.completionMinMaterials, zone.completionMaxMaterials)} '
                                  '${completionMaterial.name}',
                                  leading: Image.asset(completionMaterial.image,
                                      width: 16,
                                      height: 16,
                                      filterQuality: FilterQuality.none,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox(width: 16))),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (zone.shownEnemies.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                    child: Text('Nothing is known about this zone yet.',
                        style:
                            QvType.body.copyWith(color: colorScheme.onSurface)),
                  ),
                // The developer Room Tour: its rooms in order, then the
                // enemies it fights.
                if (zone.scriptedRooms.isNotEmpty) ...[
                  sectionLabel('Rooms, in order'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < zone.scriptedRooms.length; i++)
                        QvInfoChip(
                            label:
                                '${i + 1}. ${_roomLabel(zone.scriptedRooms[i])}'),
                    ],
                  ),
                ],
                if (zone.isDev && zone.scriptedRooms.isEmpty)
                  TrainingSetup(zone: zone)
                else if (zone.shownEnemies.isNotEmpty) ...[
                  sectionLabel('Enemies and what they drop'),
                  for (final enemy in zone.shownEnemies)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _EnemyRow(enemy: enemy, zoneTier: zone.tier),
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
  final int zoneTier;

  const _EnemyRow({required this.enemy, required this.zoneTier});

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
                        '${enemy.enemyType.name}'
                        '${enemy.role.label == null ? '' : ' · ${enemy.role.label}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: QvType.small.copyWith(color: muted, height: 1),
                      ),
                    ),
                  ],
                ),
                // A boss room always pays an item (vault: Equipment/
                // Overview, "Boss loot").
                if (enemy.role.isBoss) ...[
                  const SizedBox(height: 8),
                  Text(
                      enemy.role == EnemyRole.boss
                          ? 'Always drops gear, Uncommon or better'
                          : 'Always drops gear',
                      style: QvType.small.copyWith(color: muted, height: 1)),
                ],
                if (enemy.drops.isNotEmpty ||
                    RewardService.runeChanceFor(enemy) > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final drop in enemy.drops) _DropLine(drop: drop),
                      // Runes and Rune Dust (C5).
                      if (RewardService.runeChanceFor(enemy) > 0)
                        _RuneDropLine(
                            label: 'Rune',
                            value:
                                '${(RewardService.runeChanceFor(enemy) * 100).round()}%'),
                      if (RewardService.runeDustFor(enemy, zoneTier) > 0)
                        _RuneDropLine(
                            label: 'Rune Dust',
                            value:
                                'x${RewardService.runeDustFor(enemy, zoneTier)}'),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const QvIcon(GameIcons.heart, size: 12, color: HEALTH_COLOR),
          const SizedBox(width: 4),
          Text('${enemy.health}',
              style: QvType.body
                  .copyWith(color: colorScheme.onSurface, height: 1)),
          const SizedBox(width: 6),
          QvIcon(QvIcons.chevronRight, color: muted, size: 12),
        ],
      ),
    );
  }
}

/// A drop's chance ("30%"), or its count when it always drops ("x4",
/// "x2–3": a boss's herbs, C3).
String dropChanceLabel(EnemyDropData drop) {
  if (drop.dropChance < 1) {
    return '${(drop.dropChance * 100).toStringAsFixed(0)}%';
  }
  return drop.quantityMax > drop.quantityMin
      ? 'x${drop.quantityMin}–${drop.quantityMax}'
      : 'x${drop.quantityMin}';
}

/// One of an enemy's drops, inline on its row: art, name, chance.
class _DropLine extends StatelessWidget {
  final EnemyDropData drop;

  const _DropLine({required this.drop});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final material = drop.material;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 20,
          height: 20,
          child: material == null
              ? Center(
                  child: QvIcon(GameIcons.slotWeapon, size: 16, color: muted))
              : Image.asset(
                  material.image,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.none,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(material?.name ?? 'Gear',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: QvType.small
                  .copyWith(color: colorScheme.onSurface, height: 1)),
        ),
        const SizedBox(width: 6),
        Text(dropChanceLabel(drop),
            style: QvType.small.copyWith(color: muted, height: 1)),
      ],
    );
  }
}

/// A rune or Rune Dust drop on an enemy's row: the rune icon, a name and
/// a chance or amount.
class _RuneDropLine extends StatelessWidget {
  final String label;
  final String value;

  const _RuneDropLine({required this.label, required this.value});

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
          child: Center(child: QvIcon(GameIcons.rune, size: 16, color: muted)),
        ),
        const SizedBox(width: 6),
        Text(label,
            style:
                QvType.small.copyWith(color: colorScheme.onSurface, height: 1)),
        const SizedBox(width: 6),
        Text(value, style: QvType.small.copyWith(color: muted, height: 1)),
      ],
    );
  }
}

// A Room Tour room's name: an EncounterType's label, or "Elite fight".
String _roomLabel(String room) => room == QuestService.eliteRoom
    ? 'Elite fight'
    : EncounterType.values.byName(room).label;
