import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

class QvEquipmentItem extends StatelessWidget {
  final Equipment? equipment;
  final Function()? onTap;
  final bool isEquipped;
  final bool showEquippedTag;
  final bool changeEquippedColor;
  final bool showName;

  /// Soft Bubble only: adds a chip comparing this item's headline number
  /// with [compareTo], the item worn in its slot (null = slot empty).
  final bool showComparison;
  final Equipment? compareTo;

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
  });

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    final character = context.read<PlayerCubit>().state.character!;
    final pixelStyle = QvPixelStyleScope.of(context);
    if (pixelStyle != null && pixelStyle.bubbleLayout) {
      return _buildBubble(context, pixelStyle, character.characterClass);
    }
    final isExpandedForEquippedTag = showEquippedTag && isEquipped;
    final nameHeight = showName && equipment != null ? 24.0 : 0.0;
    final cardHeight = (isExpandedForEquippedTag ? 150 : 120) + nameHeight;

    return GestureDetector(
      onTap: onTap ?? () {},
      child: QvCardBorder(
        height: cardHeight,
        widthFactor: .97,
        type: equipment == null
            ? QvCardBorderType.surface
            : QvCardBorderType.rarity,
        bgColor: equipment != null && isEquipped && changeEquippedColor
            ? colorScheme.secondary
            : colorScheme.surface,
        rarityBorderAssetPath:
            (equipment == null ? Rarity.common : equipment!.rarity)
                .borderAssetPath,
        padding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        child: Builder(
          builder: (context) {
            if (equipment == null) {
              return Center(
                child:
                    Text('Empty', style: QvTextStyles.note.copyWith(height: 1)),
              );
            }
            return SizedBox(
              height: cardHeight,
              child: Column(
                children: [
                  isExpandedForEquippedTag
                      ? SizedBox(
                          height: 30,
                          child: Text('Currently Equipped',
                              style: QvTextStyles.label.copyWith(
                                  height: 1, fontStyle: FontStyle.italic)),
                        )
                      : SizedBox(),
                  if (showName)
                    SizedBox(
                      height: nameHeight,
                      child: Center(
                        child: Text(
                          equipment!.itemName(
                              equipment!.type, character.characterClass),
                          style: QvTextStyles.note.copyWith(height: 1),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        QvInsetBackground(
                          width: 90,
                          type: isEquipped && changeEquippedColor
                              ? QvInsetBackgroundType.surface
                              : QvInsetBackgroundType.secondary,
                          padding:
                              EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          child: Center(
                            child: SizedBox(
                              height: 50,
                              width: 50,
                              child: Image.asset(
                                equipment!.iconPath(character.characterClass),
                                fit: BoxFit.fitHeight,
                                filterQuality: FilterQuality.none,
                                scale: .1,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 6),
                        if (equipment!.armorValue > 0)
                          AttributeDisplay(
                            attribute: 'Armor',
                            value: '${equipment!.armorValue}',
                            isEquipped: isEquipped && changeEquippedColor,
                          ),
                        if (equipment!.attackPower > 0)
                          AttributeDisplay(
                            attribute: 'Attack',
                            value: '${equipment!.attackPower}',
                            isEquipped: isEquipped && changeEquippedColor,
                          ),
                        if (equipment!.armorValue > 0 ||
                            equipment!.attackPower > 0)
                          SizedBox(width: 6),
                        ModifiersDisplay(
                            equipment: equipment!,
                            isEquipped: isEquipped,
                            changeEquippedColor: changeEquippedColor),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // Soft Bubble: sized to its content. Art in a well on the left; name,
  // then rarity and the headline numbers as chips, then the modifiers.
  Widget _buildBubble(
      BuildContext context, QvPixelStyle style, CharacterClass cls) {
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
        rarityBorderAssetPath: e.rarity.borderAssetPath,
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
                child: Image.asset(
                  e.iconPath(cls),
                  width: double.infinity,
                  height: double.infinity,
                  filterQuality: FilterQuality.none,
                  fit: BoxFit.contain,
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
                      if (showComparison)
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
                        modifier.valueString(),
                        style: QvType.small.copyWith(color: muted, height: 1.2),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A short fact about an item, as a small raised pill (it sits inside the
/// item card's recessed fill, so it steps back up to the card colour).
class _ItemChip extends StatelessWidget {
  final String label;
  final Color? swatch;
  final IconData? icon;
  final Color? iconColor;

  const _ItemChip(
      {required this.label, this.swatch, this.icon, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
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
            Icon(icon, size: 13, weight: 700, color: iconColor),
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
      icon: diff > 0
          ? Symbols.arrow_upward_rounded
          : Symbols.arrow_downward_rounded,
      iconColor: diff > 0 ? _better : HEALTH_COLOR,
    );
  }
}

class AttributeDisplay extends StatelessWidget {
  final String attribute;
  final String value;
  final bool isEquipped;
  const AttributeDisplay(
      {super.key,
      required this.attribute,
      required this.value,
      required this.isEquipped});

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 60,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: QvInsetBackground(
              type: isEquipped
                  ? QvInsetBackgroundType.surface
                  : QvInsetBackgroundType.secondary,
              child: Center(
                child: Text(
                  value,
                  style: TextStyle(
                      fontSize: 32, height: 1, color: colorScheme.primary),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
          SizedBox(height: 4),
          Container(
            height: 2,
            width: 50,
            color: colorScheme.primary,
          ),
          SizedBox(height: 4),
          Text(
            attribute,
            style: QvTextStyles.label
                .copyWith(height: 1, color: colorScheme.primary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class ModifiersDisplay extends StatelessWidget {
  final Equipment equipment;
  final bool isEquipped;
  final bool changeEquippedColor;
  const ModifiersDisplay(
      {super.key,
      required this.equipment,
      required this.isEquipped,
      required this.changeEquippedColor});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: QvInsetBackground(
        type: isEquipped && changeEquippedColor
            ? QvInsetBackgroundType.surface
            : QvInsetBackgroundType.secondary,
        child: ListView.builder(
          padding: EdgeInsets.zero,
          physics: NeverScrollableScrollPhysics(),
          itemCount: equipment.statModifiers.length,
          itemBuilder: (context, index) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                equipment.statModifiers[index].valueString(),
                style: QvTextStyles.note.copyWith(height: 1),
              ),
            );
          },
        ),
      ),
    );
  }
}
