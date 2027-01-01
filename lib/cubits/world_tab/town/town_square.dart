import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:questvale/cubits/achievements/achievements_page.dart';
import 'package:questvale/widgets/qv_pixel_art.dart';
import 'package:flutter/material.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/widgets/qv_equipment_art.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/equipment_slot_sheet.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_page.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board_page.dart';
import 'package:questvale/cubits/world_tab/town/skill_slot_sheet.dart';
import 'package:questvale/cubits/world_tab/town/skills_row.dart';
import 'package:questvale/cubits/world_tab/town/shop/shop_page.dart';
import 'package:questvale/cubits/world_tab/town/runesmith/runesmith_page.dart';
import 'package:questvale/cubits/world_tab/town/lab/lab_page.dart';
import 'package:questvale/cubits/world_tab/town/town_visit_sheet.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_skill_button.dart';
import 'package:questvale/cubits/world_tab/potions/potion_loadout.dart';
import 'package:questvale/cubits/world_tab/potions/potions_sheet.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:sqflite/sqflite.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Town Square's page: character, Quest Board, destinations, skills,
/// equipment and potions.
class TownSquare extends StatelessWidget {
  const TownSquare({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final character = context.watch<PlayerCubit>().state.character;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Column(
        children: [
          const QvAppBar(title: 'Town Square'),
          Expanded(
            child: QvFadingScrollable(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                children: [
                  const _CharacterCard(),
                  const SizedBox(height: 10),
                  const _QuestBoardButton(),
                  const _SectionLabel('Town'),
                  const _DestinationsGrid(),
                  _SectionLabel(
                    'Skills',
                    actionLabel: 'Skill tree',
                    onAction: () => showSkillsSheet(context),
                  ),
                  const _SkillsCard(),
                  const _SectionLabel('Equipment'),
                  if (character != null) _EquipmentCard(character: character),
                  const _SectionLabel('Potions'),
                  const _PotionsCard(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Muted label above a card, with an optional text action on the right.
class _SectionLabel extends StatelessWidget {
  final String label;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _SectionLabel(this.label, {this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 0, 0),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: QvType.body.copyWith(color: muted)),
            ),
            if (actionLabel != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      Text(actionLabel!,
                          style: QvType.body
                              .copyWith(color: colorScheme.onSurface)),
                      const SizedBox(width: 6),
                      QvIcon(QvIcons.chevronRight, color: muted, size: 12),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A raised card in the card colour.
class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  static const padding = EdgeInsets.all(12);

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    return QvPixelBox(
      style: style,
      colors: theme.surfaceContainerColors,
      padding: padding.copyWith(bottom: padding.bottom + depth),
      child: child,
    );
  }
}

/// A recessed well in the page colour.
class _Well extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double? width;
  final double? height;

  const _Well({
    required this.child,
    this.padding = EdgeInsets.zero,
    this.width,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return SizedBox(
      width: width,
      height: height,
      child: QvPixelBox(
        style: style.withRadius(5),
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        padding: padding,
        child: child,
      ),
    );
  }
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final playerState = context.watch<PlayerCubit>().state;
    final character = playerState.character;
    final stats = playerState.playerCombatStats;
    if (character == null || stats == null) return const SizedBox.shrink();
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);

    Widget stat(String label, String value) => Expanded(
          child: _Well(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(value,
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1)),
                const SizedBox(height: 4),
                Text(label,
                    style: QvType.small.copyWith(color: muted, height: 1)),
              ],
            ),
          ),
        );

    return _Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _Well(
                width: 64,
                height: 64,
                padding: const EdgeInsets.all(6),
                child: Image.asset(
                  characterSpriteAsset(
                      character.characterClass, character.equippedWeapon?.type),
                  filterQuality: FilterQuality.none,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      character.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          QvType.title.copyWith(color: colorScheme.onSurface),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'LVL ${character.level} '
                      '${_capitalized(character.characterClass.name)}',
                      style: QvType.body.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 8,
            children: [
              stat('Attack', stats.physicalAttackPower.round().toString()),
              stat('Armor', stats.armor.round().toString()),
              stat('Health', '${stats.maxHealth}'),
              stat('Crit', '${(stats.critChance * 100).round()}%'),
            ],
          ),
        ],
      ),
    );
  }
}

/// The page's one primary action: go again.
class _QuestBoardButton extends StatelessWidget {
  const _QuestBoardButton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return QvButton(
      buttonColor: ButtonColor.primary,
      height: 64,
      onTap: () => TownVisitSheet.showModal(
        context,
        title: 'Quest Board',
        icon: GameIcons.scroll,
        body: const QuestBoardPage(),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          QvIcon(GameIcons.scroll, size: 32, color: colorScheme.onPrimary),
          const SizedBox(width: 10),
          Text('Quest Board',
              style: QvType.title.copyWith(color: colorScheme.onPrimary)),
        ],
      ),
    );
  }
}

class _Destination {
  final String title;
  final QvIconData icon;
  final int requiredLevel;
  final Widget? body;
  // Its art header, once drawn (QUES-15); a place without one keeps the
  // plain header.
  final String? headerArt;
  // Shows the achievements "New" dot (the Guild Hall).
  final bool newDot;

  const _Destination(this.title, this.icon,
      {this.requiredLevel = 0, this.body, this.headerArt, this.newDot = false});
}

/// The six other destinations as compact tiles, three to a row. A locked
/// one is dimmed and shows the level that opens it.
class _DestinationsGrid extends StatelessWidget {
  const _DestinationsGrid();

  static const _destinations = [
    _Destination('Shop', GameIcons.coins,
        body: ShopPage(), headerArt: 'images/headers/shop.png'),
    // Achievements until B13 adds guild quests beside them (C13).
    _Destination('Guild Hall', GameIcons.letter,
        body: AchievementsPage(), newDot: true),
    _Destination('Forge', GameIcons.anvil,
        requiredLevel: 10,
        body: ForgePage(),
        headerArt: 'images/headers/forge.png'),
    _Destination('Lab', GameIcons.potion,
        requiredLevel: 20,
        body: LabPage(),
        headerArt: 'images/headers/lab.png'),
    _Destination('Runesmith', GameIcons.rune,
        requiredLevel: 40,
        body: RunesmithPage(),
        headerArt: 'images/headers/runesmith.png'),
    _Destination('Reliquary', GameIcons.artifact, requiredLevel: 80),
  ];

  @override
  Widget build(BuildContext context) {
    final level = context.watch<PlayerCubit>().state.character?.level ?? 0;
    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 8.0;
      final width = (constraints.maxWidth - spacing * 2) / 3;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final d in _destinations)
            SizedBox(
              width: width,
              child: _DestinationTile(
                destination: d,
                unlocked: level >= d.requiredLevel,
              ),
            ),
        ],
      );
    });
  }
}

class _DestinationTile extends StatelessWidget {
  final _Destination destination;
  final bool unlocked;

  const _DestinationTile({required this.destination, required this.unlocked});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final d = destination;
    return Opacity(
      opacity: unlocked ? 1 : 0.5,
      child: QvButton(
        buttonColor: ButtonColor.surfaceContainer,
        height: 96,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        onTap: () => d.body == null
            ? showComingSoonSheet(
                context,
                title: d.title,
                icon: d.icon,
                note: unlocked ? null : 'Opens at level ${d.requiredLevel}.',
              )
            // A built building above the player's level stays shut (C5:
            // the Forge and Runesmith opened at any level before).
            : !unlocked
                ? showShortSheet(
                    context,
                    title: d.title,
                    icon: d.icon,
                    lines: [
                      'Opens at level ${d.requiredLevel}. You are level '
                          '${context.read<PlayerCubit>().state.character?.level ?? 1}.',
                    ],
                  )
                : TownVisitSheet.showModal(
                    context,
                    title: d.title,
                    icon: d.icon,
                    body: d.body!,
                    headerArt: d.headerArt,
                  ),
        child: Stack(children: [
          if (d.newDot && unlocked)
            Positioned(
              top: 8,
              right: 4,
              child: BlocBuilder<AchievementCubit, AchievementState>(
                buildWhen: (a, b) => a.hasUnseen != b.hasUnseen,
                builder: (context, state) =>
                    state.hasUnseen ? const NewDot() : const SizedBox.shrink(),
              ),
            ),
          Center(
              child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              QvIcon(d.icon, size: 32, color: colorScheme.onSurface),
              const SizedBox(height: 6),
              Text(
                d.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1),
              ),
              if (!unlocked) ...[
                const SizedBox(height: 3),
                Text(
                  'LVL ${d.requiredLevel}',
                  style: QvType.small
                      .copyWith(color: colorScheme.onSurface, height: 1),
                ),
              ],
            ],
          )),
        ]),
      ),
    );
  }
}

/// A short sheet for anything not built yet: sized to its content rather
/// than a near-full-height sheet holding one line.
Future<void> showComingSoonSheet(
  BuildContext context, {
  required String title,
  QvIconData? icon,
  String? note,
}) =>
    showShortSheet(
      context,
      title: title,
      icon: icon,
      lines: ['Coming soon.', if (note != null) note],
    );

/// A sheet only as tall as the line or two it has to say.
Future<void> showShortSheet(
  BuildContext context, {
  required String title,
  required List<String> lines,
  QvIconData? icon,
}) {
  return showNavAwareModalSheet<void>(
    context,
    builder: (context) {
      final colorScheme = Theme.of(context).colorScheme;
      final muted = colorScheme.onSurface.withValues(alpha: 0.6);
      return QvBackground(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvSheetHeader(
                title: title,
                leading: icon == null
                    ? null
                    : QvIcon(icon, size: 32, color: colorScheme.onSurface),
              ),
              for (int i = 0; i < lines.length; i++) ...[
                if (i > 0) const SizedBox(height: 4),
                Text(lines[i], style: QvType.body.copyWith(color: muted)),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
}

/// The five-slot active skill loadout. Each slot opens its own picker.
class _SkillsCard extends StatelessWidget {
  const _SkillsCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final playerSkills = context.watch<PlayerCubit>().state.playerSkills;
    final List<BaseActiveSkill?> slots = [
      playerSkills?.activeSkillSlot1,
      playerSkills?.activeSkillSlot2,
      playerSkills?.activeSkillSlot3,
      playerSkills?.activeSkillSlot4,
      playerSkills?.activeSkillSlot5,
    ];
    return _Card(
      child: LayoutBuilder(builder: (context, constraints) {
        const spacing = 8.0;
        final size = (constraints.maxWidth - spacing * 4) / 5;
        return Row(
          spacing: spacing,
          children: [
            for (var i = 0; i < slots.length; i++)
              if (slots[i] == null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showSkillSlotSheet(context, slotNumber: i + 1),
                  child: _Well(
                    width: size,
                    height: size,
                    child: Center(
                      child: QvIcon(
                        QvIcons.plus,
                        size: 16,
                        color: colorScheme.onSurface.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                )
              else
                QvSkillButton(
                  width: size,
                  height: size,
                  skillIconPath: slots[i]!.data.iconPath,
                  skillButtonColor: slots[i]!.data.buttonColor,
                  mastered: slots[i]!.isMastered,
                  onTap: () => showSkillSlotSheet(context, slotNumber: i + 1),
                ),
          ],
        );
      }),
    );
  }
}

/// Every equipment slot in one card: weapon and artifact as a wide pair on
/// top, the seven armour and jewellery slots below. An empty slot names
/// itself so it's clear what goes there.
class _EquipmentCard extends StatelessWidget {
  final Character character;

  const _EquipmentCard({required this.character});

  @override
  Widget build(BuildContext context) {
    final cls = character.characterClass;
    return _Card(
      child: LayoutBuilder(builder: (context, constraints) {
        const spacing = 8.0;
        const height = 68.0;
        final half = (constraints.maxWidth - spacing) / 2;
        final quarter = (constraints.maxWidth - spacing * 3) / 4;
        Widget slot(double width, String label, QvIconData emptyIcon,
                EquipmentSlot slot, Equipment? equipment,
                {int? ringSlot}) =>
            _EquipmentSlotBox(
              width: width,
              height: height,
              label: label,
              emptyIcon: emptyIcon,
              iconPath: equipment?.iconPath(cls),
              fallbackIconPath: equipment?.iconPathAt(cls, 1),
              rarity: equipment?.rarity,
              onTap: () => showEquipmentSlotSheet(context,
                  slot: slot, label: label, ringSlot: ringSlot),
            );
        return Column(
          spacing: spacing,
          children: [
            Row(
              spacing: spacing,
              children: [
                slot(half, 'Weapon', GameIcons.slotWeaponFor(cls),
                    EquipmentSlot.weapon, character.equippedWeapon),
                _EquipmentSlotBox(
                  width: half,
                  height: height,
                  label: 'Artifact',
                  emptyIcon: GameIcons.slotArtifact,
                  dimmed: true,
                  onTap: () => showComingSoonSheet(context, title: 'Artifact'),
                ),
              ],
            ),
            Row(
              spacing: spacing,
              children: [
                slot(quarter, 'Helmet', GameIcons.slotHelmetFor(cls),
                    EquipmentSlot.head, character.equippedHelmet),
                slot(quarter, 'Chest', GameIcons.slotChestFor(cls),
                    EquipmentSlot.body, character.equippedChestplate),
                slot(quarter, 'Gloves', GameIcons.slotGloves,
                    EquipmentSlot.hands, character.equippedGloves),
                slot(quarter, 'Boots', GameIcons.slotBoots, EquipmentSlot.feet,
                    character.equippedBoots),
              ],
            ),
            Row(
              spacing: spacing,
              children: [
                slot(quarter, 'Amulet', GameIcons.slotAmulet,
                    EquipmentSlot.neck, character.equippedAmulet),
                slot(quarter, 'Ring', GameIcons.slotRing, EquipmentSlot.ring,
                    character.equippedRing1,
                    ringSlot: 1),
                slot(quarter, 'Ring', GameIcons.slotRing, EquipmentSlot.ring,
                    character.equippedRing2,
                    ringSlot: 2),
              ],
            ),
          ],
        );
      }),
    );
  }
}

/// One equipment slot: the item's art in a rarity frame when filled, a
/// recessed well naming the slot when empty.
class _EquipmentSlotBox extends StatelessWidget {
  final double width;
  final double height;
  final String label;
  final QvIconData emptyIcon;
  final String? iconPath;
  final String? fallbackIconPath;
  final Rarity? rarity;
  final bool dimmed;
  final VoidCallback onTap;

  const _EquipmentSlotBox({
    required this.width,
    required this.height,
    required this.label,
    required this.emptyIcon,
    required this.onTap,
    this.iconPath,
    this.fallbackIconPath,
    this.rarity,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final Widget box;
    if (iconPath != null && rarity != null) {
      box = QvCardBorder(
        width: width,
        height: height,
        rarityColors: rarity!.pixelColors,
        bgColor: theme.wellColors.main,
        padding: const EdgeInsets.all(10),
        child: QvEquipmentArt(path: iconPath!, fallbackPath: fallbackIconPath),
      );
    } else {
      // The wide pair has room for its name beside the icon; the rest put it
      // underneath.
      final wide = width > height * 1.5;
      box = _Well(
        width: width,
        height: height,
        child: Center(
          child: Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            spacing: wide ? 10 : 4,
            children: [
              QvIcon(
                emptyIcon,
                size: 32,
                color: colorScheme.onSurface.withValues(alpha: 0.35),
              ),
              Text(
                dimmed ? '$label\nComing soon' : label,
                style: QvType.small.copyWith(
                  color: colorScheme.onSurface.withValues(alpha: 0.45),
                  height: wide ? 1.3 : 1,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: box,
    );
  }
}

/// The Health Flask (vault: Potions/Overview; C3): its tier and charges,
/// opening the Potions sheet. Misc potions join this card with the Lab.
class _PotionsCard extends StatelessWidget {
  const _PotionsCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final characterId = context.watch<PlayerCubit>().state.character?.id;
    final flaskCard = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showPotionsSheet(context),
      child: _Card(
        child: FutureBuilder<int>(
          key: ValueKey(characterId),
          future: characterId == null
              ? Future.value(1)
              : PotionRepository(db: context.read<Database>())
                  .getFlaskTier(characterId),
          builder: (context, snapshot) {
            final flask = HealthFlask.ofTier(snapshot.data ?? 1);
            return Row(
              children: [
                _Well(
                  width: 52,
                  height: 52,
                  child: Center(
                    child: QvPixelArt.item(flask.artPath,
                        orElse: (_) => Center(
                            child: QvIcon(GameIcons.potion,
                                size: 32, color: HEALTH_COLOR))),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Health Flask',
                          style: QvType.body.copyWith(
                              color: colorScheme.onSurface, height: 1.1)),
                      Text(flaskSummary(flask),
                          style:
                              QvType.small.copyWith(color: muted, height: 1.1)),
                    ],
                  ),
                ),
                FlaskCharges(left: flask.charges, of: flask.charges),
              ],
            );
          },
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        flaskCard,
        const SizedBox(height: 8),
        const _Card(child: PotionLoadoutRow()),
      ],
    );
  }
}
