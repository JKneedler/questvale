import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/equipment_gear_up/equipment_gear_up_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/equipment_gear_up/equipment_gear_up_state.dart';
import 'package:questvale/cubits/world_tab/town/rune_socket_sheet.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:questvale/widgets/qv_equipment_item.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

// Opens a lightweight picker sheet for one equipment slot. Reuses
// EquipmentGearUpCubit's data layer as-is (unlike the old two-tab Gear Up
// page's full 2D overview grid, this sheet is scoped to a single slot from
// the moment it opens — see the Combat & Questing Redesign ticket) —
// onEquipmentSlotSelected is fired immediately on cubit creation instead of
// waiting for a tap on an overview grid that no longer exists.
Future<void> showEquipmentSlotSheet(
  BuildContext context, {
  required EquipmentSlot slot,
  required String label,
  int? ringSlot,
}) {
  final character = context.read<PlayerCubit>().state.character!;
  final db = context.read<Database>();
  return showQvPickerSheetModal(
    context,
    title: label,
    body: BlocProvider<EquipmentGearUpCubit>(
      create: (context) => EquipmentGearUpCubit(db: db, character: character)
        ..onEquipmentSlotSelected(slot, ringSlot: ringSlot),
      child: const _EquipmentSlotSheetBody(),
    ),
  );
}

class _EquipmentSlotSheetBody extends StatelessWidget {
  const _EquipmentSlotSheetBody();

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    return BlocBuilder<EquipmentGearUpCubit, EquipmentGearUpState>(
      builder: (context, state) {
        final cubit = context.read<EquipmentGearUpCubit>();
        final muted = colorScheme.onSurface.withValues(alpha: 0.6);
        Widget label(String text) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(text, style: QvType.body.copyWith(color: muted)),
            );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            label('Equipped'),
            QvEquipmentItem(
              equipment: cubit.selectedSlotEquippedItem,
              isEquipped: true,
              showName: true,
            ),
            if (cubit.selectedSlotEquippedItem != null &&
                RuneSockets.of(cubit.selectedSlotEquippedItem!).isNotEmpty) ...[
              const SizedBox(height: 16),
              label('Runes'),
              _RuneSockets(
                equipment: cubit.selectedSlotEquippedItem!,
                onChanged: () async {
                  final player = context.read<PlayerCubit>();
                  await player.loadCharacter();
                  final updated = player.state.character;
                  if (updated != null) cubit.refreshCharacter(updated);
                },
              ),
            ],
            const SizedBox(height: 16),
            label('In your bag'),
            Expanded(
              child: state.inventoryEquipment.isEmpty
                  ? Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'No other gear for this slot.',
                          style: QvType.body
                              .copyWith(color: colorScheme.onSurface),
                        ),
                      ),
                    )
                  : QvFadingScrollable(
                      child: ListView.separated(
                        padding: const EdgeInsets.only(bottom: 10),
                        itemCount: state.inventoryEquipment.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final equipment = state.inventoryEquipment[index];
                          return QvEquipmentItem(
                            equipment: equipment,
                            showName: true,
                            onTap: () async {
                              await cubit.equipEquipment(equipment);
                              if (!context.mounted) return;
                              context.read<PlayerCubit>().loadCharacter();
                              Navigator.of(context).pop();
                            },
                          );
                        },
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

// The equipped item's sockets, one row each (vault: Runes/Overview,
// "Socketing"): tap one to socket, swap or take out a rune.
class _RuneSockets extends StatelessWidget {
  final Equipment equipment;
  final Future<void> Function() onChanged;

  const _RuneSockets({required this.equipment, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final sockets = RuneSockets.of(equipment);
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      child: Column(
        children: [
          for (var i = 0; i < sockets.length; i++) ...[
            if (i > 0) const RuneRowDivider(),
            Builder(builder: (context) {
              final rune = equipment.runeIn(i);
              Future<void> open() async {
                final changed = await showRuneSocketSheet(context,
                    equipment: equipment, socketIndex: i);
                if (changed) await onChanged();
              }

              if (rune != null) {
                return RuneRow(
                  rune: rune,
                  onTap: open,
                  trailing:
                      QvIcon(QvIcons.chevronRight, size: 16, color: muted),
                );
              }
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(
                      children: [
                        QvRuneTile(family: sockets[i], filled: false),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Empty ${sockets[i].displayName} socket',
                            style: QvType.body.copyWith(color: muted),
                          ),
                        ),
                        QvIcon(QvIcons.chevronRight, size: 16, color: muted),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
