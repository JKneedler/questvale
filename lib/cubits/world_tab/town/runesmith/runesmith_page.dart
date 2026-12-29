import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/forge_service.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:sqflite/sqflite.dart';

// The Runesmith's services (vault: Runes/Runesmith).
enum RunesmithAction { fuse, craft, salvage }

/// The Runesmith (level 40): fuse, craft and salvage runes, picked with
/// a Fuse | Craft | Salvage toggle. Like the Forge, it says what an action
/// does and costs before anything is spent; the single Primary button
/// sits at the bottom, or a line saying why it can't be done.
class RunesmithPage extends StatefulWidget {
  const RunesmithPage({super.key});

  @override
  State<RunesmithPage> createState() => _RunesmithPageState();
}

class _RunesmithPageState extends State<RunesmithPage> {
  RunesmithAction _action = RunesmithAction.fuse;
  List<Rune>? _bag;
  final Map<String, int> _held = {};
  // The chosen fuse group ("type-rarity"), craft line, or salvage rune id.
  String? _fuseKey;
  StatModifierType? _craftType;
  String? _salvageId;
  bool _busy = false;

  late final RuneService _service = RuneService(db: context.read<Database>());

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _characterId => context.read<PlayerCubit>().state.character!.id;

  Future<void> _load() async {
    final gameData = context.read<GameData>();
    final characterId = _characterId;
    final materials = MaterialRepository(db: context.read<Database>());
    final bag = await _service.bagRunes(characterId);
    final held = <String, int>{
      RuneService.runeDustId:
          await materials.getQuantity(characterId, RuneService.runeDustId),
      for (final m in gameData.materials)
        if (m.upgradeTier != null)
          m.id: await materials.getQuantity(characterId, m.id),
    };
    if (!mounted) return;
    setState(() {
      _bag = bag;
      _held
        ..clear()
        ..addAll(held);
    });
  }

  static String _key(Rune rune) => '${rune.type.index}-${rune.rarity.index}';

  // The bag's runes that can fuse, grouped by kind, rarest first.
  Map<String, List<Rune>> get _fuseGroups {
    final groups = <String, List<Rune>>{};
    for (final rune in sortedRunes(_bag ?? const [])) {
      if (rune.rarity == Rarity.legendary) continue;
      groups.putIfAbsent(_key(rune), () => []).add(rune);
    }
    return groups;
  }

  ForgeCost? _cost() {
    final gameData = context.read<GameData>();
    switch (_action) {
      case RunesmithAction.fuse:
        final group = _fuseGroups[_fuseKey];
        if (group == null) return null;
        return RuneService.fuseCost(group.first.rarity,
            zones: gameData.questZones, materials: gameData.materials);
      case RunesmithAction.craft:
        if (_craftType == null) return null;
        return RuneService.craftCost(
            zones: gameData.questZones, materials: gameData.materials);
      case RunesmithAction.salvage:
        return null;
    }
  }

  Rune? get _salvageRune =>
      (_bag ?? const <Rune>[]).where((r) => r.id == _salvageId).firstOrNull;

  // Why the chosen action can't be done; '' when nothing is chosen yet.
  String? _blocked(int gold) {
    switch (_action) {
      case RunesmithAction.fuse:
        final group = _fuseGroups[_fuseKey];
        if (group == null) return '';
        if (group.length < RuneService.fuseCount) {
          return 'Needs 3 identical runes — you have ${group.length}';
        }
        break;
      case RunesmithAction.craft:
        if (_craftType == null) return '';
        break;
      case RunesmithAction.salvage:
        return _salvageRune == null ? '' : null;
    }
    final cost = _cost();
    final material = cost?.material;
    if (cost == null || material == null) return '';
    final held = _held[material.id] ?? 0;
    if (held < cost.materialCount) {
      return 'Needs ${cost.materialCount} ${material.name} — you have $held';
    }
    if (gold < cost.gold) return 'Not enough gold';
    return null;
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    final playerCubit = context.read<PlayerCubit>();
    String? message;
    switch (_action) {
      case RunesmithAction.fuse:
        final group = _fuseGroups[_fuseKey];
        final cost = _cost();
        if (group != null && cost != null) {
          final fused = await _service.fuse(
              group.take(RuneService.fuseCount).toList(), cost);
          if (fused != null) {
            message = 'Fused: ${fused.name}, ${fused.valueString}';
            _fuseKey = _key(fused);
          }
        }
        break;
      case RunesmithAction.craft:
        final type = _craftType;
        final cost = _cost();
        if (type != null && cost != null) {
          final crafted = await _service.craft(_characterId, type, cost);
          if (crafted != null) {
            message = 'Crafted: ${crafted.name}, ${crafted.valueString}';
          }
        }
        break;
      case RunesmithAction.salvage:
        final rune = _salvageRune;
        if (rune != null) {
          final dust = await _service.salvage(rune);
          message = 'Salvaged for $dust Rune Dust';
          _salvageId = null;
        }
        break;
    }
    await playerCubit.loadCharacter();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null) showMessageToast(context, message);
  }

  void _select(RunesmithAction action) => setState(() => _action = action);

  static String _explainer(RunesmithAction action) {
    switch (action) {
      case RunesmithAction.fuse:
        return 'Fuse 3 identical runes into 1 of the next rarity. Each '
            'rarity is worth a tier, so it costs that tier\'s shards.';
      case RunesmithAction.craft:
        return 'Make a Common rune of the line you choose, from Rune Dust.';
      case RunesmithAction.salvage:
        return 'Destroy a rune in your bag for Rune Dust. Rarer runes give '
            'more. Take a rune out of its socket to salvage it.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final character = context.watch<PlayerCubit>().state.character;
    final gold = character?.gold ?? 0;
    final bag = _bag;
    final cost = _cost();
    final blocked = bag == null ? '' : _blocked(gold);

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
    Widget pill(String text) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceContainerColors,
          compact: true,
          padding: const EdgeInsets.fromLTRB(8, 5, 9, 7),
          child: Text(text,
              style: QvType.small.copyWith(color: colorScheme.onSurface)),
        );

    final List<Widget> list;
    switch (_action) {
      case RunesmithAction.fuse:
        final groups = _fuseGroups;
        list = [
          label('Your runes'),
          if (bag != null && groups.isEmpty)
            empty('No runes in your bag to fuse.')
          else if (bag != null)
            well(Column(children: [
              for (final entry in groups.entries) ...[
                if (entry.key != groups.keys.first) const RuneRowDivider(),
                Opacity(
                  opacity:
                      entry.value.length >= RuneService.fuseCount ? 1 : 0.5,
                  child: RuneRow(
                    rune: entry.value.first,
                    onTap: () => setState(() => _fuseKey = entry.key),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      pill('×${entry.value.length}'),
                      const SizedBox(width: 8),
                      tick(_fuseKey == entry.key),
                    ]),
                  ),
                ),
              ],
            ])),
        ];
        break;
      case RunesmithAction.craft:
        final cls = character?.characterClass ?? CharacterClass.mage;
        list = [
          for (final family in RuneFamily.values)
            if (family.modifiersFor(cls).isNotEmpty) ...[
              label(family.displayName),
              well(Column(children: [
                for (final type in family.modifiersFor(cls)) ...[
                  if (type != family.modifiersFor(cls).first)
                    const RuneRowDivider(),
                  RuneRow(
                    rune: Rune(
                        id: 'craft-${type.name}',
                        characterId: '',
                        type: type,
                        rarity: Rarity.common),
                    onTap: () => setState(() => _craftType = type),
                    trailing: tick(_craftType == type),
                  ),
                ],
              ])),
            ],
        ];
        break;
      case RunesmithAction.salvage:
        final runes = sortedRunes(bag ?? const []);
        list = [
          label('Your runes'),
          if (bag != null && runes.isEmpty)
            empty('No runes in your bag.')
          else if (bag != null)
            well(Column(children: [
              for (final rune in runes) ...[
                if (rune != runes.first) const RuneRowDivider(),
                RuneRow(
                  rune: rune,
                  onTap: () => setState(() => _salvageId = rune.id),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    pill('+${RuneService.salvageDust(rune.rarity)} Dust'),
                    const SizedBox(width: 8),
                    tick(_salvageId == rune.id),
                  ]),
                ),
              ],
            ])),
        ];
        break;
    }

    // What the chosen action will do, in one line, above the cost.
    String? outcome;
    switch (_action) {
      case RunesmithAction.fuse:
        final group = _fuseGroups[_fuseKey];
        if (group != null) {
          final from = group.first;
          final to = Rune(
              id: '',
              characterId: '',
              type: from.type,
              rarity: Rarity.values[from.rarity.index + 1]);
          outcome = '3 × ${from.valueString} → 1 ${rarityLabel(to.rarity)}, '
              '${to.valueString}';
        }
        break;
      case RunesmithAction.craft:
        if (_craftType != null) {
          outcome = '1 Common rune, '
              '${_craftType!.valueString(Rune.valueAt(_craftType!, Rarity.common))}';
        }
        break;
      case RunesmithAction.salvage:
        final rune = _salvageRune;
        if (rune != null) {
          outcome = 'Destroy ${rune.valueString} (${rarityLabel(rune.rarity)}) '
              'for ${RuneService.salvageDust(rune.rarity)} Rune Dust. '
              'This can\'t be undone.';
        }
        break;
    }

    Widget costChip(Widget icon, String text, int have, bool short) =>
        QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 11, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            icon,
            const SizedBox(width: 6),
            Text(text,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1)),
            const SizedBox(width: 6),
            Text('have $have',
                style: QvType.small.copyWith(
                    color: short ? colorScheme.error : muted, height: 1)),
          ]),
        );

    // What the character holds, top right (as the Forge's gold chip).
    Widget balanceChip(Widget icon, String text) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            icon,
            const SizedBox(width: 6),
            Text(text,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1)),
          ]),
        );

    final dustHeld = _held[RuneService.runeDustId] ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            balanceChip(QvIcon(GameIcons.rune, size: 12, color: muted),
                '$dustHeld Rune Dust'),
            const SizedBox(width: 6),
            balanceChip(
                QvIcon(GameIcons.goldCoin,
                    size: 12, color: goldIconColor(context)),
                '$gold gold'),
          ],
        ),
        const SizedBox(height: 12),
        QvSegmentedControl<RunesmithAction>(
          insetType: QvInsetBackgroundType.surface,
          itemSize: 44,
          highlightWidthFraction: 0.94,
          items: const [
            QvSegmentedControlItem(value: RunesmithAction.fuse, label: 'Fuse'),
            QvSegmentedControlItem(
                value: RunesmithAction.craft, label: 'Craft'),
            QvSegmentedControlItem(
                value: RunesmithAction.salvage, label: 'Salvage'),
          ],
          selectedValue: _action,
          onChanged: _select,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(_explainer(_action),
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
        if (outcome != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(outcome,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1.2)),
          ),
        ],
        if (cost != null && cost.material != null) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            costChip(
                QvIcon(GameIcons.goldCoin,
                    size: 12, color: goldIconColor(context)),
                '${cost.gold} gold',
                gold,
                gold < cost.gold),
            costChip(
                Image.asset(cost.material!.image,
                    width: 20,
                    height: 20,
                    filterQuality: FilterQuality.none,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 20)),
                '${cost.materialCount} ${cost.material!.name}',
                _held[cost.material!.id] ?? 0,
                (_held[cost.material!.id] ?? 0) < cost.materialCount),
          ]),
        ],
        const SizedBox(height: 8),
        if (blocked == '')
          QvPixelBox(
            style: style.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
            child: Center(
              child: Text(
                  _action == RunesmithAction.craft
                      ? 'Choose a line to craft'
                      : 'Choose a rune',
                  style: QvType.body.copyWith(color: muted)),
            ),
          )
        else if (blocked != null)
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
            // Salvage destroys a rune, so it's red (Bubble Style).
            buttonColor: _action == RunesmithAction.salvage
                ? ButtonColor.fireRed
                : ButtonColor.primary,
            darkened: _busy,
            onTap: _busy ? null : _run,
            child: Center(
              child: Text(
                  _action == RunesmithAction.salvage
                      ? 'Salvage'
                      : '${_action == RunesmithAction.fuse ? 'Fuse' : 'Craft'}'
                          '  ·  ${cost?.gold ?? 0} gold',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
      ],
    );
  }
}
