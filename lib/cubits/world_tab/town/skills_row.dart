import 'package:flutter/material.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_page.dart';

// Opens SkillsGearUpPage's tier grid (browsing/unlocking/upgrading skills;
// its own Loadout section was dropped as redundant with this row, see the
// Combat & Questing Redesign ticket) in a picker sheet — wrapped in a
// Column since SkillsGearUpPage's own root is `Expanded(child: ...)`, which
// needs a Flex ancestor to size against (QvPickerSheet's
// scrollableBody: false gives it a bounded Positioned.fill, not a Flex, on
// its own).
void showSkillsSheet(BuildContext context) {
  showQvPickerSheetModal(
    context,
    title: 'Skills',
    body: const Column(children: [SkillsGearUpPage()]),
  );
}
