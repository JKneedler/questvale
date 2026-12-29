import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:sqflite/sqflite.dart';

/// The Town Shop (C4; vault: Buying & Selling). Today's stock, re-rolled
/// at the 2am rollover: six gear pieces at the player's tier (one Rare)
/// and two Common runes. Tap one to choose it; the single Primary button
/// at the bottom buys it, or a line says why it can't.
class ShopPage extends StatefulWidget {
  const ShopPage({super.key});

  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  List<ShopOffer>? _stock;
  int? _selected;
  bool _busy = false;

  late final ShopService _service = ShopService(db: context.read<Database>());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) return;
    final zones = context.read<GameData>().questZones;
    final stock = await _service.stockFor(character, zones: zones);
    if (!mounted) return;
    setState(() => _stock = stock);
  }

  ShopOffer? get _offer =>
      _stock?.firstWhereOrNull((o) => o.slot == _selected && !o.soldOut);

  Future<void> _buy() async {
    final offer = _offer;
    final character = context.read<PlayerCubit>().state.character;
    if (_busy || offer == null || character == null) return;
    setState(() => _busy = true);
    final playerCubit = context.read<PlayerCubit>();
    final zones = context.read<GameData>().questZones;
    final bought = await _service.buy(character.id, offer.slot, zones: zones);
    await playerCubit.loadCharacter();
    await _load();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (bought != null) _selected = null;
    });
    if (bought is Equipment) {
      showMessageToast(context,
          'Bought: ${bought.itemName(bought.type, character.characterClass)}');
    } else if (bought is Rune) {
      showMessageToast(context, 'Bought: ${bought.valueString}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final character = context.watch<PlayerCubit>().state.character;
    final zones = context.read<GameData>().questZones;
    final gold = character?.gold ?? 0;
    final stock = _stock;
    final gear = [
      for (final o in stock ?? const <ShopOffer>[])
        if (o.kind == ShopOfferKind.gear) o
    ];
    final runes = [
      for (final o in stock ?? const <ShopOffer>[])
        if (o.kind == ShopOfferKind.rune) o
    ];
    final tier = gear.isEmpty ? null : gear.first.tier;

    Widget well(Widget child) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          child: child,
        );
    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );
    Widget tick(bool on) => on
        ? QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary)
        : const SizedBox(width: 16);
    Widget pill(ShopOffer offer) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceContainerColors,
          compact: true,
          padding: const EdgeInsets.fromLTRB(8, 5, 9, 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (!offer.soldOut) ...[
              QvIcon(GameIcons.goldCoin,
                  size: 12, color: goldIconColor(context)),
              const SizedBox(width: 4),
            ],
            Text(
                offer.soldOut
                    ? 'Sold out'
                    : '${ShopService.priceOf(offer, zones)}',
                style: QvType.small.copyWith(color: colorScheme.onSurface)),
          ]),
        );

    void choose(ShopOffer offer) {
      if (offer.soldOut) return;
      setState(() => _selected = offer.slot);
    }

    final list = <Widget>[
      label(
          tier == null ? 'Gear' : 'Gear · Tier ${Equipment.tierNumeral(tier)}'),
      for (final offer in gear) ...[
        Opacity(
          opacity: offer.soldOut ? 0.45 : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvEquipmentItem(
                equipment: offer.toEquipment(),
                showName: true,
                showComparison: true,
                compareTo:
                    character?.equippedForComparison(offer.equipmentType!.slot),
                onTap: () => choose(offer),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Row(children: [
                  pill(offer),
                  const Spacer(),
                  tick(_selected == offer.slot && !offer.soldOut),
                ]),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      label('Runes'),
      if (runes.isNotEmpty)
        well(Column(children: [
          for (final offer in runes) ...[
            if (offer != runes.first) const RuneRowDivider(),
            Opacity(
              opacity: offer.soldOut ? 0.45 : 1,
              child: RuneRow(
                rune: offer.toRune(),
                onTap: () => choose(offer),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  pill(offer),
                  const SizedBox(width: 8),
                  tick(_selected == offer.slot && !offer.soldOut),
                ]),
              ),
            ),
          ],
        ])),
    ];

    final offer = _offer;
    final price = offer == null ? null : ShopService.priceOf(offer, zones);
    final String? blocked = stock == null || offer == null
        ? 'Choose something to buy'
        : gold < price!
            ? 'Not enough gold'
            : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            QvPixelBox(
              style: style.withRadius(5),
              colors: theme.wellColors,
              kind: QvPixelBoxKind.inset,
              compact: true,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                QvIcon(GameIcons.goldCoin,
                    size: 12, color: goldIconColor(context)),
                const SizedBox(width: 6),
                Text('$gold gold',
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1)),
              ]),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
              'New stock every day at 2am. Gear comes at the highest tier '
              'your level opens.',
              style: QvType.small.copyWith(color: muted, height: 1.2)),
        ),
        Expanded(
          child: QvFadingScrollable(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: list,
            ),
          ),
        ),
        const SizedBox(height: 8),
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
            darkened: _busy,
            onTap: _busy ? null : _buy,
            child: Center(
              child: Text('Buy  ·  $price gold',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
      ],
    );
  }
}
