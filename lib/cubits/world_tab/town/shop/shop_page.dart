import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/shop_offer.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/data/repositories/rune_repository.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/shop_service.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:sqflite/sqflite.dart';

enum ShopMode { buy, sell }

/// The Town Shop (C4; vault: Buying & Selling), with a Buy | Sell toggle.
///
/// Buy: today's stock, re-rolled at the 2am rollover: six gear pieces at
/// the player's tier (one Rare) and two Common runes. Tap one to choose
/// it; the single Primary button at the bottom buys it, or a line says
/// why it can't.
///
/// Sell: the bag (gear not worn, runes not socketed) as a multi-select,
/// with quick picks by rarity, then one confirm with the total.
class ShopPage extends StatefulWidget {
  const ShopPage({super.key});

  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage> {
  ShopMode _mode = ShopMode.buy;
  List<ShopOffer>? _stock;
  int? _selected;
  List<Equipment>? _bagGear;
  List<Rune>? _bagRunes;
  final Set<String> _sellGear = {};
  final Set<String> _sellRunes = {};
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
    final db = context.read<Database>();
    final zones = context.read<GameData>().questZones;
    final stock = await _service.stockFor(character, zones: zones);
    final worn = {for (final e in character.equippedEquipmentList) e.id};
    final gear = [
      for (final e in await EquipmentRepository(db: db)
          .getEquipmentByCharacterId(character.id))
        if (!worn.contains(e.id)) e
    ]..sort((a, b) {
        final rarity = b.rarity.index.compareTo(a.rarity.index);
        if (rarity != 0) return rarity;
        final tier = b.tier.compareTo(a.tier);
        if (tier != 0) return tier;
        return a.type.slot.index.compareTo(b.type.slot.index);
      });
    final runes =
        sortedRunes(await RuneRepository(db: db).getBagRunes(character.id));
    if (!mounted) return;
    setState(() {
      _stock = stock;
      _bagGear = gear;
      _bagRunes = runes;
      _sellGear.retainAll(gear.map((e) => e.id));
      _sellRunes.retainAll(runes.map((r) => r.id));
    });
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

  List<Equipment> get _chosenGear => [
        for (final e in _bagGear ?? const <Equipment>[])
          if (_sellGear.contains(e.id)) e
      ];

  List<Rune> get _chosenRunes => [
        for (final r in _bagRunes ?? const <Rune>[])
          if (_sellRunes.contains(r.id)) r
      ];

  Future<void> _sell() async {
    final character = context.read<PlayerCubit>().state.character;
    if (_busy || character == null) return;
    setState(() => _busy = true);
    final playerCubit = context.read<PlayerCubit>();
    final zones = context.read<GameData>().questZones;
    final count = _chosenGear.length + _chosenRunes.length;
    final paid = await _service.sell(character.id,
        equipment: _chosenGear, runes: _chosenRunes, zones: zones);
    _sellGear.clear();
    _sellRunes.clear();
    await playerCubit.loadCharacter();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (paid > 0) {
      showMessageToast(
          context,
          'Sold ${count == 1 ? '1 item' : '$count items'} '
          'for $paid gold');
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
    Widget empty(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(text,
              style: QvType.body.copyWith(color: colorScheme.onSurface)),
        );
    Widget tick(bool on) => on
        ? QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary)
        : const SizedBox(width: 16);
    Widget pill(String text, {bool coin = true}) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceContainerColors,
          compact: true,
          padding: const EdgeInsets.fromLTRB(8, 5, 9, 7),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (coin) ...[
              QvIcon(GameIcons.goldCoin,
                  size: 12, color: goldIconColor(context)),
              const SizedBox(width: 4),
            ],
            Text(text,
                style: QvType.small.copyWith(color: colorScheme.onSurface)),
          ]),
        );
    // An item card with its price and a tick under it.
    Widget gearCard(Equipment item,
            {required Widget price,
            required bool chosen,
            required VoidCallback onTap,
            bool dimmed = false}) =>
        Padding(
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
                  child: Row(children: [price, const Spacer(), tick(chosen)]),
                ),
              ],
            ),
          ),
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
    Widget bigButton(String text, VoidCallback onTap,
            {ButtonColor color = ButtonColor.primary}) =>
        QvButton(
          width: double.infinity,
          height: 56,
          buttonColor: color,
          darkened: _busy,
          onTap: _busy ? null : onTap,
          child: Center(
            child: Text(text,
                style: QvType.title.copyWith(color: colorScheme.onPrimary)),
          ),
        );

    final List<Widget> list;
    final String explainer;
    final Widget bottom;
    if (_mode == ShopMode.buy) {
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
      Widget price(ShopOffer offer) => offer.soldOut
          ? pill('Sold out', coin: false)
          : pill('${ShopService.priceOf(offer, zones)}');
      void choose(ShopOffer offer) {
        if (offer.soldOut) return;
        setState(() => _selected = offer.slot);
      }

      explainer = 'New stock every day at 2am. Gear comes at the highest '
          'tier your level opens.';
      list = [
        label(tier == null
            ? 'Gear'
            : 'Gear · Tier ${Equipment.tierNumeral(tier)}'),
        for (final offer in gear)
          gearCard(offer.toEquipment(),
              price: price(offer),
              chosen: _selected == offer.slot && !offer.soldOut,
              dimmed: offer.soldOut,
              onTap: () => choose(offer)),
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
                    price(offer),
                    const SizedBox(width: 8),
                    tick(_selected == offer.slot && !offer.soldOut),
                  ]),
                ),
              ),
            ],
          ])),
      ];
      final offer = _offer;
      final cost = offer == null ? null : ShopService.priceOf(offer, zones);
      bottom = stock == null || offer == null || cost == null
          ? message('Choose something to buy')
          : gold < cost
              ? message('Not enough gold')
              : bigButton('Buy  ·  $cost gold', _buy);
    } else {
      final gear = _bagGear;
      final runes = _bagRunes;
      int gearValue(Equipment e) =>
          ShopService.gearSellPrice(e.rarity, e.tier, zones);
      int runeValue(Rune r) => ShopService.runeSellPrice(r.rarity, zones);
      // Quick picks: every bag item of a rarity, toggled together.
      final rarities = [
        for (final rarity in Rarity.values)
          if ((gear ?? const <Equipment>[]).any((e) => e.rarity == rarity))
            rarity
      ];
      Widget quickPick(String text, VoidCallback onTap) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: pill(text, coin: false),
          );
      bool allOf(Rarity rarity) => gear!
          .where((e) => e.rarity == rarity)
          .every((e) => _sellGear.contains(e.id));

      explainer = 'Sell gear you aren\'t wearing and runes in your bag. '
          'Runes in a sold item go back to your bag.';
      list = [
        if (gear != null && gear.isNotEmpty && rarities.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final rarity in rarities)
              quickPick(
                  '${allOf(rarity) ? 'Clear' : 'All'} '
                  '${rarityLabel(rarity)}',
                  () => setState(() {
                        final ids = gear
                            .where((e) => e.rarity == rarity)
                            .map((e) => e.id);
                        if (allOf(rarity)) {
                          _sellGear.removeAll(ids);
                        } else {
                          _sellGear.addAll(ids);
                        }
                      })),
            if (_sellGear.isNotEmpty || _sellRunes.isNotEmpty)
              quickPick(
                  'Clear all',
                  () => setState(() {
                        _sellGear.clear();
                        _sellRunes.clear();
                      })),
          ]),
        ],
        label('Gear'),
        if (gear != null && gear.isEmpty)
          empty('No gear in your bag.')
        else if (gear != null)
          for (final item in gear)
            gearCard(item,
                price: pill('${gearValue(item)}'),
                chosen: _sellGear.contains(item.id),
                onTap: () => setState(() {
                      if (!_sellGear.remove(item.id)) _sellGear.add(item.id);
                    })),
        label('Runes'),
        if (runes != null && runes.isEmpty)
          empty('No runes in your bag.')
        else if (runes != null) ...[
          well(Column(children: [
            for (final rune in runes) ...[
              if (rune != runes.first) const RuneRowDivider(),
              RuneRow(
                rune: rune,
                onTap: () => setState(() {
                  if (!_sellRunes.remove(rune.id)) _sellRunes.add(rune.id);
                }),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  pill('${runeValue(rune)}'),
                  const SizedBox(width: 8),
                  tick(_sellRunes.contains(rune.id)),
                ]),
              ),
            ],
          ])),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
                'Three identical runes fuse into a rarer one at the '
                'Runesmith (level 40).',
                style: QvType.small.copyWith(color: muted, height: 1.2)),
          ),
        ],
      ];
      final chosenGear = _chosenGear;
      final chosenRunes = _chosenRunes;
      final count = chosenGear.length + chosenRunes.length;
      final total =
          chosenGear.map(gearValue).sum + chosenRunes.map(runeValue).sum;
      final hasRunes = chosenGear.any((e) => e.runes.isNotEmpty);
      bottom = count == 0
          ? message('Choose things to sell')
          : bigButton(
              'Sell ${count == 1 ? '1 item' : '$count items'}  ·  '
              '$total gold',
              () => QvConfirmationModal.showModal(
                    context,
                    title: 'Sell ${count == 1 ? '1 item' : '$count items'}?',
                    description: 'For $total gold. This can\'t be undone.'
                        '${hasRunes ? ' Their runes go back to your bag.' : ''}',
                    confirmLabel: 'Sell',
                    destructive: true,
                    onConfirm: _sell,
                  ),
              color: ButtonColor.fireRed);
    }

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
        const SizedBox(height: 12),
        QvSegmentedControl<ShopMode>(
          insetType: QvInsetBackgroundType.surface,
          itemSize: 44,
          highlightWidthFraction: 0.94,
          items: const [
            QvSegmentedControlItem(value: ShopMode.buy, label: 'Buy'),
            QvSegmentedControlItem(value: ShopMode.sell, label: 'Sell'),
          ],
          selectedValue: _mode,
          onChanged: (mode) => setState(() => _mode = mode),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(explainer,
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
        bottom,
      ],
    );
  }
}
