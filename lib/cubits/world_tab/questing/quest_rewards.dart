import 'dart:ui' as ui;

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_loot/quest_loot_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_loot/quest_loot_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_loot_rows.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/data/models/encounter.dart';
import 'package:questvale/data/models/encounter_reward.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:questvale/services/status_effect_service.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:sqflite/sqflite.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// The player's sprite: Medium, 2pt per art pixel, holding the equipped
/// weapon's type (vault: Bubble Style, "Game Art Scale").
class QuestPlayerSprite extends StatelessWidget {
  const QuestPlayerSprite({super.key});

  @override
  Widget build(BuildContext context) {
    final character = context.select((PlayerCubit c) => c.state.character);
    return SceneSprite(
      asset: character == null
          ? placeholderCharacterAsset
          : characterSpriteAsset(
              character.characterClass, character.equippedWeapon?.type),
      fallbacks: const [placeholderCharacterAsset],
      size: SpriteSize.medium,
    );
  }
}

/// The scene once a fight is won: the player where they stood.
class VictoryScene extends StatelessWidget {
  const VictoryScene({super.key});

  @override
  Widget build(BuildContext context) {
    return const SceneStage(player: QuestPlayerSprite());
  }
}

/// A chest standing in the scene across from the player. It glows in its
/// rarity's colour; opening lifts the lid where it stands, and stays open
/// while the rewards panel shows what was inside.
class ChestScene extends StatelessWidget {
  final Rarity rarity;
  final bool opened;
  final VoidCallback onOpen;

  const ChestScene({
    super.key,
    required this.rarity,
    required this.opened,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();

    return SceneStage(
      player: const QuestPlayerSprite(),
      objectSize: SpriteSize.small,
      object: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: opened ? null : onOpen,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: opened ? 1 : 0),
            duration: ChestOpening.duration,
            builder: (context, t, _) {
              final opening = ChestOpening(t);
              return CustomPaint(
                painter: _GlowPainter(
                  color: rarity.pixelColors.light,
                  // A common chest has none, so any glow means
                  // something better. It flares as the chest swaps open.
                  strength: rarity == Rarity.common ? 0 : opening.glow,
                ),
                child: _Chest(opening: opening),
              );
            },
          ),
        ),
      ),
      objectBelow: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: opened ? null : onOpen,
        child: QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceColors,
          compact: true,
          padding: EdgeInsets.fromLTRB(10, 6, 11, 6 + depth),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, color: rarity.pixelColors.main),
              const SizedBox(width: 6),
              Text(_capitalized(rarity.name),
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A Shrine, Campfire or Stranded Merchant standing across from the player, its name on a
/// chip under it (vault: Quests/Overview, "Shrine Room" and "Campfire").
/// Placeholder pixel art until QUES-15.
class RoomScene extends StatelessWidget {
  final EncounterType type;

  const RoomScene({super.key, required this.type});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final image = type.isShrineEncounter()
        ? 'images/rooms/shrine.png'
        : type.isMerchantEncounter()
            ? 'images/rooms/merchant.png'
            : 'images/rooms/campfire.png';
    // Shrine and Campfire are Medium scene art; the Merchant stands like
    // a player character.
    return SceneStage(
      player: const QuestPlayerSprite(),
      objectSize: SpriteSize.medium,
      object: SceneSprite(asset: image, size: SpriteSize.medium),
      objectBelow: QvPixelBox(
        style: style.withRadius(5),
        colors: theme.surfaceColors,
        compact: true,
        padding: EdgeInsets.fromLTRB(10, 6, 11, 6 + depth),
        child: Text(type.label,
            style:
                QvType.body.copyWith(color: colorScheme.onSurface, height: 1)),
      ),
    );
  }
}

/// After a Shrine, Campfire or Stranded Merchant: what it did, in one muted line, and the way
/// on. Shrines and Campfires pay nothing, so there's no reward to show.
class QuestRoomDonePanel extends StatefulWidget {
  final Encounter encounter;
  final bool isLastEncounter;

  const QuestRoomDonePanel({
    super.key,
    required this.encounter,
    required this.isLastEncounter,
  });

  @override
  State<QuestRoomDonePanel> createState() => _QuestRoomDonePanelState();
}

class _QuestRoomDonePanelState extends State<QuestRoomDonePanel> {
  ShrineBlessing? _blessing;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    if (widget.encounter.encounterType.isShrineEncounter()) _load();
  }

  Future<void> _load() async {
    final characterId =
        context.read<QuestEncounterCubit>().state.quest.characterId;
    final blessing = await StatusEffectService(db: context.read<Database>())
        .blessingOf(characterId);
    if (mounted) setState(() => _blessing = blessing);
  }

  Future<void> _next() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await context.read<QuestEncounterCubit>().nextEncounter();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isShrine = widget.encounter.encounterType.isShrineEncounter();
    final blessing = _blessing;
    final isMerchant = widget.encounter.encounterType.isMerchantEncounter();
    final title = isShrine
        ? (blessing == null ? 'Blessed' : 'Blessed: ${blessing.label}')
        : isMerchant
            ? 'Moved on'
            : 'Rested';
    final line = isShrine
        ? (blessing == null
            ? ''
            : '${blessing.effect} for your next ${ShrineBlessing.fights} fights.')
        : isMerchant
            ? 'The merchant packs up and is gone. Anything you bought is in '
                'your bag.'
            : 'Healed half your health. Every cooldown is ready, and your flask is full.';
    return _RiseIn(
      child: QvBackground(
        width: double.infinity,
        type: QvBackgroundType.surfaceNoBottom,
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: QvType.title
                    .copyWith(color: colorScheme.onSurface, height: 1)),
            const SizedBox(height: 6),
            Text(line,
                style: QvType.body.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                    height: 1.1)),
            const SizedBox(height: 12),
            QvButton(
              width: double.infinity,
              height: 56,
              buttonColor: ButtonColor.primary,
              darkened: _leaving,
              onTap: _leaving ? null : _next,
              child: Center(
                child: Text(
                    widget.isLastEncounter ? 'Finish quest' : 'Next encounter',
                    style: QvType.title.copyWith(color: colorScheme.onPrimary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The chest's two beats (vault: Bubble Style, "Small items and scene
/// objects"): over the first part of [t] the closed lid lifts a few art
/// pixels off its base over a strip of light, then the sprite swaps to the
/// open chest as the glow flares.
class ChestOpening {
  /// How long the whole opening takes.
  static const Duration duration = Duration(milliseconds: 600);

  /// The share of [duration] the lid spends lifting before the swap.
  static const double swapAt = 0.55;

  /// How high the lid lifts, in art pixels.
  static const int maxLift = 3;

  /// 0 (closed) to 1 (open).
  final double t;

  const ChestOpening(this.t);

  /// True once the open sprite shows.
  bool get swapped => t >= swapAt;

  /// The lid's lift in whole art pixels, eased out; 0 once swapped.
  int get lift {
    if (t <= 0 || swapped) return 0;
    return (Curves.easeOut.transform(t / swapAt) * maxLift).round();
  }

  /// The rarity glow's strength: steady while closed, full once open.
  double get glow => swapped ? 1 : 0.7;
}

/// The chest sprite, closed or open (QUES-15). While the lid lifts, the
/// closed sprite is cut at its seam: the row where lid and base meet.
class _Chest extends StatelessWidget {
  final ChestOpening opening;

  const _Chest({required this.opening});

  static const String closedAsset = 'images/rooms/chest-closed.png';
  static const String openAsset = 'images/rooms/chest-open.png';

  /// The closed sprite's seam, in art pixels from the top of its canvas.
  /// Delivered with the art (vault: Art Generation Guide, "The chest").
  /// The placeholder is a 16px icon whose lid is its top 8 rows.
  static const int seamRow = 8;

  @override
  Widget build(BuildContext context) {
    return ResolvedAssetImage(
      asset: closedAsset,
      builder: (context, closed) {
        if (closed == null) return const SizedBox.shrink();
        const px = SceneArt.scale;
        final width = closed.width * px;
        final height = closed.height * px;
        final seam = seamRow * px;
        Widget sprite(ui.Image image) => RawImage(
              image: image,
              width: width,
              height: height,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.none,
            );
        // The open sprite once it's time to swap; until it's drawn, the
        // closed lid stays lifted instead.
        if (opening.swapped) {
          return ResolvedAssetImage(
            asset: openAsset,
            builder: (context, open) => SizedBox(
              width: width,
              height: height,
              child: open != null
                  ? sprite(open)
                  : _lifted(sprite(closed), width, height, seam,
                      ChestOpening.maxLift * px),
            ),
          );
        }
        return SizedBox(
          width: width,
          height: height,
          child:
              _lifted(sprite(closed), width, height, seam, opening.lift * px),
        );
      },
    );
  }

  // [sprite] cut at [seam], its lid raised by [lift] points over a strip
  // of light.
  Widget _lifted(
      Widget sprite, double width, double height, double seam, double lift) {
    const px = SceneArt.scale;
    if (lift == 0) return sprite;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: px * 2,
          right: px * 2,
          top: seam - lift - px,
          height: lift + px * 2,
          child: Container(color: const Color(0xFFFFE99C)),
        ),
        Positioned(
          left: 0,
          bottom: 0,
          width: width,
          height: height - seam,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.bottomCenter,
              maxHeight: height,
              minHeight: height,
              child: sprite,
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: -lift,
          width: width,
          height: seam,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topCenter,
              maxHeight: height,
              minHeight: height,
              child: sprite,
            ),
          ),
        ),
      ],
    );
  }
}

/// A soft round glow in stepped pixel blocks rather than a smooth gradient.
class _GlowPainter extends CustomPainter {
  final Color color;
  final double strength;

  const _GlowPainter({required this.color, required this.strength});

  @override
  void paint(Canvas canvas, Size size) {
    if (strength == 0) return;
    const block = 4.0;
    final center = size.center(Offset.zero);
    final radius = size.width * 0.95;
    final steps = (radius / block).ceil();
    for (int y = -steps; y < steps; y++) {
      for (int x = -steps; x < steps; x++) {
        final d = math.sqrt(math.pow(x + 0.5, 2) + math.pow(y + 0.5, 2)) *
            block /
            radius;
        if (d >= 1) continue;
        final band = ((1 - d) * 4).ceil() / 4;
        canvas.drawRect(
          Rect.fromLTWH(
              center.dx + x * block, center.dy + y * block, block, block),
          Paint()
            ..isAntiAlias = false
            ..color = color.withValues(alpha: 0.95 * band * strength),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.color != color || old.strength != strength;
}

/// Slides its child up from the bottom edge when it first appears.
class _RiseIn extends StatelessWidget {
  final Widget child;

  const _RiseIn({required this.child});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) =>
            FractionalTranslation(translation: Offset(0, t), child: child),
        child: child,
      );
}

/// What a fight or a chest gave, in the bottom panel's place: sized to
/// what dropped, with the scene still showing above it.
class QuestRewardsPanel extends StatefulWidget {
  final Encounter encounter;
  final bool isLastEncounter;

  const QuestRewardsPanel({
    super.key,
    required this.encounter,
    required this.isLastEncounter,
  });

  @override
  State<QuestRewardsPanel> createState() => _QuestRewardsPanelState();
}

class _QuestRewardsPanelState extends State<QuestRewardsPanel> {
  EncounterReward? _reward;
  int _levelsGained = 0;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = EncounterRepository(db: context.read<Database>());
    final playerCubit = context.read<PlayerCubit>();
    final reward =
        await repository.getEncounterRewardByEncounterId(widget.encounter.id);
    // The reward is already on the character; refresh first so the level
    // check isn't made against the numbers from before it.
    await playerCubit.loadCharacter();
    final character = playerCubit.state.character;
    if (!mounted || reward == null) return;
    setState(() {
      _reward = reward;
      _levelsGained =
          character == null ? 0 : levelsGainedFrom(character, reward.xp);
    });
  }

  Future<void> _next() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await context.read<QuestEncounterCubit>().nextEncounter();
  }

  @override
  Widget build(BuildContext context) {
    final reward = _reward;
    if (reward == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final level = context.watch<PlayerCubit>().state.character?.level;
    final isChest = widget.encounter.encounterType.isChestEncounter();

    return _RiseIn(
      child: QvBackground(
        width: double.infinity,
        type: QvBackgroundType.surfaceNoBottom,
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  isChest
                      ? 'Chest opened'
                      : widget.encounter.encounterType ==
                              EncounterType.finalBoss
                          ? 'Boss defeated'
                          : widget.encounter.encounterType ==
                                  EncounterType.miniBoss
                              ? 'Mini-boss defeated'
                              : 'Fight won',
                  style: QvType.title
                      .copyWith(color: colorScheme.onSurface, height: 1)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  QuestFactChip('+${reward.gold} gold',
                      icon: GameIcons.goldCoin,
                      iconColor: goldIconColor(context)),
                  if (reward.xp > 0)
                    QuestFactChip('+${reward.xp} exp',
                        icon: GameIcons.star,
                        iconColor: goldIconColor(context)),
                  if (_levelsGained > 0) LevelUpChip(level: level),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (reward.materialRewards.isNotEmpty) ...[
                        QuestMaterialList(materials: reward.materialRewards),
                        if (reward.equipmentRewards.isNotEmpty ||
                            reward.runeRewards.isNotEmpty)
                          const SizedBox(height: 12),
                      ],
                      if (reward.runeRewards.isNotEmpty) ...[
                        QuestRuneList(runes: reward.runeRewards),
                        if (reward.equipmentRewards.isNotEmpty)
                          const SizedBox(height: 12),
                      ],
                      QuestLootList(equipment: reward.equipmentRewards),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              QvButton(
                width: double.infinity,
                height: 56,
                buttonColor: ButtonColor.primary,
                darkened: _leaving,
                onTap: _leaving ? null : _next,
                child: Center(
                  child: Text(
                      widget.isLastEncounter
                          ? 'Finish quest'
                          : 'Next encounter',
                      style:
                          QvType.title.copyWith(color: colorScheme.onPrimary)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LevelUpChip extends StatelessWidget {
  final int? level;

  const LevelUpChip({super.key, required this.level});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.primaryColors,
      compact: true,
      padding: const EdgeInsets.fromLTRB(10, 6, 11, 8),
      child: Text(level == null ? 'Level up!' : 'Level up! Now $level',
          style: QvType.body.copyWith(color: colorScheme.onPrimary, height: 1)),
    );
  }
}

/// The end of a quest: the one full-height page in the flow. Totals and
/// exp progress stay put at the top, loot scrolls, the way home is pinned.
class QuestSummaryPanel extends StatefulWidget {
  final Quest quest;
  final String zoneName;

  const QuestSummaryPanel({
    super.key,
    required this.quest,
    required this.zoneName,
  });

  @override
  State<QuestSummaryPanel> createState() => _QuestSummaryPanelState();
}

class _QuestSummaryPanelState extends State<QuestSummaryPanel> {
  bool _leaving = false;
  // What killed the player ("Killed by Bog Rat · Fire 34"), from the lost
  // fight's events, which last until this summary closes (vault: Combat
  // Feedback, "While You Were Away").
  String? _causeOfDeath;

  @override
  void initState() {
    super.initState();
    if (widget.quest.endReason == QuestEndReason.defeated) _loadCause();
  }

  Future<void> _loadCause() async {
    final characterId = widget.quest.characterId;
    final events = await CombatEventRepository(db: context.read<Database>())
        .eventsFor(characterId);
    if (!mounted) return;
    final questCubit = context.read<QuestEncounterCubit>();
    final enemies = questCubit.state.encounter?.enemies ?? const <Enemy>[];
    String nameOf(String id) {
      final enemy = enemies.firstWhereOrNull((e) => e.id == id);
      return questCubit.questZone.enemies
              .firstWhereOrNull((data) => data.id == enemy?.enemyDataId)
              ?.name ??
          'an enemy';
    }

    final cause =
        causeOfDeath(events, characterId: characterId, nameOf: nameOf);
    if (cause != null) setState(() => _causeOfDeath = cause);
  }

  String get _duration {
    final quest = widget.quest;
    final d = quest.completedAt?.difference(quest.createdAt) ?? Duration.zero;
    if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
    if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds % 60}s';
    return '${d.inSeconds}s';
  }

  String get _title {
    switch (widget.quest.endReason) {
      case QuestEndReason.fled:
        return 'Fled from ${widget.zoneName}';
      case QuestEndReason.defeated:
        return 'Defeated in ${widget.zoneName}';
      case QuestEndReason.completed:
      case null:
        return '${widget.zoneName} complete';
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    setState(() => _leaving = true);
    await context.read<QuestEncounterCubit>().finishQuest();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<QuestLootCubit>(
      create: (context) =>
          QuestLootCubit(quest: widget.quest, db: context.read<Database>()),
      child: BlocBuilder<QuestLootCubit, QuestLootState>(builder: _buildPanel),
    );
  }

  Widget _buildPanel(BuildContext context, QuestLootState loot) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final character = context.watch<PlayerCubit>().state.character;
    final nextLevel =
        character == null ? 0 : LevelingService.expForLevel(character.level);
    final levels = character == null ? 0 : levelsGainedFrom(character, loot.xp);
    final count = loot.equipment.length;
    final nothing = count == 0 && loot.materials.isEmpty;

    return _RiseIn(
      child: QvBackground(
        width: double.infinity,
        height: double.infinity,
        type: QvBackgroundType.surfaceNoBottom,
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_title,
                textAlign: TextAlign.center,
                style: QvType.display
                    .copyWith(color: colorScheme.onSurface, height: 1)),
            if (_causeOfDeath != null) ...[
              const SizedBox(height: 8),
              Text(_causeOfDeath!,
                  textAlign: TextAlign.center,
                  style: QvType.body.copyWith(color: muted, height: 1.1)),
            ],
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                QuestFactChip('+${loot.gold} gold',
                    icon: GameIcons.goldCoin,
                    iconColor: goldIconColor(context)),
                QuestFactChip('+${loot.xp} exp',
                    icon: GameIcons.star, iconColor: goldIconColor(context)),
                QuestFactChip(_duration),
              ],
            ),
            if (loot.hasBonus) ...[
              const SizedBox(height: 8),
              Text(
                  'Includes the completion bonus: '
                  '+${loot.bonusGold} gold, +${loot.bonusXp} exp',
                  textAlign: TextAlign.center,
                  style: QvType.small.copyWith(color: muted, height: 1.1)),
            ],
            if (character != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (levels > 0)
                    LevelUpChip(level: character.level)
                  else
                    Text('LVL ${character.level}',
                        style: QvType.body
                            .copyWith(color: colorScheme.onSurface, height: 1)),
                  const Spacer(),
                  Text('${character.currentExp} / $nextLevel',
                      style: QvType.small.copyWith(color: muted, height: 1)),
                ],
              ),
              const SizedBox(height: 6),
              QvBar(
                currentValue: character.currentExp,
                maxValue: nextLevel,
                resource: QvBarResource.exp,
                insetBackgroundType: theme.isLight
                    ? QvInsetBackgroundType.surface
                    : QvInsetBackgroundType.surfaceContainer,
                height: 12,
                child: const SizedBox.shrink(),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 18, 2, 6),
              child: Text(
                  nothing
                      ? 'No loot this time'
                      : count == 0
                          ? 'Loot'
                          : 'Loot  ·  $count ${count == 1 ? 'item' : 'items'}',
                  style: QvType.body.copyWith(color: muted)),
            ),
            Expanded(
              child: QvFadingScrollable(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 4, bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (loot.materials.isNotEmpty) ...[
                        QuestMaterialList(materials: loot.materials),
                        if (count > 0 || loot.runes.isNotEmpty)
                          const SizedBox(height: 12),
                      ],
                      if (loot.runes.isNotEmpty) ...[
                        QuestRuneList(runes: loot.runes),
                        if (count > 0) const SizedBox(height: 12),
                      ],
                      QuestLootList(equipment: loot.equipment),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            QvButton(
              width: double.infinity,
              height: 56,
              buttonColor: ButtonColor.primary,
              darkened: _leaving,
              onTap: _leaving ? null : _leave,
              child: Center(
                child: Text('Return to town',
                    style: QvType.title.copyWith(color: colorScheme.onPrimary)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
