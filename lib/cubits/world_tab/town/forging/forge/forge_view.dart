import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_cubit.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_state.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/repositories/equipment_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/equipment_service.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:sqflite/sqflite.dart';

String _capitalized(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

const _slotLabels = {
  EquipmentSlot.weapon: 'Weapon',
  EquipmentSlot.head: 'Helmet',
  EquipmentSlot.body: 'Chest',
  EquipmentSlot.hands: 'Gloves',
  EquipmentSlot.feet: 'Boots',
  EquipmentSlot.neck: 'Amulet',
  EquipmentSlot.ring: 'Ring',
};

/// The Forge. Two steps in one place: pick a piece of gear from
/// everything you own (filtered by slot with chips), then see exactly what
/// forging it does and what it costs before spending anything.
class ForgeView extends StatefulWidget {
  const ForgeView({super.key});

  @override
  State<ForgeView> createState() => _ForgeViewState();
}

class _ForgeViewState extends State<ForgeView> {
  List<Equipment>? _gear;
  EquipmentSlot? _slot;
  // What the last forge did, shown until another item is chosen.
  String? _result;
  bool _forging = false;

  @override
  void initState() {
    super.initState();
    _loadGear();
  }

  Future<void> _loadGear() async {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) return;
    final gear = await EquipmentRepository(db: context.read<Database>())
        .getEquipmentByCharacterId(character.id);
    if (mounted) setState(() => _gear = gear);
  }

  Future<void> _forge(Equipment before) async {
    if (_forging) return;
    setState(() => _forging = true);
    final forgeCubit = context.read<ForgeCubit>();
    final playerCubit = context.read<PlayerCubit>();
    await forgeCubit.upgradeEquipment();
    await playerCubit.loadCharacter();
    await _loadGear();
    if (!mounted) return;
    final after = forgeCubit.state.selectedEquipment;
    final cls = playerCubit.state.character?.characterClass;
    String? result;
    if (after != null && cls != null && after.tier != before.tier) {
      result = 'Now Tier ${Equipment.tierNumeral(after.tier)}'
          '  ·  ${after.itemName(after.type, cls)}';
    } else if (after != null && after.rarity != before.rarity) {
      final oldIds = before.statModifiers.map((m) => m.id).toSet();
      final added =
          after.statModifiers.where((m) => !oldIds.contains(m.id)).toList();
      result = 'Now ${_capitalized(after.rarity.name)}'
          '${added.isEmpty ? '' : '  ·  New: ${added.map((m) => m.valueString(after.tier)).join(', ')}'}';
    }
    setState(() {
      _forging = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final forgeState = context.watch<ForgeCubit>().state;
    final selected = forgeState.selectedEquipment;
    final picking = selected == null ||
        forgeState.currentLocation == ForgePageLocation.selectEquipment;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: picking ? _buildPicker(context) : _buildForge(context, selected),
    );
  }

  Widget _goldChip(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final gold = context.watch<PlayerCubit>().state.character?.gold ?? 0;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      compact: true,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          QvIcon(GameIcons.goldCoin, size: 12, color: goldIconColor(context)),
          const SizedBox(width: 6),
          Text('$gold gold',
              style: QvType.body
                  .copyWith(color: colorScheme.onSurface, height: 1)),
        ],
      ),
    );
  }

  Widget _buildPicker(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final character = context.watch<PlayerCubit>().state.character;
    final gear = _gear;
    final equippedIds = <String>{
      if (character != null)
        for (final e in [
          character.equippedWeapon,
          character.equippedHelmet,
          character.equippedChestplate,
          character.equippedGloves,
          character.equippedBoots,
          character.equippedAmulet,
          character.equippedRing1,
          character.equippedRing2,
        ])
          if (e != null) e.id,
    };
    final shown = (gear ?? const <Equipment>[])
        .where((e) => _slot == null || e.type.slot == _slot)
        .toList()
      // What you're wearing first, then the rarest.
      ..sort((a, b) {
        final wa = equippedIds.contains(a.id) ? 0 : 1;
        final wb = equippedIds.contains(b.id) ? 0 : 1;
        if (wa != wb) return wa - wb;
        return b.rarity.index - a.rarity.index;
      });

    return Column(
      key: const ValueKey('picker'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Row(
            children: [
              Expanded(
                child: Text('Choose gear to forge',
                    style: QvType.body.copyWith(color: muted)),
              ),
              _goldChip(context),
            ],
          ),
        ),
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _SlotChip(
                label: 'All',
                selected: _slot == null,
                onTap: () => setState(() => _slot = null),
              ),
              for (final entry in _slotLabels.entries)
                _SlotChip(
                  label: entry.value,
                  selected: _slot == entry.key,
                  onTap: () => setState(() => _slot = entry.key),
                ),
            ],
          ),
        ),
        Expanded(
          child: gear == null
              ? const SizedBox.shrink()
              : shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                      child: Text(
                        gear.isEmpty
                            ? 'No gear yet. Quests drop it.'
                            : 'No gear for this slot.',
                        style:
                            QvType.body.copyWith(color: colorScheme.onSurface),
                      ),
                    )
                  : QvFadingScrollable(
                      child: ListView.separated(
                        padding: const EdgeInsets.only(top: 4, bottom: 16),
                        itemCount: shown.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final equipment = shown[index];
                          return QvEquipmentItem(
                            equipment: equipment,
                            showName: true,
                            isEquipped: equippedIds.contains(equipment.id),
                            showEquippedTag: true,
                            onTap: () {
                              setState(() => _result = null);
                              context
                                  .read<ForgeCubit>()
                                  .onEquipmentSelected(equipment);
                            },
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildForge(BuildContext context, Equipment equipment) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final gold = context.watch<PlayerCubit>().state.character?.gold ?? 0;
    final forgeState = context.watch<ForgeCubit>().state;
    final cls = context.watch<PlayerCubit>().state.character?.characterClass ??
        CharacterClass.mage;
    final action = forgeState.action;
    final maxed = forgeState.atCeiling;
    final cost = forgeState.cost;
    final held = forgeState.materialHeld;

    Widget plainChip(String label) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceContainerColors,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 11, 8),
          child: Text(label,
              style: QvType.body
                  .copyWith(color: colorScheme.onSurface, height: 1)),
        );

    Widget rarityChip(Rarity rarity) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.surfaceContainerColors,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 11, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, color: rarity.pixelColors.main),
              const SizedBox(width: 6),
              Text(_capitalized(rarity.name),
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ],
          ),
        );

    Widget well(Widget child) => QvPixelBox(
          style: style,
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          padding: const EdgeInsets.all(14),
          child: child,
        );

    final materialName = cost?.material?.name ?? 'materials';
    final String? blocked;
    switch (forgeState.blockFor(gold)) {
      case ForgeBlock.alreadyLegendary:
        blocked = 'Already Legendary';
        break;
      case ForgeBlock.highestTier:
        blocked = 'Highest tier';
        break;
      case ForgeBlock.notEnoughMaterials:
        blocked = 'Needs ${cost!.materialCount} $materialName — you have $held';
        break;
      case ForgeBlock.notEnoughGold:
        blocked = 'Not enough gold';
        break;
      case null:
        // Still loading the price: hold the button back until it's known.
        blocked = cost == null && !maxed ? '' : null;
        break;
    }

    // A cost chip: what it takes, and how much of it you hold.
    Widget costChip(
            {required Widget icon,
            required String label,
            required int have,
            required bool short}) =>
        QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 11, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 6),
              Text(label,
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1)),
              const SizedBox(width: 6),
              Text('have $have',
                  style: QvType.small.copyWith(
                      color: short ? colorScheme.error : muted, height: 1)),
            ],
          ),
        );

    return Column(
      key: const ValueKey('forge'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context.read<ForgeCubit>().startSelectingEquipment(),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    QvIcon(QvIcons.chevronLeft, color: muted, size: 12),
                    const SizedBox(width: 6),
                    Text('Change gear',
                        style:
                            QvType.body.copyWith(color: colorScheme.onSurface)),
                  ],
                ),
              ),
            ),
            const Spacer(),
            _goldChip(context),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(
          child: QvFadingScrollable(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                QvEquipmentItem(equipment: equipment, showName: true),
                const SizedBox(height: 12),
                QvSegmentedControl<ForgeAction>(
                  insetType: QvInsetBackgroundType.surface,
                  itemSize: 44,
                  highlightWidthFraction: 0.94,
                  items: const [
                    QvSegmentedControlItem(
                        value: ForgeAction.rarity, label: 'Rarity'),
                    QvSegmentedControlItem(
                        value: ForgeAction.tier, label: 'Tier'),
                  ],
                  selectedValue: action,
                  onChanged: (action) =>
                      context.read<ForgeCubit>().selectAction(action),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: Text(_actionExplainer(action),
                      style: QvType.small.copyWith(color: muted, height: 1.2)),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 8),
                  well(Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: QvIcon(QvIcons.tick,
                            size: 16, color: colorScheme.primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Forged. $_result',
                            style: QvType.body.copyWith(
                                color: colorScheme.onSurface, height: 1.2)),
                      ),
                    ],
                  )),
                ],
                if (!maxed) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                    child: Text('Forging will',
                        style: QvType.body.copyWith(color: muted)),
                  ),
                  well(action == ForgeAction.rarity
                      ? _rarityOutcome(context, equipment, rarityChip)
                      : _tierOutcome(context, equipment, cls, plainChip)),
                  if (cost != null) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                      child: Text('Cost',
                          style: QvType.body.copyWith(color: muted)),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        costChip(
                          icon: QvIcon(GameIcons.goldCoin,
                              size: 12, color: goldIconColor(context)),
                          label: '${cost.gold} gold',
                          have: gold,
                          short: gold < cost.gold,
                        ),
                        if (cost.material != null)
                          costChip(
                            icon: Image.asset(cost.material!.image,
                                width: 20,
                                height: 20,
                                filterQuality: FilterQuality.none,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox(width: 20)),
                            label:
                                '${cost.materialCount} ${cost.material!.name}',
                            have: held,
                            short: held < cost.materialCount,
                          ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (blocked == '')
          const SizedBox(height: 56)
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
            buttonColor: ButtonColor.primary,
            darkened: _forging,
            onTap: _forging ? null : () => _forge(equipment),
            child: Center(
              child: Text('Forge  ·  ${cost?.gold ?? 0} gold',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
      ],
    );
  }

  // What the chosen action does, in a sentence or two, for players who
  // haven't forged before.
  static String _actionExplainer(ForgeAction action) {
    switch (action) {
      case ForgeAction.rarity:
        return 'Rarity sets how many modifiers an item has. Each step adds '
            'one random modifier, valued at the item\'s tier. Legendary is '
            'the highest.';
      case ForgeAction.tier:
        return 'Tier sets how strong an item is. Raising it makes its base '
            'stat and every modifier stronger, and it keeps everything it '
            'has. It costs the next tier\'s shards, which drop in that '
            'tier\'s zones.';
    }
  }

  Widget _outcomeArrow(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: QvIcon(QvIcons.arrowRight,
            size: 16,
            color:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)),
      );

  // Raise Rarity's "Forging will": current → next rarity, one new
  // modifier.
  Widget _rarityOutcome(BuildContext context, Equipment equipment,
      Widget Function(Rarity) rarityChip) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            rarityChip(equipment.rarity),
            _outcomeArrow(context),
            rarityChip(Rarity.values[equipment.rarity.index + 1]),
          ],
        ),
        const SizedBox(height: 12),
        Text('Add 1 new random modifier',
            style: QvType.body.copyWith(color: colorScheme.onSurface)),
        const SizedBox(height: 4),
        Text('This can\'t be undone.',
            style: QvType.small.copyWith(color: muted)),
      ],
    );
  }

  // Raise Tier's "Forging will": current → next tier, the new name, the
  // base stats' old → new values, and every modifier growing.
  Widget _tierOutcome(BuildContext context, Equipment equipment,
      CharacterClass cls, Widget Function(String) chip) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final raised = EquipmentService.raisedTier(equipment);
    final body = QvType.body.copyWith(color: colorScheme.onSurface);
    Widget change(String label, int from, int to) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('$label $from → $to', style: body),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            chip('Tier ${Equipment.tierNumeral(equipment.tier)}'),
            _outcomeArrow(context),
            chip('Tier ${Equipment.tierNumeral(raised.tier)}'),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child:
              Text('Becomes ${raised.itemName(raised.type, cls)}', style: body),
        ),
        if (equipment.attackPower > 0)
          change('Attack', equipment.attackPower, raised.attackPower),
        if (equipment.armorValue > 0)
          change('Armor', equipment.armorValue, raised.armorValue),
        Text('Every modifier gets stronger. Keeps all modifiers.',
            style: body.copyWith(height: 1.1)),
        const SizedBox(height: 4),
        Text('This can\'t be undone.',
            style: QvType.small.copyWith(color: muted)),
      ],
    );
  }
}

class _SlotChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SlotChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    // The chip is small; the padded detector gives a full-height target.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Center(
          child: QvPixelBox(
            style: style.withRadius(5),
            colors: selected ? theme.primaryColors : theme.surfaceColors,
            compact: true,
            padding: EdgeInsets.fromLTRB(12, 6, 12, 6 + depth),
            child: Text(
              label,
              style: QvType.body.copyWith(
                color: selected ? colorScheme.onPrimary : colorScheme.onSurface,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
