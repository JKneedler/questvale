import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/enemy_drop_data.dart';
import 'package:questvale/data/providers/game_data_models/material_data.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

/// The enemy info sheet: sized to its content, with stats as chips.
class QvEnemyInfoModal {
  /// [liveStatus] sits under the header and replaces the
  /// plain health chip: how one particular enemy is doing mid-fight.
  static Future<void> showModal(BuildContext context, EnemyData enemyData,
      {Widget? liveStatus}) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) =>
          _EnemySheet(enemyData: enemyData, liveStatus: liveStatus),
    );
  }
}

String _capitalized(String s) =>
    s.isEmpty ? s : s.substring(0, 1).toUpperCase() + s.substring(1);

class _EnemySheet extends StatelessWidget {
  final EnemyData enemyData;
  final Widget? liveStatus;

  const _EnemySheet({required this.enemyData, this.liveStatus});

  String _cooldown(double hours) {
    final h = hours.floor();
    final m = ((hours % 1) * 60).round();
    return '$h:${m.toString().padLeft(2, '0')}';
  }

  String _dropAmount(EnemyDropData drop) {
    final chance = '${(drop.dropChance * 100).toStringAsFixed(0)}%';
    if (drop.kind == DropKind.gear) return '$chance chance  ·  one item';
    final amount = drop.quantityMin == drop.quantityMax
        ? '${drop.quantityMin}'
        : '${drop.quantityMin}–${drop.quantityMax}';
    if (drop.dropChance >= 1) return 'Always  ·  x$amount';
    return '$chance chance  ·  x$amount';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);

    Widget sectionLabel(String text) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );

    // Resist % per element, grouped the way players read it: immune
    // (100%), resists (above 0) and weak to (below 0), each chip showing
    // its percentage.
    String pct(double v) => '${(v.abs() * 100).round()}%';
    List<MapEntry<DamageType, double>> resistsWhere(bool Function(double) f) =>
        enemyData.resists.entries.where((e) => f(e.value)).toList();

    Widget affinity(String label, List<MapEntry<DamageType, double>> types,
            {bool showPercent = true}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              SizedBox(
                width: 76,
                child: Text(label, style: QvType.small.copyWith(color: muted)),
              ),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: types.isEmpty
                      ? [const QvInfoChip(label: 'None', dim: true)]
                      : [
                          for (final t in types)
                            QvInfoChip(
                                label: showPercent
                                    ? '${_capitalized(t.key.name)} ${pct(t.value)}'
                                    : _capitalized(t.key.name),
                                color: t.key.color),
                        ],
                ),
              ),
            ],
          ),
        );

    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    QvCardBorder(
                      rarityColors: enemyData.rarity.pixelColors,
                      width: 84,
                      height: 84,
                      padding: const EdgeInsets.all(10),
                      bgColor: theme.wellColors.main,
                      child: Image.asset(
                        'images/enemies/${enemyData.id.toLowerCase()}.png',
                        filterQuality: FilterQuality.none,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  enemyData.name,
                                  style: QvType.title
                                      .copyWith(color: colorScheme.onSurface),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const QvSheetCloseButton(),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              QvInfoChip(
                                label: _capitalized(enemyData.rarity.name),
                                color: enemyData.rarity.pixelColors.main,
                              ),
                              if (enemyData.role.label != null)
                                QvInfoChip(
                                  label: enemyData.role.label!,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              QvInfoChip(
                                  label:
                                      _capitalized(enemyData.enemyType.name)),
                              if (liveStatus == null)
                                QvInfoChip(
                                  icon: GameIcons.heart,
                                  label: '${enemyData.health}',
                                  color: HEALTH_COLOR,
                                ),
                              if (enemyData.armor > 0)
                                QvInfoChip(label: '${enemyData.armor} Armor'),
                              QvInfoChip(
                                icon: GameIcons.star,
                                label: '${enemyData.experience} exp',
                                color: goldIconColor(context),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (liveStatus != null) liveStatus!,
                const SizedBox(height: 16),
                affinity('Immune', resistsWhere((v) => v >= 1),
                    showPercent: false),
                affinity('Resists', resistsWhere((v) => v > 0 && v < 1)),
                affinity('Weak to', resistsWhere((v) => v < 0)),
                // A boss's trait and breaks (B11).
                if (enemyData.traitName != null) ...[
                  sectionLabel('Trait'),
                  _NoteWell(
                      title: enemyData.traitName!,
                      lines: [enemyData.traitDescription ?? '']),
                ],
                if (enemyData.breaks.isNotEmpty) ...[
                  sectionLabel('Breaks'),
                  for (final b in enemyData.breaks)
                    _NoteWell(title: 'At ${b.atLabel}: ${b.name}', lines: [
                      if (b.description.isNotEmpty) b.description,
                      if (b.description.isEmpty)
                        for (final effect in b.effects) effect.summary,
                    ]),
                ],
                sectionLabel('Attacks'),
                for (final attack in [
                  ...enemyData.attacks,
                  // A mini-boss's return specials, shown from the start.
                  ...enemyData.returns
                      .where((r) => !enemyData.attacks.contains(r)),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: QvPixelBox(
                      style: style.withRadius(5),
                      colors: theme.wellColors,
                      kind: QvPixelBoxKind.inset,
                      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  attack.name,
                                  style: QvType.body
                                      .copyWith(color: colorScheme.onSurface),
                                ),
                                // A boss's Ultimate, and what each attack
                                // does besides its hit (C6).
                                if (enemyData.returns.contains(attack))
                                  Text(
                                      'On return ${enemyData.returns.indexOf(attack) + 1}',
                                      style: QvType.small
                                          .copyWith(color: muted, height: 1.1)),
                                if (attack.isUltimate)
                                  Text('Ultimate',
                                      style: QvType.small.copyWith(
                                          color: HEALTH_COLOR, height: 1.1)),
                                for (final effect in attack.effects)
                                  Text(effect.summary,
                                      style: QvType.small
                                          .copyWith(color: muted, height: 1.1)),
                              ],
                            ),
                          ),
                          QvInfoChip(
                            raised: true,
                            label:
                                '${attack.damage} ${_capitalized(attack.damageType.name)}',
                            color: attack.damageType.color,
                          ),
                          const SizedBox(width: 6),
                          QvInfoChip(
                            raised: true,
                            icon: GameIcons.timer,
                            label: _cooldown(attack.cooldown),
                          ),
                        ],
                      ),
                    ),
                  ),
                sectionLabel('Drops'),
                for (final drop in enemyData.drops)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: QvCardBorder(
                      // Gear's rarity follows this enemy's, so its frame
                      // takes the enemy's colour.
                      rarityColors: (drop.material?.rarity ?? enemyData.rarity)
                          .pixelColors,
                      bgColor: theme.wellColors.main,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            height: 36,
                            child: drop.material == null
                                ? Center(
                                    child: QvIcon(GameIcons.slotWeapon,
                                        size: 32, color: muted))
                                : Image.asset(
                                    drop.material!.image,
                                    filterQuality: FilterQuality.none,
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  drop.material?.name ?? 'Gear',
                                  style: QvType.body
                                      .copyWith(color: colorScheme.onSurface),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _dropAmount(drop),
                                  style: QvType.small.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final use in drop.material?.useCases ??
                                  const <DropItemUseCase>[])
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 2),
                                  child: Text(
                                    _capitalized(use.name),
                                    style: QvType.small.copyWith(color: muted),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One fact as a small pill: recessed by default, or a small raised card
/// when it already sits inside a recessed row.
class QvInfoChip extends StatelessWidget {
  final String label;
  final Color? color;
  final QvIconData? icon;
  final bool dim;
  final bool raised;
  // Charged (vault: Status Effects, charged / spent): the chip lights up —
  // raised and filled in its own [color] — so a status or marker that can
  // still be used reads differently from a spent one.
  final bool glow;

  const QvInfoChip({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.dim = false,
    this.raised = false,
    this.glow = false,
  });

  // A main / light / dark set built from one colour, for a glowing chip.
  static QvPixelColors glowColors(Color color) => QvPixelColors(
        main: color,
        light: Color.lerp(color, Colors.white, 0.45)!,
        dark: Color.lerp(color, Colors.black, 0.4)!,
      );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final glowColor = glow ? (color ?? colorScheme.primary) : null;
    final lifted = raised || glowColor != null;
    final textColor = glowColor != null
        ? const Color(0xff1B1B1E)
        : colorScheme.onSurface.withValues(alpha: dim ? 0.45 : 1);
    return QvPixelBox(
      style: style.withRadius(5),
      colors: glowColor != null
          ? glowColors(glowColor)
          : raised
              ? theme.surfaceContainerColors
              : theme.wellColors,
      kind: lifted ? QvPixelBoxKind.raised : QvPixelBoxKind.inset,
      compact: true,
      padding: EdgeInsets.fromLTRB(8, 5, 9, lifted ? 7 : 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            QvIcon(icon!,
                size: 12,
                color: glowColor != null ? textColor : color ?? textColor),
            const SizedBox(width: 4),
          ] else if (color != null) ...[
            Container(
                width: 6,
                height: 6,
                color: glowColor != null ? textColor : color),
            const SizedBox(width: 5),
          ],
          Text(label, style: QvType.small.copyWith(color: textColor)),
        ],
      ),
    );
  }
}

// A short titled note in a well: a boss's trait or a break.
class _NoteWell extends StatelessWidget {
  final String title;
  final List<String> lines;

  const _NoteWell({required this.title, required this.lines});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: QvPixelBox(
        style: QvPixelStyle.standard.withRadius(5),
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: QvType.body.copyWith(color: colorScheme.onSurface)),
              for (final line in lines)
                if (line.isNotEmpty)
                  Text(line,
                      style: QvType.small.copyWith(color: muted, height: 1.1)),
            ],
          ),
        ),
      ),
    );
  }
}
