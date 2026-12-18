import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_state.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/services/skill_progression_service.dart';
import 'package:questvale/widgets/qv_skill_button.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

String _percentText(double value) => '${(value * 100).round()}%';

String _capitalize(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

// SkillData.cooldown is in fractional hours (e.g. 0.5 for Firebolt) — see
// its own doc comment. 0/null both mean "no cooldown" (Arcane Bolt).
String _cooldownText(double? cooldownHours) {
  final hours = cooldownHours ?? 0;
  if (hours <= 0) return 'None';
  final wholeHours = hours.floor();
  final minutes = ((hours % 1) * 60).round();
  if (wholeHours == 0) return '${minutes}m';
  if (minutes == 0) return '${wholeHours}h';
  return '${wholeHours}h ${minutes}m';
}

// Dart 2.19 (this project's SDK floor) doesn't have switch expressions —
// a plain if-chain over SkillUnlockBlockReason instead.
String _unlockLabel(SkillUnlockBlockReason? blockReason, SkillData skill) {
  if (blockReason == SkillUnlockBlockReason.tierLocked) {
    return 'Locked until Level ${SkillProgressionService.requiredLevelForTier(skill.tier)}';
  }
  if (blockReason == SkillUnlockBlockReason.insufficientPoints) {
    return 'Need a Skill Point';
  }
  if (blockReason == SkillUnlockBlockReason.alreadyOwned) {
    return 'Owned';
  }
  return 'Unlock — 1 pt';
}

class SkillsGearUpPage extends StatelessWidget {
  const SkillsGearUpPage({super.key});

  @override
  Widget build(BuildContext context) {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return BlocProvider<SkillsGearUpCubit>(
      create: (context) => SkillsGearUpCubit(
        db: context.read<Database>(),
        gameData: context.read<GameData>(),
        playerCubit: context.read<PlayerCubit>(),
        character: character,
      ),
      child: const SkillsGearUpView(),
    );
  }
}

class SkillsGearUpView extends StatelessWidget {
  const SkillsGearUpView({super.key});

  @override
  Widget build(BuildContext context) {
    final gameData = context.read<GameData>();
    return BlocBuilder<SkillsGearUpCubit, SkillsGearUpState>(
      builder: (context, state) {
        final classSkills = gameData.skills
            .where((skill) =>
                skill.characterClass == state.character.characterClass)
            .toList();
        final tiers = classSkills.map((skill) => skill.tier).toSet().toList()
          ..sort();
        if (QvPixelStyleScope.of(context)?.bubbleLayout ?? false) {
          return Expanded(
            child: _BubbleSkillTree(
              character: state.character,
              tiers: tiers,
              classSkills: classSkills,
              expandedSkillId: state.expandedSkillId,
            ),
          );
        }
        return Expanded(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Skill Points: ${state.character.skillPoints}',
                  style: QvTextStyles.sectionTitle
                      .copyWith(color: SKILL_POINTS_COLOR),
                ),
              ),
              Expanded(
                child: QvFadingScrollable(
                  child: ListView.builder(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    itemCount: tiers.length,
                    itemBuilder: (context, index) {
                      final tier = tiers[index];
                      final skillsInTier = classSkills
                          .where((skill) => skill.tier == tier)
                          .toList();
                      return _TierSection(tier: tier, skills: skillsInTier);
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TierSection extends StatelessWidget {
  final int tier;
  final List<SkillData> skills;
  const _TierSection({required this.tier, required this.skills});

  @override
  Widget build(BuildContext context) {
    final character = context.watch<SkillsGearUpCubit>().state.character;
    final requiredLevel = SkillProgressionService.requiredLevelForTier(tier);
    final tierLocked = character.level < requiredLevel;

    final actives =
        skills.where((skill) => skill.type == SkillType.active).toList();
    final passives =
        skills.where((skill) => skill.type == SkillType.passive).toList();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TierHeader(
            label: tierLocked
                ? 'Tier $tier — Locked until Level $requiredLevel'
                : 'Tier $tier',
            dimmed: tierLocked,
          ),
          const SizedBox(height: 6),
          ..._skillRows(actives, tierLocked),
          // Passives are always grouped together on their own row(s),
          // after every active row, regardless of how many of each a
          // tier has — see the Skills UI ticket's subtask 3.
          if (passives.isNotEmpty) ..._skillRows(passives, tierLocked),
        ],
      ),
    );
  }

  List<Widget> _skillRows(List<SkillData> group, bool tierLocked) {
    const columns = 3;
    final rows = <Widget>[];
    for (var i = 0; i < group.length; i += columns) {
      final rowSkills = group.sublist(
          i, i + columns > group.length ? group.length : i + columns);
      rows.add(_SkillRow(rowSkills: rowSkills, tierLocked: tierLocked));
    }
    return rows;
  }
}

// Centered label with divider lines extending to either side — same
// "---- Tier 1 ----" shape as combat_status_card.dart's _SectionHeader,
// just a size up (this screen has one section per tier instead of two
// fixed sections total, so a slightly bigger label reads better as the
// primary heading on the page).
class _TierHeader extends StatelessWidget {
  final String label;
  final bool dimmed;
  const _TierHeader({required this.label, this.dimmed = false});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textColor = dimmed
        ? colorScheme.onSurface.withValues(alpha: 0.5)
        : colorScheme.primary;
    final dividerColor = dimmed
        ? colorScheme.onSurface.withValues(alpha: 0.15)
        : colorScheme.primary.withValues(alpha: 0.4);
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: dividerColor)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            label,
            style: QvTextStyles.emphasis.copyWith(color: textColor),
          ),
        ),
        Expanded(child: Container(height: 1, color: dividerColor)),
      ],
    );
  }
}

class _SkillRow extends StatelessWidget {
  final List<SkillData> rowSkills;
  final bool tierLocked;
  const _SkillRow({required this.rowSkills, required this.tierLocked});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SkillsGearUpCubit, SkillsGearUpState>(
      builder: (context, state) {
        final expandedSkill = rowSkills
            .firstWhereOrNull((skill) => skill.id == state.expandedSkillId);
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final skill in rowSkills)
                    _SkillGridIcon(
                        skill: skill,
                        tierLocked: tierLocked,
                        character: state.character),
                ],
              ),
              if (expandedSkill != null)
                _SkillDetailPanel(
                    skill: expandedSkill,
                    tierLocked: tierLocked,
                    character: state.character),
            ],
          ),
        );
      },
    );
  }
}

class _SkillGridIcon extends StatelessWidget {
  final SkillData skill;
  final bool tierLocked;
  final Character character;
  const _SkillGridIcon(
      {required this.skill, required this.tierLocked, required this.character});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final owned =
        character.skills.firstWhereOrNull((s) => s.skillId == skill.id);
    return Column(
      children: [
        QvSkillButton(
          skillIconPath: skill.iconPath,
          skillButtonColor: skill.buttonColor,
          darkened: tierLocked,
          onTap: () =>
              context.read<SkillsGearUpCubit>().toggleExpanded(skill.id),
        ),
        SizedBox(
          height: 16,
          child: owned != null
              ? Text('Lv ${owned.level}',
                  style: TextStyle(fontSize: 12, color: colorScheme.onSurface))
              : null,
        ),
      ],
    );
  }
}

class _SkillDetailPanel extends StatelessWidget {
  final SkillData skill;
  final bool tierLocked;
  final Character character;
  const _SkillDetailPanel({
    required this.skill,
    required this.tierLocked,
    required this.character,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final cubit = context.read<SkillsGearUpCubit>();
    final owned =
        character.skills.firstWhereOrNull((s) => s.skillId == skill.id);
    final previewLevel = owned?.level ?? 1;

    final description = skill.type == SkillType.active
        ? cubit.skillService
            .getSkillById(skill.id, level: previewLevel)
            .description
        : cubit.skillService
            .getPassiveSkillById(skill.id, level: previewLevel)
            .description;

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      // QvCardBorder, not QvMetalCornerBorder — this panel sits in a
      // ListView.builder item, an unbounded-height context.
      // QvMetalCornerBorder's FractionallySizedBox needs a bounded height
      // to size against and crashes here; QvCardBorder is built to size
      // off its child's own content in exactly this situation (see its
      // own doc comment).
      child: QvCardBorder(
        type: QvCardBorderType.primary,
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(skill.name,
                style: QvTextStyles.sectionTitle
                    .copyWith(color: colorScheme.onSurface)),
            const SizedBox(height: 4),
            Text(description,
                style:
                    QvTextStyles.body.copyWith(color: colorScheme.onSurface)),
            // AP cost/cooldown are only ever set on actives — skill.apCost
            // is null for every passive (see skills.json), so this line is
            // naturally omitted for them rather than needing its own
            // skill.type check.
            if (skill.apCost != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                    'AP Cost: ${skill.apCost} • Cooldown: ${_cooldownText(skill.cooldown)}',
                    style: QvTextStyles.caption.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.75))),
              ),
            const SizedBox(height: 8),
            ..._statLines(skill, previewLevel, owned != null)
                .map((line) => Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(line,
                          style: QvTextStyles.caption
                              .copyWith(color: colorScheme.onSurface)),
                    )),
            const SizedBox(height: 8),
            _ActionButton(
                skill: skill,
                owned: owned,
                tierLocked: tierLocked,
                character: character),
          ],
        ),
      ),
    );
  }

  // One line per real effect component the skill declares, showing its
  // value at previewLevel — and, once owned, the value it would become at
  // the next level, so upgrading has a concrete "what this increases"
  // preview rather than just a level number. Reads SkillData's effect
  // components directly (via SkillEffectComponent.valueAtLevel and
  // StatModifierType.skillTierValue) rather than building a full
  // BaseActiveSkill/BasePassiveSkill instance, since not every kind maps
  // onto that class hierarchy the same way (a passive has no damage
  // effect, an active has no statModifier effect, etc).
  List<String> _statLines(SkillData skill, int currentLevel, bool owned) {
    final nextLevel = currentLevel + 1;
    final lines = <String>[];

    String line(String label, double curVal, double nextVal,
        {bool isPercent = true}) {
      final curText =
          isPercent ? _percentText(curVal) : curVal.round().toString();
      final nextText =
          isPercent ? _percentText(nextVal) : nextVal.round().toString();
      return owned ? '$label: $curText → $nextText' : '$label: $curText';
    }

    final damage = skill.damageEffect;
    if (damage != null) {
      lines.add(line('${damage.damageType?.name ?? 'Weapon Type'} Damage',
          damage.valueAtLevel(currentLevel), damage.valueAtLevel(nextLevel)));
    }
    final shield = skill.shieldEffect;
    if (shield != null) {
      lines.add(line('Shield (Max HP)', shield.valueAtLevel(currentLevel),
          shield.valueAtLevel(nextLevel)));
    }
    for (final chance in skill.statusEffectChances) {
      lines.add(line(
          '${_capitalize(chance.statusEffectType?.name ?? 'Status')} Chance',
          chance.valueAtLevel(currentLevel),
          chance.valueAtLevel(nextLevel)));
    }
    for (final mod in skill.statModifierEffects) {
      final type = mod.statModifierType;
      // Inert data (Mote Potency today) — no real StatModifierType means
      // nothing is actually consumed for it yet, so there's no honest
      // number to preview here.
      if (type == null) continue;
      lines.add(line(type.displayName, type.skillTierValue(currentLevel),
          type.skillTierValue(nextLevel),
          isPercent: type.isPercentage()));
    }
    return lines;
  }
}

class _ActionButton extends StatelessWidget {
  final SkillData skill;
  final CharacterSkill? owned;
  final bool tierLocked;
  final Character character;
  const _ActionButton({
    required this.skill,
    required this.owned,
    required this.tierLocked,
    required this.character,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final cubit = context.read<SkillsGearUpCubit>();

    if (owned == null) {
      final blockReason = SkillProgressionService.checkUnlock(
        skill: skill,
        characterLevel: character.level,
        skillPoints: character.skillPoints,
        alreadyOwned: false,
      );
      final label = _unlockLabel(blockReason, skill);
      return QvButton(
        width: double.infinity,
        height: 40,
        buttonColor: ButtonColor.primary,
        darkened: blockReason != null,
        onTap: blockReason == null
            ? () => QvConfirmationModal.showModal(
                  context,
                  title: 'Unlock ${skill.name}?',
                  description:
                      'Spends 1 Skill Point to permanently unlock ${skill.name}. This can\'t be undone.',
                  confirmLabel: 'Unlock',
                  onConfirm: () => cubit.unlockSkill(skill.id),
                )
            : null,
        child: Center(
            child: Text(label, style: TextStyle(color: colorScheme.onPrimary))),
      );
    }

    final blockReason = SkillProgressionService.checkUpgrade(
        owned: true, skillPoints: character.skillPoints);
    final label = blockReason == null
        ? 'Upgrade to Lv ${owned!.level + 1} — 1 pt'
        : 'Need a Skill Point';
    return QvButton(
      width: double.infinity,
      height: 40,
      buttonColor: ButtonColor.primary,
      darkened: blockReason != null,
      onTap: blockReason == null
          ? () => QvConfirmationModal.showModal(
                context,
                title: 'Upgrade ${skill.name}?',
                description:
                    'Spends 1 Skill Point to upgrade ${skill.name} to level ${owned!.level + 1}. This can\'t be undone.',
                confirmLabel: 'Upgrade',
                onConfirm: () => cubit.upgradeSkill(skill.id),
              )
          : null,
      child: Center(
          child: Text(label, style: TextStyle(color: colorScheme.onPrimary))),
    );
  }
}

// ---------------------------------------------------------------------
// Soft Bubble skill tree
// ---------------------------------------------------------------------

/// The tree in the Soft Bubble style: a skill-point line, then one
/// recessed block per tier joined by a short trunk. Tapping a skill opens
/// its details in place, directly under its row.
class _BubbleSkillTree extends StatelessWidget {
  final Character character;
  final List<int> tiers;
  final List<SkillData> classSkills;
  final String? expandedSkillId;

  const _BubbleSkillTree({
    required this.character,
    required this.tiers,
    required this.classSkills,
    required this.expandedSkillId,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final points = character.skillPoints;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  points > 0
                      ? 'Skill points to spend'
                      : 'No skill points. Level up to earn one.',
                  style: QvType.body.copyWith(color: muted),
                ),
              ),
              if (points > 0)
                QvPixelBox(
                  style: style.withRadius(5),
                  colors: theme.primaryColors,
                  compact: true,
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 4 + depth),
                  child: Text(
                    '$points',
                    style: QvType.body
                        .copyWith(color: colorScheme.onPrimary, height: 1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: QvFadingScrollable(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: tiers.length,
              itemBuilder: (context, index) {
                final tier = tiers[index];
                return Column(
                  children: [
                    if (index > 0) const _TierTrunk(),
                    _BubbleTier(
                      tier: tier,
                      character: character,
                      skills: classSkills
                          .where((skill) => skill.tier == tier)
                          .toList(),
                      expandedSkillId: expandedSkillId,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The short vertical line joining one tier to the next.
class _TierTrunk extends StatelessWidget {
  const _TierTrunk();

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    return Container(width: 6, height: 14, color: theme.wellColors.main);
  }
}

class _BubbleTier extends StatelessWidget {
  final int tier;
  final Character character;
  final List<SkillData> skills;
  final String? expandedSkillId;

  const _BubbleTier({
    required this.tier,
    required this.character,
    required this.skills,
    required this.expandedSkillId,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final requiredLevel = SkillProgressionService.requiredLevelForTier(tier);
    final tierLocked = character.level < requiredLevel;
    final actives =
        skills.where((skill) => skill.type == SkillType.active).toList();
    final passives =
        skills.where((skill) => skill.type == SkillType.passive).toList();

    List<Widget> group(String label, List<SkillData> items) {
      if (items.isEmpty) return const [];
      const columns = 3;
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 8),
          child: Text(label, style: QvType.small.copyWith(color: muted)),
        ),
        for (var i = 0; i < items.length; i += columns)
          _BubbleSkillRow(
            rowSkills: items.sublist(
                i, i + columns > items.length ? items.length : i + columns),
            columns: columns,
            tierLocked: tierLocked,
            character: character,
            expandedSkillId: expandedSkillId,
          ),
      ];
    }

    return QvPixelBox(
      style: style,
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tier $tier',
                  style: QvType.body.copyWith(
                      color: tierLocked ? muted : colorScheme.onSurface),
                ),
              ),
              if (tierLocked) ...[
                Icon(Symbols.lock_rounded, fill: 1, size: 16, color: muted),
                const SizedBox(width: 4),
                Text('Opens at LVL $requiredLevel',
                    style: QvType.small.copyWith(color: muted)),
              ],
            ],
          ),
          ...group('Active', actives),
          ...group('Passive', passives),
        ],
      ),
    );
  }
}

class _BubbleSkillRow extends StatelessWidget {
  final List<SkillData> rowSkills;
  final int columns;
  final bool tierLocked;
  final Character character;
  final String? expandedSkillId;

  const _BubbleSkillRow({
    required this.rowSkills,
    required this.columns,
    required this.tierLocked,
    required this.character,
    required this.expandedSkillId,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final expandedIndex =
        rowSkills.indexWhere((skill) => skill.id == expandedSkillId);
    final panelColor = theme.surfaceContainerColors.main;
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < columns; i++)
              Expanded(
                child: i < rowSkills.length
                    ? _BubbleSkillCell(
                        skill: rowSkills[i],
                        tierLocked: tierLocked,
                        character: character,
                        selected: i == expandedIndex,
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: expandedIndex < 0
              ? const SizedBox(width: double.infinity, height: 8)
              : Column(
                  children: [
                    // A stepped pixel notch under the chosen skill, tying
                    // the panel to it.
                    Row(
                      children: [
                        for (var i = 0; i < columns; i++)
                          Expanded(
                            child: i == expandedIndex
                                ? Column(
                                    children: [
                                      const SizedBox(height: 4),
                                      for (final w in const [4.0, 8.0, 12.0])
                                        Container(
                                            width: w,
                                            height: 2,
                                            color: panelColor),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                      ],
                    ),
                    _BubbleSkillDetail(
                      skill: rowSkills[expandedIndex],
                      tierLocked: tierLocked,
                      character: character,
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
        ),
      ],
    );
  }
}

class _BubbleSkillCell extends StatelessWidget {
  final SkillData skill;
  final bool tierLocked;
  final Character character;
  final bool selected;

  const _BubbleSkillCell({
    required this.skill,
    required this.tierLocked,
    required this.character,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final owned =
        character.skills.firstWhereOrNull((s) => s.skillId == skill.id);
    // Owned skills are at full strength; ones still to unlock are faded,
    // and a locked tier fades further.
    final opacity = owned != null ? 1.0 : (tierLocked ? 0.3 : 0.55);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.read<SkillsGearUpCubit>().toggleExpanded(skill.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          children: [
            Opacity(
              opacity: opacity,
              child: IgnorePointer(
                child: QvSkillButton(
                  width: 60,
                  height: 60,
                  skillIconPath: skill.iconPath,
                  skillButtonColor: skill.buttonColor,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              skill.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: QvType.small.copyWith(
                color: selected
                    ? colorScheme.primary
                    : (owned != null ? colorScheme.onSurface : muted),
                height: 1.1,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              owned != null
                  ? 'LVL ${owned.level}'
                  : (tierLocked ? '' : 'Not owned'),
              style: QvType.small.copyWith(color: muted, height: 1.1),
            ),
          ],
        ),
      ),
    );
  }
}

class _BubbleSkillDetail extends StatelessWidget {
  final SkillData skill;
  final bool tierLocked;
  final Character character;

  const _BubbleSkillDetail({
    required this.skill,
    required this.tierLocked,
    required this.character,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final cubit = context.read<SkillsGearUpCubit>();
    final owned =
        character.skills.firstWhereOrNull((s) => s.skillId == skill.id);
    final previewLevel = owned?.level ?? 1;
    final depth = ((style.lip + style.shadow) * style.px).toDouble();

    final description = skill.type == SkillType.active
        ? cubit.skillService
            .getSkillById(skill.id, level: previewLevel)
            .description
        : cubit.skillService
            .getPassiveSkillById(skill.id, level: previewLevel)
            .description;
    final statLines = _SkillDetailPanel(
            skill: skill, tierLocked: tierLocked, character: character)
        ._statLines(skill, previewLevel, owned != null);

    Widget chip(String label, {IconData? icon}) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(8, 5, 9, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, fill: 1, color: muted),
                const SizedBox(width: 4),
              ],
              Text(label,
                  style: QvType.small.copyWith(color: colorScheme.onSurface)),
            ],
          ),
        );

    // "Label: now → next" from the shared stat-line builder, split so the
    // values can sit in their own column.
    Widget statRow(String line) {
      final split = line.indexOf(': ');
      final label = split < 0 ? line : line.substring(0, split);
      final values = split < 0 ? '' : line.substring(split + 2);
      final parts = values.split(' → ');
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: QvType.small.copyWith(color: muted)),
            ),
            Text(parts.first,
                style: QvType.small.copyWith(color: colorScheme.onSurface)),
            // No arrow when the next level doesn't change this number.
            if (parts.length > 1 && parts[1] != parts.first) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Symbols.arrow_forward_rounded,
                    size: 12, color: muted, weight: 700),
              ),
              Text(parts[1],
                  style: QvType.small.copyWith(color: colorScheme.primary)),
            ],
          ],
        ),
      );
    }

    return QvPixelBox(
      style: style,
      colors: theme.surfaceContainerColors,
      padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + depth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(skill.name,
              style: QvType.title.copyWith(color: colorScheme.onSurface)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip(skill.type == SkillType.active ? 'Active' : 'Passive'),
              chip(owned != null ? 'LVL ${owned.level}' : 'Not owned'),
              if (skill.apCost != null) chip('${skill.apCost} AP'),
              if (skill.apCost != null)
                chip(
                  (skill.cooldown ?? 0) <= 0
                      ? 'No cooldown'
                      : _cooldownText(skill.cooldown),
                  icon: Symbols.timer_rounded,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description,
            style:
                QvType.body.copyWith(color: colorScheme.onSurface, height: 1.2),
          ),
          if (statLines.isNotEmpty) ...[
            const SizedBox(height: 10),
            if (owned != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('Next level',
                    textAlign: TextAlign.right,
                    style: QvType.small.copyWith(color: muted)),
              ),
            for (final line in statLines) statRow(line),
          ],
          const SizedBox(height: 10),
          _BubbleSkillAction(
            skill: skill,
            owned: owned,
            character: character,
          ),
        ],
      ),
    );
  }
}

/// Unlock or upgrade — a Primary button when it can be done, otherwise a
/// plain line saying what is missing.
class _BubbleSkillAction extends StatelessWidget {
  final SkillData skill;
  final CharacterSkill? owned;
  final Character character;

  const _BubbleSkillAction({
    required this.skill,
    required this.owned,
    required this.character,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = QvPixelStyleScope.of(context)!;
    final theme = context.watch<ThemeCubit>().state.theme;
    final cubit = context.read<SkillsGearUpCubit>();
    final isUnlock = owned == null;

    String? blocked;
    if (isUnlock) {
      final reason = SkillProgressionService.checkUnlock(
        skill: skill,
        characterLevel: character.level,
        skillPoints: character.skillPoints,
        alreadyOwned: false,
      );
      if (reason == SkillUnlockBlockReason.tierLocked) {
        blocked =
            'Opens at level ${SkillProgressionService.requiredLevelForTier(skill.tier)}';
      } else if (reason != null) {
        blocked = 'Needs a skill point to unlock';
      }
    } else if (SkillProgressionService.checkUpgrade(
            owned: true, skillPoints: character.skillPoints) !=
        null) {
      blocked = 'Needs a skill point to upgrade';
    }

    if (blocked != null) {
      return QvPixelBox(
        style: style.withRadius(5),
        colors: theme.wellColors,
        kind: QvPixelBoxKind.inset,
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Center(
          child: Text(
            blocked,
            style: QvType.body
                .copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6)),
          ),
        ),
      );
    }

    final nextLevel = (owned?.level ?? 0) + 1;
    return QvButton(
      width: double.infinity,
      height: 52,
      buttonColor: ButtonColor.primary,
      onTap: () => QvConfirmationModal.showModal(
        context,
        title: isUnlock ? 'Unlock ${skill.name}?' : 'Upgrade ${skill.name}?',
        description: isUnlock
            ? 'Spends 1 skill point to unlock ${skill.name} for good. '
                'This can\'t be undone.'
            : 'Spends 1 skill point to raise ${skill.name} to level '
                '$nextLevel. This can\'t be undone.',
        confirmLabel: isUnlock ? 'Unlock' : 'Upgrade',
        onConfirm: () => isUnlock
            ? cubit.unlockSkill(skill.id)
            : cubit.upgradeSkill(skill.id),
      ),
      child: Center(
        child: Text(
          isUnlock
              ? 'Unlock  ·  1 point'
              : 'Upgrade to LVL $nextLevel  ·  1 point',
          style: QvType.body.copyWith(color: colorScheme.onPrimary),
        ),
      ),
    );
  }
}
