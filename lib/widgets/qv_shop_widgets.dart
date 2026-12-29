import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';

/// Pieces shared by the Town Shop and the Stranded Merchant (C4).

/// A price (or "Sold out") as a small raised pill, with a coin.
class ShopPricePill extends StatelessWidget {
  final String text;
  final bool coin;

  const ShopPricePill(this.text, {super.key, this.coin = true});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(5),
      colors: theme.surfaceContainerColors,
      compact: true,
      padding: const EdgeInsets.fromLTRB(8, 5, 9, 7),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (coin) ...[
          QvIcon(GameIcons.goldCoin, size: 12, color: goldIconColor(context)),
          const SizedBox(width: 4),
        ],
        Text(text, style: QvType.small.copyWith(color: colorScheme.onSurface)),
      ]),
    );
  }
}

/// The chosen mark on a pick: a tick, or a blank of the same width.
class ShopTick extends StatelessWidget {
  final bool on;

  const ShopTick(this.on, {super.key});

  @override
  Widget build(BuildContext context) => on
      ? QvIcon(QvIcons.tick,
          size: 16, color: Theme.of(context).colorScheme.primary)
      : const SizedBox(width: 16);
}

/// A gear piece as its item card (name, modifiers, against what's worn),
/// with its price and the chosen tick under it.
class ShopItemCard extends StatelessWidget {
  final Equipment item;
  final Widget price;
  final bool chosen;
  final bool dimmed;
  final VoidCallback onTap;

  const ShopItemCard({
    super.key,
    required this.item,
    required this.price,
    required this.chosen,
    required this.onTap,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final character = context.watch<PlayerCubit>().state.character;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Opacity(
        opacity: dimmed ? 0.45 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            QvEquipmentItem(
              equipment: item,
              showName: true,
              showComparison: true,
              compareTo: character?.equippedForComparison(item.type.slot),
              onTap: onTap,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Row(children: [price, const Spacer(), ShopTick(chosen)]),
            ),
          ],
        ),
      ),
    );
  }
}
