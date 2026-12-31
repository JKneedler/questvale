import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_loot/quest_loot_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_loot_rows.dart';
import 'package:questvale/cubits/world_tab/town/town_square.dart';
import 'package:questvale/data/models/quest.dart';
import 'package:questvale/data/repositories/encounter_repository.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:sqflite/sqflite.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Everything this quest has given so far.
Future<void> showQuestBagSheet(BuildContext context, Quest quest) async {
  final db = context.read<Database>();
  final rewards =
      await EncounterRepository(db: db).getEncounterRewardsByQuestId(quest.id);
  if (!context.mounted) return;
  if (rewards.isEmpty) {
    return showShortSheet(
      context,
      title: 'Quest bag',
      icon: GameIcons.bag,
      lines: ['Nothing yet. Win fights and open chests to fill it.'],
    );
  }
  return showQvPickerSheetModal(
    context,
    title: 'Quest bag',
    body: BlocProvider<QuestLootCubit>(
      create: (_) => QuestLootCubit(quest: quest, db: db),
      child: const _QuestBagBody(),
    ),
  );
}

class _QuestBagBody extends StatelessWidget {
  const _QuestBagBody();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final loot = context.watch<QuestLootCubit>().state;
    return QvFadingScrollable(
      child: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Fact('${loot.gold} gold',
                  icon: GameIcons.goldCoin, iconColor: goldIconColor(context)),
              _Fact('${loot.xp} exp',
                  icon: GameIcons.star, iconColor: goldIconColor(context)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text('Found on this quest',
                style: QvType.body.copyWith(color: muted)),
          ),
          if (loot.materials.isNotEmpty) ...[
            QuestMaterialList(materials: loot.materials),
            const SizedBox(height: 12),
          ],
          if (loot.runes.isNotEmpty) ...[
            QuestRuneList(runes: loot.runes),
            const SizedBox(height: 12),
          ],
          QuestLootList(equipment: loot.equipment),
        ],
      ),
    );
  }
}

/// The player's own numbers and what they're wearing, from combat.
/// [onYou] is the fight's "On you" section (vault: Combat Feedback,
/// "Statuses"), shown first.
Future<void> showPlayerSheet(BuildContext context, {Widget? onYou}) =>
    showQvPickerSheetModal(
      context,
      title: 'Your character',
      body: _PlayerBody(onYou: onYou),
    );

class _PlayerBody extends StatelessWidget {
  final Widget? onYou;

  const _PlayerBody({this.onYou});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final player = context.watch<PlayerCubit>().state;
    final character = player.character;
    final stats = player.playerCombatStats;
    if (character == null || stats == null) return const SizedBox.shrink();

    // One decimal at most; "220.0" (a float a hair off whole) reads "220".
    String number(num n) =>
        n.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    String percent(num n) => '${number(n * 100)}%';

    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );

    final rows = <List<String>>[
      ['Health', '${character.currentHealth} / ${stats.maxHealth}'],
      ['Attack', number(stats.baseAttackPower)],
      ['Armor', number(stats.armor)],
      ['Crit chance', percent(stats.critChance)],
      ['Crit damage', percent(stats.critDamage)],
      ['Cooldown reduction', percent(1 - stats.cooldownMultiplier)],
      // Stats most gear doesn't have only show when something gives them.
      for (final type in [DamageType.fire, DamageType.ice, DamageType.poison])
        if (stats.resistFor(type) != 0)
          ['${_capitalized(type.name)} resist', percent(stats.resistFor(type))],
      if (stats.lifeSteal > 0) ['Lifesteal', percent(stats.lifeSteal)],
      if (stats.blockChance > 0) ['Block chance', percent(stats.blockChance)],
      if (stats.damageReflection > 0)
        ['Reflection', percent(stats.damageReflection)],
    ];
    final gear = character.equippedEquipmentList;

    return QvFadingScrollable(
      child: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Fact('LVL ${character.level}'),
              _Fact(_capitalized(character.characterClass.name)),
              _Fact('${character.actionPoints} AP'),
            ],
          ),
          if (onYou != null) ...[label('On you'), onYou!],
          label('Stats'),
          _StatWell(rows: rows),
          label('Wearing'),
          if (gear.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Nothing equipped.',
                  style: QvType.body.copyWith(color: colorScheme.onSurface)),
            ),
          for (final equipment in gear)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: QvEquipmentItem(equipment: equipment, showName: true),
            ),
        ],
      ),
    );
  }
}

class _StatWell extends StatelessWidget {
  final List<List<String>> rows;

  const _StatWell({required this.rows});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(row[0],
                        style: QvType.body.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                            height: 1)),
                  ),
                  Text(row[1],
                      style: QvType.body
                          .copyWith(color: colorScheme.onSurface, height: 1)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A fact chip for a sheet, whose colour is the card colour: the recess is
/// the well colour there, unlike [QuestFactChip] on the page colour.
class _Fact extends StatelessWidget {
  final String label;
  final QvIconData? icon;
  final Color? iconColor;

  const _Fact(this.label, {this.icon, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      compact: true,
      padding: const EdgeInsets.fromLTRB(10, 6, 11, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            QvIcon(icon!, size: 12, color: iconColor ?? colorScheme.onSurface),
            const SizedBox(width: 6),
          ],
          Text(label,
              style: QvType.body
                  .copyWith(color: colorScheme.onSurface, height: 1)),
        ],
      ),
    );
  }
}

/// Announces a new floor over the scene for a moment, without a page to
/// tap through.
void showFloorBanner(BuildContext context, int floor, int floors) =>
    showSceneBanner(context, 'Floor $floor', 'of $floors');

/// Names the zone over the scene as a new quest starts: "Floor 1 of N",
/// or "One floor" for a single-floor zone.
void showZoneBanner(BuildContext context, String zoneName, int floors) =>
    showSceneBanner(
        context, zoneName, floors > 1 ? 'Floor 1 of $floors' : 'One floor');

/// A short banner over the scene: a big title and a muted line under it
/// (a new floor; an ambush as its room starts).
void showSceneBanner(BuildContext context, String title, String subtitle,
    {Duration duration = const Duration(milliseconds: 2000)}) {
  final overlay = Overlay.of(context);
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => themes.wrap(
      _SceneBanner(
          title: title,
          subtitle: subtitle,
          duration: duration,
          onDone: () => entry.remove()),
    ),
  );
  overlay.insert(entry);
}

class _SceneBanner extends StatefulWidget {
  final String title;
  final String subtitle;
  final Duration duration;
  final VoidCallback onDone;

  const _SceneBanner({
    required this.title,
    required this.subtitle,
    required this.duration,
    required this.onDone,
  });

  @override
  State<_SceneBanner> createState() => _SceneBannerState();
}

class _SceneBannerState extends State<_SceneBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final colors = theme.colorScheme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    return Positioned(
      left: 24,
      right: 24,
      top: MediaQuery.of(context).padding.top + 84,
      child: IgnorePointer(
        child: FadeTransition(
          opacity: TweenSequence<double>([
            TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 12),
            TweenSequenceItem(tween: ConstantTween(1), weight: 68),
            TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 20),
          ]).animate(_controller),
          child: Center(
            child: Material(
              type: MaterialType.transparency,
              child: QvPixelBox(
                style: style,
                colors: theme.surfaceColors,
                padding: EdgeInsets.fromLTRB(28, 14, 28, 14 + depth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.title,
                        textAlign: TextAlign.center,
                        style: QvType.display
                            .copyWith(color: colors.onSurface, height: 1)),
                    const SizedBox(height: 4),
                    Text(widget.subtitle,
                        textAlign: TextAlign.center,
                        style: QvType.body.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.6),
                            height: 1)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
