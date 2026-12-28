import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/cubits/settings/settings_cubit.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/stat_modifier.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/gear_builder.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

const _tierNames = ['I', 'II', 'III', 'IV', 'V', 'VI'];

String _rarityLabel(Rarity r) => r.name[0].toUpperCase() + r.name.substring(1);

/// Developer → Gear builder (vault: Account Page, "Gear builder"): any item
/// the class could drop. Item, tier, rarity, base stat, then exactly the
/// rarity's number of modifiers from the slot's pool. Create puts it in the
/// bag; Create and equip also wears it.
class GearBuilderSheet extends StatefulWidget {
  const GearBuilderSheet({super.key});

  @override
  State<GearBuilderSheet> createState() => _GearBuilderSheetState();
}

class _GearBuilderSheetState extends State<GearBuilderSheet> {
  late final _character = context.read<SettingsCubit>().state.character;
  late EquipmentType _type =
      EquipmentType.availableEquipmentTypes(_character.characterClass).first;
  int _tier = 1;
  Rarity _rarity = Rarity.legendary;
  BaseStatPick _baseStat = BaseStatPick.high;
  List<StatModifierType> _modifiers = [];
  bool _busy = false;

  int get _count =>
      GearBuilder.modifierCount(_rarity, _type, _character.characterClass);

  // Changing the item or rarity keeps only the picks still allowed.
  void _keepValidPicks() {
    final pool = GearBuilder.poolFor(_type, _character.characterClass);
    _modifiers =
        _modifiers.where(pool.contains).take(_count).toList(growable: true);
  }

  Equipment? get _preview => GearBuilder.problemWith(
            characterClass: _character.characterClass,
            type: _type,
            tier: _tier,
            rarity: _rarity,
            modifiers: _modifiers,
          ) ==
          null
      ? GearBuilder.build(
          character: _character,
          type: _type,
          tier: _tier,
          rarity: _rarity,
          modifiers: _modifiers,
          baseStat: _baseStat,
        )
      : null;

  Future<void> _create({required bool equip}) async {
    final item = _preview;
    if (item == null || _busy) return;
    setState(() => _busy = true);
    await context.read<SettingsCubit>().createGear(item, equip: equip);
    if (!mounted) return;
    showMessageToast(
        context,
        equip
            ? 'Made and equipped ${item.itemName(_type, _character.characterClass)}'
            : 'Made ${item.itemName(_type, _character.characterClass)}');
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final cls = _character.characterClass;
    final pool = GearBuilder.poolFor(_type, cls);
    final full = _modifiers.length >= _count;
    final preview = _preview;
    final hasBaseStat =
        _type.slot == EquipmentSlot.weapon || _type.hasBaseArmor;

    Widget primary(String label, VoidCallback? onTap, {bool main = false}) =>
        Expanded(
          child: QvButton(
            height: 52,
            buttonColor:
                main ? ButtonColor.primary : ButtonColor.surfaceContainer,
            darkened: onTap == null,
            onTap: onTap,
            child: Center(
              child: Text(label,
                  style: QvType.body.copyWith(
                      color: main
                          ? colorScheme.onPrimary
                          : colorScheme.onSurface)),
            ),
          ),
        );

    return DevSheetShell(
      title: 'Gear builder',
      children: [
        const DevLabel('Item'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final type in EquipmentType.availableEquipmentTypes(cls))
            DevChoiceChip(
              label: Equipment.baseNameFor(type, cls),
              selected: type == _type,
              onTap: () => setState(() {
                _type = type;
                _keepValidPicks();
              }),
            ),
        ]),
        const DevLabel('Tier'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var t = GearBuilder.minTier; t <= GearBuilder.maxTier; t++)
            DevChoiceChip(
              label: _tierNames[t - 1],
              selected: t == _tier,
              onTap: () => setState(() => _tier = t),
            ),
        ]),
        const DevLabel('Rarity'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final r in Rarity.values)
            DevChoiceChip(
              label: _rarityLabel(r),
              swatch: r.pixelColors.main,
              selected: r == _rarity,
              onTap: () => setState(() {
                _rarity = r;
                _keepValidPicks();
              }),
            ),
        ]),
        if (hasBaseStat) ...[
          DevLabel(_type.slot == EquipmentSlot.weapon ? 'Attack' : 'Armor'),
          Wrap(spacing: 6, children: [
            for (final pick in BaseStatPick.values)
              DevChoiceChip(
                label: const {
                  BaseStatPick.low: 'Low',
                  BaseStatPick.mid: 'Mid',
                  BaseStatPick.high: 'High',
                }[pick]!,
                selected: pick == _baseStat,
                onTap: () => setState(() => _baseStat = pick),
              ),
          ]),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 0, 6),
          child: Row(
            children: [
              Expanded(
                child: Text('Modifiers ${_modifiers.length} / $_count',
                    style: QvType.body.copyWith(color: muted)),
              ),
              if (_modifiers.isNotEmpty)
                DevChoiceChip(
                  label: 'Clear',
                  selected: false,
                  onTap: () => setState(() => _modifiers = []),
                ),
              const SizedBox(width: 6),
              DevChoiceChip(
                label: 'Random',
                selected: false,
                enabled: !full,
                onTap: () => setState(() {
                  _modifiers = GearBuilder.fillRandom(
                    characterClass: cls,
                    type: _type,
                    rarity: _rarity,
                    picks: _modifiers,
                  );
                }),
              ),
            ],
          ),
        ),
        if (_count == 0)
          Text('A Common item has no modifiers.',
              style: QvType.small.copyWith(color: muted))
        else
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final type in pool)
              DevChoiceChip(
                label: type.displayName,
                selected: _modifiers.contains(type),
                enabled: !full,
                onTap: () => setState(() {
                  _modifiers.contains(type)
                      ? _modifiers.remove(type)
                      : _modifiers.add(type);
                }),
              ),
          ]),
        const SizedBox(height: 12),
        if (preview != null)
          QvEquipmentItem(
              equipment: preview,
              showName: true,
              // Dev sheets open above the game's providers (no PlayerCubit).
              characterClass: _character.characterClass)
        else
          Text(
              'Pick ${_count - _modifiers.length} more '
              '${_count - _modifiers.length == 1 ? 'modifier' : 'modifiers'}.',
              style: QvType.small.copyWith(color: muted)),
        const SizedBox(height: 12),
        Row(children: [
          primary('Create',
              preview == null || _busy ? null : () => _create(equip: false)),
          const SizedBox(width: 8),
          primary('Create and equip',
              preview == null || _busy ? null : () => _create(equip: true),
              main: true),
        ]),
      ],
    );
  }
}
