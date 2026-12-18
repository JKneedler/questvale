import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_state.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/widgets/qv_skill_button.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

// Opens a lightweight picker sheet for one active-skill loadout slot —
// mirrors equipment_slot_sheet.dart's shape/reasoning exactly, just for
// skills: reuses SkillsGearUpCubit's data layer (assignSkillToSlot/
// clearLoadoutSlot) and SkillSlotAssignmentList's owned-actives picker
// rather than duplicating either. Scoped to a single slot from the moment
// it opens, same as the equipment sheet. This is Town Square's SkillsRow's
// only entry point for reassigning a slot now — the full Skill Tree page
// dropped its own redundant Loadout section/slot cards (per feedback,
// SkillsRow already covers the same job) rather than opening this sheet
// from two places.
Future<void> showSkillSlotSheet(BuildContext context,
    {required int slotNumber}) {
  final character = context.read<PlayerCubit>().state.character!;
  final db = context.read<Database>();
  final gameData = context.read<GameData>();
  final playerCubit = context.read<PlayerCubit>();
  return showQvPickerSheetModal(
    context,
    title: 'Slot $slotNumber',
    body: BlocProvider<SkillsGearUpCubit>(
      create: (context) => SkillsGearUpCubit(
        db: db,
        gameData: gameData,
        playerCubit: playerCubit,
        character: character,
      ),
      child: Builder(
        builder: (context) => SkillSlotAssignmentList(
          slotNumber: slotNumber,
          onAssigned: () => Navigator.of(context).pop(),
        ),
      ),
    ),
  );
}

// The owned-actives picker for one loadout slot — a "Clear Slot" entry (if
// it's currently occupied) followed by every active skill the character
// owns, tapping one assigns it via SkillsGearUpCubit. onAssigned fires
// after a successful assign/clear so the caller can close whatever's
// hosting this (showSkillSlotSheet above pops the sheet).
class SkillSlotAssignmentList extends StatelessWidget {
  final int slotNumber;
  final VoidCallback? onAssigned;
  const SkillSlotAssignmentList(
      {super.key, required this.slotNumber, this.onAssigned});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final gameData = context.read<GameData>();
    return BlocBuilder<SkillsGearUpCubit, SkillsGearUpState>(
      builder: (context, state) {
        final cubit = context.read<SkillsGearUpCubit>();
        final character = state.character;
        final ownedActives = character.skills
            .where((cs) =>
                gameData.getSkillDataById(cs.skillId).type == SkillType.active)
            .toList();
        final currentlyAssigned = character.activeSkillSlotAt(slotNumber);

        // Which slot (if any) each owned active is already sitting in — so
        // a skill assigned elsewhere can be labeled "move" rather than
        // silently relocated with no warning when tapped. A skill can only
        // ever occupy one slot (Character.copyWithActiveSkillSlot enforces
        // this), so this is at most a 1:1 map.
        final assignedSlotBySkillId = <String, int>{
          for (var slot = 1; slot <= 5; slot++)
            if (character.activeSkillSlotAt(slot) != null)
              character.activeSkillSlotAt(slot)!.skillId: slot,
        };

        final pixelStyle = QvPixelStyleScope.of(context);
        if (pixelStyle != null && pixelStyle.bubbleLayout) {
          final theme = context.watch<ThemeCubit>().state.theme;
          final muted = colorScheme.onSurface.withValues(alpha: 0.6);
          Widget well({required VoidCallback onTap, required Widget child}) =>
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: QvPixelBox(
                    style: pixelStyle.withRadius(5),
                    colors: theme.wellColors,
                    kind: QvPixelBoxKind.inset,
                    padding: const EdgeInsets.all(10),
                    child: child,
                  ),
                ),
              );
          return QvFadingScrollable(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                if (ownedActives.isEmpty)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: Text(
                      'No active skills owned yet. Unlock one in the '
                      'skill tree.',
                      style: QvType.body.copyWith(color: colorScheme.onSurface),
                    ),
                  ),
                for (final characterSkill in ownedActives)
                  Builder(builder: (context) {
                    final skillData =
                        gameData.getSkillDataById(characterSkill.skillId);
                    final inSlot =
                        assignedSlotBySkillId[characterSkill.skillId];
                    final here = inSlot == slotNumber;
                    return well(
                      onTap: () async {
                        await cubit.assignSkillToSlot(
                            slotNumber, characterSkill);
                        onAssigned?.call();
                      },
                      child: Row(
                        children: [
                          IgnorePointer(
                            child: QvSkillButton(
                              width: 48,
                              height: 48,
                              skillIconPath: skillData.iconPath,
                              skillButtonColor: skillData.buttonColor,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  skillData.name,
                                  style: QvType.body.copyWith(
                                    color: here
                                        ? colorScheme.primary
                                        : colorScheme.onSurface,
                                    height: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  inSlot == null
                                      ? 'LVL ${characterSkill.level}'
                                      : here
                                          ? 'LVL ${characterSkill.level}  ·  In this slot'
                                          : 'LVL ${characterSkill.level}  ·  Moves from slot $inSlot',
                                  style: QvType.small.copyWith(color: muted),
                                ),
                              ],
                            ),
                          ),
                          if (here)
                            QvPixelCheckMark(
                                size: 18, color: colorScheme.primary),
                        ],
                      ),
                    );
                  }),
                if (currentlyAssigned != null)
                  well(
                    onTap: () async {
                      await cubit.clearLoadoutSlot(slotNumber);
                      onAssigned?.call();
                    },
                    child: SizedBox(
                      height: 28,
                      child: Center(
                        child: Text(
                          'Clear slot',
                          style: QvType.body.copyWith(color: colorScheme.error),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        return QvFadingScrollable(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              if (currentlyAssigned != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: GestureDetector(
                    onTap: () async {
                      await cubit.clearLoadoutSlot(slotNumber);
                      onAssigned?.call();
                    },
                    child: QvCardBorder(
                      type: QvCardBorderType.surface,
                      padding: const EdgeInsets.all(8),
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: Text('Clear Slot',
                              style: TextStyle(color: colorScheme.onSurface)),
                        ),
                      ),
                    ),
                  ),
                ),
              if (ownedActives.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text('No active skills owned yet',
                        style: TextStyle(color: colorScheme.onSurface)),
                  ),
                ),
              for (final characterSkill in ownedActives)
                Builder(builder: (context) {
                  final skillData =
                      gameData.getSkillDataById(characterSkill.skillId);
                  final assignedElsewhere =
                      assignedSlotBySkillId[characterSkill.skillId];
                  final label = assignedElsewhere != null &&
                          assignedElsewhere != slotNumber
                      ? '${skillData.name} (Lv ${characterSkill.level}) — move from Slot $assignedElsewhere'
                      : '${skillData.name} (Lv ${characterSkill.level})';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: GestureDetector(
                      onTap: () async {
                        await cubit.assignSkillToSlot(
                            slotNumber, characterSkill);
                        onAssigned?.call();
                      },
                      child: QvCardBorder(
                        type: QvCardBorderType.surface,
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            QvSkillButton(
                              width: 48,
                              height: 48,
                              skillIconPath: skillData.iconPath,
                              skillButtonColor: skillData.buttonColor,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(label,
                                  style:
                                      TextStyle(color: colorScheme.onSurface)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}
