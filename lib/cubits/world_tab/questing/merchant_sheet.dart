import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:questvale/widgets/qv_shop_widgets.dart';
import 'package:sqflite/sqflite.dart';

/// The Stranded Merchant's wares (C4; vault: Buying & Selling): a Rare and
/// an Epic gear piece at the zone's tier and a rune at its own rarity, 25%
/// off town prices. Several can be bought; they're gone once the player
/// moves on.
Future<void> showMerchantSheet(
  BuildContext context, {
  required String encounterId,
  required int zoneTier,
}) =>
    showQvPickerSheetModal(
      context,
      title: 'Stranded Merchant',
      body: _MerchantBody(encounterId: encounterId, zoneTier: zoneTier),
    );

class _MerchantBody extends StatefulWidget {
  final String encounterId;
  final int zoneTier;

  const _MerchantBody({required this.encounterId, required this.zoneTier});

  @override
  State<_MerchantBody> createState() => _MerchantBodyState();
}

class _MerchantBodyState extends State<_MerchantBody> {
  Set<int>? _bought;
  int? _selected;
  bool _busy = false;

  late final ShopService _service = ShopService(db: context.read<Database>());

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bought = await _service.merchantBought(widget.encounterId);
    if (mounted) setState(() => _bought = bought);
  }

  Future<void> _buy(ShopOffer offer) async {
    final character = context.read<PlayerCubit>().state.character;
    if (_busy || character == null) return;
    setState(() => _busy = true);
    final playerCubit = context.read<PlayerCubit>();
    final bought = await _service.buyFromMerchant(character,
        encounterId: widget.encounterId,
        zoneTier: widget.zoneTier,
        slot: offer.slot,
        zones: context.read<GameData>().questZones);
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
    final bought = _bought;
    if (character == null || bought == null) return const SizedBox();

    final stock = ShopService.merchantStock(character,
        encounterId: widget.encounterId, zoneTier: widget.zoneTier);
    bool soldOut(ShopOffer o) => bought.contains(o.slot);
    Widget price(ShopOffer o) => soldOut(o)
        ? const ShopPricePill('Bought', coin: false)
        : ShopPricePill('${ShopService.merchantPrice(o, zones)}');
    void choose(ShopOffer o) {
      if (!soldOut(o)) setState(() => _selected = o.slot);
    }

    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );
    Widget message(String text) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
          child: Center(
            child: Text(text,
                textAlign: TextAlign.center,
                style: QvType.body.copyWith(color: muted)),
          ),
        );

    final rune = stock.firstWhere((o) => o.kind == ShopOfferKind.rune);
    final offer = stock.firstWhereOrNull(
        (o) => o.slot == _selected && !bought.contains(o.slot));
    final cost = offer == null ? null : ShopService.merchantPrice(offer, zones);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text('25% off town prices. Gone once you move on.',
                style: QvType.small.copyWith(color: muted, height: 1.2)),
          ),
          const SizedBox(width: 8),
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
        ]),
        Expanded(
          child: QvFadingScrollable(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                label('Gear · Tier ${Equipment.tierNumeral(widget.zoneTier)}'),
                for (final o in stock)
                  if (o.kind == ShopOfferKind.gear)
                    ShopItemCard(
                      item: o.toEquipment(),
                      price: price(o),
                      chosen: _selected == o.slot && !soldOut(o),
                      dimmed: soldOut(o),
                      onTap: () => choose(o),
                    ),
                label('Rune'),
                Opacity(
                  opacity: soldOut(rune) ? 0.45 : 1,
                  child: QvPixelBox(
                    style: style.withRadius(5),
                    colors: theme.wellColors,
                    kind: QvPixelBoxKind.inset,
                    child: RuneRow(
                      rune: rune.toRune(),
                      onTap: () => choose(rune),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        price(rune),
                        const SizedBox(width: 8),
                        ShopTick(_selected == rune.slot && !soldOut(rune)),
                      ]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (offer == null || cost == null)
          message(bought.length == stock.length
              ? 'Sold out'
              : 'Choose something to buy')
        else if (gold < cost)
          message('Not enough gold')
        else
          QvButton(
            width: double.infinity,
            height: 56,
            buttonColor: ButtonColor.primary,
            darkened: _busy,
            onTap: _busy ? null : () => _buy(offer),
            child: Center(
              child: Text('Buy  ·  $cost gold',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
