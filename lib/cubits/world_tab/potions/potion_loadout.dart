import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/lab/lab_page.dart';
import 'package:questvale/data/models/character_potion.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/potion_service.dart';
import 'package:sqflite/sqflite.dart';

/// The misc potion slots on Town Square's Potions card (vault: Potions,
/// "Misc Potions"; C3): 1 at the Lab (level 20), 2 at Brewing Rank II, 3 at
/// Rank III. Tapping a slot opens its picker. Below level 20 it's one quiet
/// line.
class PotionLoadoutRow extends StatefulWidget {
  const PotionLoadoutRow({super.key});

  @override
  State<PotionLoadoutRow> createState() => _PotionLoadoutRowState();
}

class _PotionLoadoutRowState extends State<PotionLoadoutRow> {
  PotionLoadout? _loadout;
  String? _loadedFor;

  Future<void> _load() async {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) return;
    final loadout = await PotionService(db: context.read<Database>())
        .loadoutOf(character.id, character.level);
    if (mounted) setState(() => _loadout = loadout);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final character = context.watch<PlayerCubit>().state.character;
    final key = character == null ? null : '${character.id}:${character.level}';
    if (key != _loadedFor) {
      _loadedFor = key;
      _load();
    }
    final loadout = _loadout;
    if (character == null || loadout == null) {
      return const SizedBox(height: 44);
    }
    if (loadout.slotCount == 0) {
      return Opacity(
        opacity: 0.5,
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: Text('Misc potions',
                    style: QvType.body.copyWith(color: colorScheme.onSurface)),
              ),
              Text('Opens at level ${BrewingRank.labLevel}',
                  style: QvType.small.copyWith(color: muted)),
            ],
          ),
        ),
      );
    }
    return Row(
      children: [
        for (var i = 0; i < loadout.slotCount; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              await showPotionSlotSheet(context, slot: i);
              await _load();
            },
            child: _SlotWell(potion: loadout.slots[i]),
          ),
        ],
        const SizedBox(width: 12),
        Expanded(
          child: Text(
              loadout.owned.isEmpty
                  ? 'Brew a potion at the Lab'
                  : '${loadout.slots.where((s) => s != null).length} of '
                      '${loadout.slotCount} misc potions',
              style: QvType.small.copyWith(color: muted)),
        ),
      ],
    );
  }
}

class _SlotWell extends StatelessWidget {
  final CharacterPotion? potion;

  const _SlotWell({this.potion});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4);
    const style = QvPixelStyle.standard;
    final brewed = potion == null ? null : Potion.byId(potion!.potionId);
    // 52pt, like the flask well, so the 24px potion art fits at 2pt.
    return SizedBox(
      width: 52,
      height: 52,
      child: QvPixelBox(
        style: style.withRadius(5),
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        child: Center(
          child: brewed == null
              ? QvIcon(QvIcons.plus, size: 16, color: muted)
              : PotionTile(potion: brewed, size: 36),
        ),
      ),
    );
  }
}

/// The picker for misc potion slot [slot]: every brewed potion, the one in
/// this slot ticked; picking one moves it here. Locked while a quest runs.
Future<void> showPotionSlotSheet(BuildContext context, {required int slot}) =>
    showNavAwareModalSheet<void>(
      context,
      builder: (context) => _PotionSlotSheet(slot: slot),
    );

class _PotionSlotSheet extends StatefulWidget {
  final int slot;

  const _PotionSlotSheet({required this.slot});

  @override
  State<_PotionSlotSheet> createState() => _PotionSlotSheetState();
}

class _PotionSlotSheetState extends State<_PotionSlotSheet> {
  late final PotionService _service;
  PotionLoadout? _loadout;
  bool _inQuest = false;

  @override
  void initState() {
    super.initState();
    _service = PotionService(db: context.read<Database>());
    _load();
  }

  Future<void> _load() async {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) return;
    final loadout = await _service.loadoutOf(character.id, character.level);
    final inQuest = await _service.inQuest(character.id);
    if (mounted) {
      setState(() {
        _loadout = loadout;
        _inQuest = inQuest;
      });
    }
  }

  Future<void> _pick(String potionId, int? slot) async {
    final player = context.read<PlayerCubit>();
    final character = player.state.character;
    if (character == null) return;
    await _service.equip(character.id, potionId, slot,
        characterLevel: character.level);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final loadout = _loadout;
    final current = loadout == null || widget.slot >= loadout.slots.length
        ? null
        : loadout.slots[widget.slot];

    Widget body;
    if (loadout == null) {
      body = const SizedBox(height: 120);
    } else if (loadout.owned.isEmpty) {
      body = _line(context, 'Brew a potion at the Lab to equip it here.');
    } else if (_inQuest) {
      body = _line(context, 'Set your potions in town, between quests.');
    } else {
      final owned = [...loadout.owned]..sort((a, b) => Potion.all
          .indexWhere((p) => p.id == a.potionId)
          .compareTo(Potion.all.indexWhere((p) => p.id == b.potionId)));
      body = QvPixelBox(
        style: style,
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < owned.length; i++) ...[
              if (i > 0)
                Container(
                    height: 2,
                    color: colorScheme.onSurface.withValues(alpha: 0.08)),
              _row(context, owned[i], current),
            ],
            if (current != null) ...[
              Container(
                  height: 2,
                  color: colorScheme.onSurface.withValues(alpha: 0.08)),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _pick(current.potionId, null),
                child: SizedBox(
                  height: 48,
                  child: Center(
                    child: Text('Empty this slot',
                        style: QvType.body.copyWith(color: muted)),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            QvSheetHeader(
              title: 'Potion slot ${widget.slot + 1}',
              leading: QvIcon(GameIcons.potion,
                  size: 32, color: colorScheme.onSurface),
            ),
            const SizedBox(height: 8),
            body,
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String text) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
      child: Center(
        child: Text(text,
            textAlign: TextAlign.center,
            style: QvType.body.copyWith(color: muted)),
      ),
    );
  }

  Widget _row(
      BuildContext context, CharacterPotion owned, CharacterPotion? current) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final potion = Potion.byId(owned.potionId);
    if (potion == null) return const SizedBox.shrink();
    final here = current?.potionId == owned.potionId;
    final elsewhere = !here && owned.slot != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: here ? null : () => _pick(owned.potionId, widget.slot),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            PotionTile(potion: potion, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${potion.name} · Lv${owned.level}',
                      style: QvType.body
                          .copyWith(color: colorScheme.onSurface, height: 1.1)),
                  Text(potion.describeAt(owned.level),
                      style: QvType.small.copyWith(color: muted, height: 1.1)),
                ],
              ),
            ),
            if (here)
              QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary)
            else if (elsewhere)
              Text('Slot ${owned.slot! + 1}',
                  style: QvType.small.copyWith(color: muted)),
          ],
        ),
      ),
    );
  }
}
