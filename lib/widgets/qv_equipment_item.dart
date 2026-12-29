import 'package:flutter/material.dart';
import 'package:questvale/widgets/qv_equipment_art.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

class QvEquipmentItem extends StatelessWidget {
  final Equipment? equipment;
  final Function()? onTap;
  final bool isEquipped;
  final bool showEquippedTag;
  final bool changeEquippedColor;
  final bool showName;

  /// Adds a chip comparing this item's headline number
  /// with [compareTo], the item worn in its slot (null = slot empty).
  final bool showComparison;
  final Equipment? compareTo;
  // The wearer's class, for the item's name and art. Defaults to the
  // player's (PlayerCubit); pass it where no PlayerCubit is provided.
  final CharacterClass? characterClass;

  const QvEquipmentItem({
    super.key,
    required this.equipment,
    this.onTap,
    this.isEquipped = false,
    this.showEquippedTag = false,
    this.changeEquippedColor = false,
    this.showName = false,
    this.showComparison = false,
    this.compareTo,
    this.characterClass,
  });

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final cls = characterClass ??
        context.read<PlayerCubit>().state.character!.characterClass;
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final e = equipment;
    if (e == null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text('Empty', style: QvType.body.copyWith(color: muted)),
          ),
        ),
      );
    }
    final rarityName = e.rarity.name;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: QvCardBorder(
        rarityColors: e.rarity.pixelColors,
        bgColor: theme.wellColors.main,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              height: 56,
              child: QvPixelBox(
                style: style.withRadius(5),
                colors: theme.surfaceContainerColors,
                compact: true,
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                child: QvEquipmentArt(
                  path: e.iconPath(cls),
                  fallbackPath: e.iconPathAt(cls, 1),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showName) ...[
                    Text(
                      e.itemName(e.type, cls),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: QvType.body
                          .copyWith(color: colorScheme.onSurface, height: 1.1),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _ItemChip(
                        label: rarityName.isEmpty
                            ? rarityName
                            : rarityName[0].toUpperCase() +
                                rarityName.substring(1),
                        swatch: e.rarity.pixelColors.main,
                      ),
                      if (e.attackPower > 0)
                        _ItemChip(label: 'Attack ${e.attackPower}'),
                      if (e.armorValue > 0)
                        _ItemChip(label: 'Armor ${e.armorValue}'),
                      if (e.type.baseCooldownReduction(e.tier) > 0)
                        _ItemChip(
                            label:
                                'Cooldown -${_percent(e.type.baseCooldownReduction(e.tier))}'),
                      if (e.type.baseCritChance(e.tier) > 0)
                        _ItemChip(
                            label:
                                'Crit +${_percent(e.type.baseCritChance(e.tier))}'),
                      if (showComparison &&
                          _ComparisonChip.applies(e, compareTo))
                        _ComparisonChip(item: e, worn: compareTo),
                      if (isEquipped &&
                          (showEquippedTag || changeEquippedColor))
                        const _ItemChip(label: 'Equipped'),
                    ],
                  ),
                  if (e.statModifiers.isNotEmpty) const SizedBox(height: 8),
                  for (final modifier in e.statModifiers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(
                        modifier.valueString(e.tier),
                        style: QvType.small.copyWith(color: muted, height: 1.2),
                      ),
                    ),
                  // Rune sockets, open at the item's rarity (C5).
                  if (e.statModifiers.isEmpty && RuneSockets.of(e).isNotEmpty)
                    const SizedBox(height: 8),
                  for (final entry in RuneSockets.of(e).asMap().entries)
                    QvRuneSocketLine(
                        family: entry.value, rune: e.runeIn(entry.key)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _percent(double value) {
  final percent = value * 100;
  return percent == percent.roundToDouble()
      ? '${percent.round()}%'
      : '${percent.toStringAsFixed(1)}%';
}

/// A short fact about an item, as a small raised pill (it sits inside the
/// item card's recessed fill, so it steps back up to the card colour).
class _ItemChip extends StatelessWidget {
  final String label;
  final Color? swatch;
  final QvIconData? icon;
  final Color? iconColor;

  const _ItemChip(
      {required this.label, this.swatch, this.icon, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.surfaceContainerColors,
      compact: true,
      padding: const EdgeInsets.fromLTRB(8, 5, 9, 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (swatch != null) ...[
            Container(width: 6, height: 6, color: swatch),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[
            QvIcon(icon!, size: 12, color: iconColor ?? colorScheme.onSurface),
            const SizedBox(width: 3),
          ],
          Text(label,
              style: QvType.small.copyWith(color: colorScheme.onSurface)),
        ],
      ),
    );
  }
}

/// "+3 Armor" against what's worn, with a green or red arrow.
class _ComparisonChip extends StatelessWidget {
  final Equipment item;
  final Equipment? worn;

  const _ComparisonChip({required this.item, required this.worn});

  static const _better = Color(0xFF4CAF50);

  // Amulets and rings have no headline number, so against a worn one
  // there's nothing to compare.
  static bool applies(Equipment item, Equipment? worn) =>
      worn == null ||
      worn.id == item.id ||
      item.attackPower > 0 ||
      item.armorValue > 0;

  @override
  Widget build(BuildContext context) {
    final worn = this.worn;
    if (worn == null) return const _ItemChip(label: 'Slot empty');
    if (worn.id == item.id) return const _ItemChip(label: 'Equipped');
    final isAttack = item.attackPower > 0;
    final diff = isAttack
        ? item.attackPower - worn.attackPower
        : item.armorValue - worn.armorValue;
    final stat = isAttack ? 'Attack' : 'Armor';
    if (diff == 0) return _ItemChip(label: 'Same $stat');
    return _ItemChip(
      label: '${diff > 0 ? '+' : ''}$diff $stat',
      icon: diff > 0 ? QvIcons.arrowUp : QvIcons.arrowDown,
      iconColor: diff > 0 ? _better : HEALTH_COLOR,
    );
  }
}
