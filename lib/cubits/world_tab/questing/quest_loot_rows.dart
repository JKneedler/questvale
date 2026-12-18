import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';

/// Shared pieces for everywhere a quest shows loot: the
/// rewards panel, the quest summary and the bag.

/// Rarest first, then the biggest headline number.
List<Equipment> bestFirst(List<Equipment> equipment) =>
    [...equipment]..sort((a, b) {
        if (a.rarity != b.rarity) return b.rarity.index - a.rarity.index;
        return (b.attackPower + b.armorValue) - (a.attackPower + a.armorValue);
      });

/// How many levels the last [expGained] exp was worth. The character only
/// stores where they are now, so this walks back from there.
int levelsGainedFrom(Character character, int expGained) {
  var exp = character.currentExp - expGained;
  var level = character.level;
  while (exp < 0 && level > 1) {
    level -= 1;
    exp += LevelingService.expForLevel(level);
  }
  return character.level - level;
}

/// One fact as a small recessed pill with an optional icon.
class QuestFactChip extends StatelessWidget {
  final String label;
  final QvIconData? icon;
  final Color? iconColor;

  const QuestFactChip(this.label, {super.key, this.icon, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: style.withRadius(5),
      // These sit on the page colour, so the recess takes the card colour
      // on dark themes to stay visible (as the combat panel's tracks do).
      colors: theme.isLight ? theme.wellColors : theme.surfaceContainerColors,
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

/// Loot as item cards, each compared with what's worn in its slot.
class QuestLootList extends StatelessWidget {
  final List<Equipment> equipment;

  const QuestLootList({super.key, required this.equipment});

  @override
  Widget build(BuildContext context) {
    final character = context.watch<PlayerCubit>().state.character;
    final items = bestFirst(equipment);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          QvEquipmentItem(
            equipment: items[i],
            showName: true,
            showComparison: true,
            compareTo: character?.equippedForSlot(items[i].type.slot),
          ),
        ],
      ],
    );
  }
}
