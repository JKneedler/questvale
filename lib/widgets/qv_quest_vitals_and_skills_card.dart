import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/widgets/qv_rage_bar.dart';
import 'package:questvale/widgets/qv_mote_bar.dart';
import 'package:questvale/widgets/qv_shadow_bar.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/services/rage_service.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/widgets/qv_skill_button.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:questvale/helpers/skill_block_reason.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

// The panel at the bottom of the whole quest flow, joined to the nav bar:
// health, class resource and AP, plus the skills while a fight is live. It
// stays mounted across quest steps (see QuestEncounterView); combatState is
// only non-null during live combat. Fleeing, aiming a skill and a found
// chest replace its content, and it grows upward over the scene (AnimatedSize
// anchored at the bottom) instead of resizing it.
class QuestVitalsAndSkillsCard extends StatelessWidget {
  const QuestVitalsAndSkillsCard({
    super.key,
    required this.character,
    required this.mageMotes,
    required this.playerSkills,
    required this.combatState,
    this.roomAction,
  });

  final Character character;
  final MageMotes? mageMotes;
  final PlayerSkills playerSkills;
  // Non-null only while a live combat encounter is actually in progress —
  // see this class's own doc comment.
  final CombatState? combatState;
  // Non-null only while a chest, Shrine or Campfire is waiting on the
  // player (combatState is null then); QuestEncounterView builds it.
  final QuestRoomAction? roomAction;

  // This panel's height at rest (vitals row and skills with their AP
  // costs): how much room QuestEncounterLayout keeps clear of the scene.
  static const double collapsedHeight = 148;

  @override
  Widget build(BuildContext context) {
    final combatState = this.combatState;
    final isConfirmingFlee = combatState != null &&
        combatState.status == CombatStatus.confirmingFlee;
    final isTargetingSkill = combatState != null &&
        combatState.status == CombatStatus.targetingSkill;

    final Widget content;
    if (isConfirmingFlee) {
      content = const _FleeContent();
    } else if (isTargetingSkill) {
      content = _SkillContent(
        // A fresh state per skill, so nothing carries over between them.
        key: ValueKey(combatState.targetingSkill!.id),
        skill: combatState.targetingSkill!,
        combatState: combatState,
        actionPoints: character.actionPoints,
        freeCasting: context.watch<PlayerCubit>().state.freeCasting,
        motes: mageMotes,
      );
    } else if (roomAction != null) {
      content = _RoomContent(action: roomAction!);
    } else {
      content = _NormalContent(
        character: character,
        mageMotes: mageMotes,
        playerSkills: playerSkills,
        combatState: combatState,
      );
    }

    return QvBackground(
      width: double.infinity,
      type: QvBackgroundType.surfaceNoBottom,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        alignment: Alignment.bottomCenter,
        child: content,
      ),
    );
  }
}

/// Resting content: health, motes and AP on one line, then
/// the skills with what each one costs.
class _NormalContent extends StatelessWidget {
  const _NormalContent({
    required this.character,
    required this.mageMotes,
    required this.playerSkills,
    required this.combatState,
  });

  final Character character;
  final MageMotes? mageMotes;
  final PlayerSkills playerSkills;
  final CombatState? combatState;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();
    final maxHealth =
        context.watch<PlayerCubit>().state.playerCombatStats?.maxHealth ?? 0;
    final playerState = context.watch<PlayerCubit>().state;
    final freeCasting = playerState.freeCasting;
    int costOf(BaseActiveSkill skill) =>
        playerState.apCostOf(skill.data.apCost ?? 0);
    final combatState = this.combatState;
    final motes = mageMotes;
    String? blockedReason(BaseActiveSkill skill) => combatState == null
        ? null
        : combatSkillBlockReason(
            skill: skill,
            combatState: combatState,
            playerState: playerState,
            apCost: costOf(skill),
            actionPoints: character.actionPoints,
            currentHealth: character.currentHealth,
            motes: motes,
          );
    final skills = [
      playerSkills.activeSkillSlot1,
      playerSkills.activeSkillSlot2,
      playerSkills.activeSkillSlot3,
      playerSkills.activeSkillSlot4,
      playerSkills.activeSkillSlot5,
    ].whereType<BaseActiveSkill>().toList();

    // The panel is the page colour (it joins the nav bar), so recessed
    // tracks take the card colour on dark themes to stay visible.
    final troughType = theme.isLight
        ? QvInsetBackgroundType.surface
        : QvInsetBackgroundType.surfaceContainer;
    // The class resource gets a fixed share of the row (about 40% of what
    // health and it split), so another class's resource — a bar, more
    // pips, a counter — has room without re-laying out the panel.
    Widget? resource;
    if (character.characterClass == CharacterClass.mage && motes != null) {
      resource = QvMoteBar(
        motes: motes,
        cap: MageMotes.capForLevel(character.level),
        height: 22,
        insetBackgroundType: troughType,
      );
    }
    final rage = playerState.warriorRage;
    if (character.characterClass == CharacterClass.warrior && rage != null) {
      resource =
          QvRageBar(rage: rage, height: 22, insetBackgroundType: troughType);
    }
    final shadow = playerState.rogueShadow;
    if (character.characterClass == CharacterClass.rogue && shadow != null) {
      resource = QvShadowBar(
          shadow: shadow, height: 22, insetBackgroundType: troughType);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              // The Shield is drawn on the bar (vault: Combat Feedback).
              child: QvShieldedHealthBar(
                currentHealth: character.currentHealth,
                maxHealth: maxHealth,
                shield: shieldIn(combatState?.playerStatuses ?? const []),
                insetBackgroundType: troughType,
                height: 22,
                child: Text(
                  healthWithShield('${character.currentHealth} / $maxHealth',
                      shieldIn(combatState?.playerStatuses ?? const [])),
                  style: QvType.small.copyWith(
                    color: Colors.white,
                    height: 1,
                    shadows: const [
                      Shadow(color: Colors.black, offset: Offset(1, 1)),
                      Shadow(color: Colors.black, offset: Offset(-1, 1)),
                      Shadow(color: Colors.black, offset: Offset(1, -1)),
                      Shadow(color: Colors.black, offset: Offset(-1, -1)),
                    ],
                  ),
                ),
              ),
            ),
            if (resource != null) ...[
              const SizedBox(width: 12),
              Expanded(flex: 2, child: resource),
            ],
            const SizedBox(width: 12),
            QvPixelBox(
              style: style.withRadius(5),
              colors: theme.primaryColors,
              compact: true,
              padding: EdgeInsets.fromLTRB(10, 4, 10, 4 + depth),
              child: Text(
                freeCasting ? 'Free' : '${character.actionPoints} AP',
                style: QvType.body
                    .copyWith(color: colorScheme.onPrimary, height: 1),
              ),
            ),
          ],
        ),
        if (combatState != null) ...[
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final skill in skills)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CombatSkillButton(
                      size: 62,
                      // A dimmed button says why instead (vault: Combat
                      // Feedback, "Why a Skill Can't Be Cast").
                      onTap: () {
                        final reason = blockedReason(skill);
                        if (reason != null) {
                          showMessageToast(context, reason);
                        } else {
                          context
                              .read<CombatCubit>()
                              .onSkillButtonTap(context, skill);
                        }
                      },
                      skill: skill,
                      darkened:
                          (combatState.status == CombatStatus.targetingSkill &&
                                  combatState.targetingSkill?.id != skill.id) ||
                              blockedReason(skill) != null,
                      cooldownTimer: combatState.skillCooldownFor(skill),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      freeCasting ? 'Free' : '${skill.data.apCost ?? 0} AP',
                      style: QvType.small.copyWith(
                        height: 1,
                        color: costOf(skill) > character.actionPoints
                            ? colorScheme.error
                            : muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Flee confirmation, with the leaving
/// button in red since it ends the quest.
class _FleeContent extends StatelessWidget {
  const _FleeContent();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Text('Flee the quest?',
            style:
                QvType.title.copyWith(color: colorScheme.onSurface, height: 1)),
        const SizedBox(height: 10),
        Text('You keep your loot. The quest ends here.',
            style: QvType.body
                .copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6))),
        const SizedBox(height: 16),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: QvButton(
                height: 52,
                buttonColor: ButtonColor.surfaceContainer,
                onTap: () => context.read<CombatCubit>().setIdle(),
                child: Center(
                  child: Text('Cancel',
                      style:
                          QvType.body.copyWith(color: colorScheme.onSurface)),
                ),
              ),
            ),
            Expanded(
              child: QvButton(
                height: 52,
                buttonColor: ButtonColor.fireRed,
                onTap: () => context.read<QuestEncounterCubit>().fleeQuest(),
                child: Center(
                  child: Text('Flee',
                      style: QvType.body.copyWith(color: Colors.white)),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Skill panel: what the skill does and who it will hit, then
/// Cancel and Cast. It stays in the panel rather than a sheet so the
/// enemies stay in view and can be tapped to switch target. Kept short
/// enough that three of them still fit above it.
class _SkillContent extends StatefulWidget {
  final BaseActiveSkill skill;
  final CombatState combatState;
  final int actionPoints;
  final bool freeCasting;
  final MageMotes? motes;

  const _SkillContent({
    super.key,
    required this.skill,
    required this.combatState,
    required this.actionPoints,
    this.freeCasting = false,
    required this.motes,
  });

  @override
  State<_SkillContent> createState() => _SkillContentState();
}

class _SkillContentState extends State<_SkillContent> {
  late final Timer _ticker;
  bool _casting = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  // A second tap before the first cast lands would pay for it twice.
  Future<void> _cast() async {
    if (_casting) return;
    setState(() => _casting = true);
    await context.read<CombatCubit>().onAttackButtonTap(context);
    if (mounted) setState(() => _casting = false);
  }

  String _targetLabel(BuildContext context) {
    final state = widget.combatState;
    if (state.target == SkillTarget.self) return 'Yourself';
    if (state.target == SkillTarget.all) return 'All enemies';
    final index = state.target.getEnemyIndex();
    if (index < 0 || index >= state.enemies.length) return 'No target';
    final dataId = state.enemies[index].enemyDataId;
    return context
            .read<QuestEncounterCubit>()
            .questZone
            .enemies
            .firstWhereOrNull((e) => e.id == dataId)
            ?.name ??
        'Enemy';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final stats = context.watch<PlayerCubit>().state.playerCombatStats;
    if (stats == null) return const SizedBox.shrink();

    final skill = widget.skill;
    final rageLabel = RageService.costLabel(skill.data.rageCost);
    final shadowLabel = ShadowService.costLabel(skill.data.shadowCost);
    final cost = widget.freeCasting ? 0 : skill.data.apCost ?? 0;
    final String? blocked = combatSkillBlockReason(
      skill: skill,
      combatState: widget.combatState,
      playerState: context.watch<PlayerCubit>().state,
      apCost: cost,
      actionPoints: widget.actionPoints,
      currentHealth:
          context.watch<PlayerCubit>().state.character?.currentHealth ?? 0,
      motes: widget.motes,
    );
    final wellColors =
        theme.isLight ? theme.wellColors : theme.surfaceContainerColors;

    Widget chip(String label,
            {QvIconData? icon, Color? iconColor, Color? swatch}) =>
        QvPixelBox(
          style: style.withRadius(5),
          colors: wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(8, 5, 9, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                QvIcon(icon, size: 12, color: iconColor ?? muted),
                const SizedBox(width: 4),
              ],
              if (swatch != null) ...[
                Container(width: 8, height: 8, color: swatch),
                const SizedBox(width: 5),
              ],
              Text(label,
                  style: QvType.small
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ],
          ),
        );

    final motes = widget.motes;
    final element = skill.data.moteElement;
    final int? moteCount =
        skill.data.moteInteraction != MoteInteractionType.consume ||
                motes == null
            ? null
            : element == MoteElement.fire
                ? motes.fireMotes
                : element == MoteElement.ice
                    ? motes.iceMotes
                    : motes.fireMotes + motes.iceMotes;
    final moteColor = element == MoteElement.fire
        ? FIRE_MOTE_COLOR
        : element == MoteElement.ice
            ? ICE_MOTE_COLOR
            : null;

    // Full-strength text on the muted description, not element colours:
    // those are for bars and icons and don't read on a light theme.
    final strong = TextStyle(color: colorScheme.onSurface);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            QvSkillButton(
              skillIconPath: skill.data.iconPath,
              skillButtonColor: skill.data.buttonColor,
              width: 62,
              height: 62,
              darkened: blocked != null,
              mastered: skill.isMastered,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        // A Mastered skill goes by its Mastery's name.
                        child: Text(
                            skill.isMastered
                                ? skill.data.masteryName ?? skill.data.name
                                : skill.data.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: QvType.title.copyWith(
                                color: colorScheme.onSurface, height: 1.1)),
                      ),
                      const SizedBox(width: 8),
                      Text('LVL ${skill.level}',
                          style: QvType.small.copyWith(color: muted)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      // The same marker that blinks beside the target.
                      chip(_targetLabel(context),
                          icon: QvIcons.marker, iconColor: colorScheme.primary),
                      if ((skill.data.cooldown ?? 0) > 0)
                        chip(_cooldownText(skill.data.cooldown),
                            icon: GameIcons.timer),
                      // What a mote-spending skill has to work with: at
                      // 0 the cast would do nothing.
                      if (rageLabel != null)
                        chip(rageLabel, swatch: RAGE_COLOR),
                      if (shadowLabel != null)
                        chip(shadowLabel, swatch: SHADOW_COLOR),
                      if (moteCount != null)
                        chip('$moteCount ${moteCount == 1 ? 'mote' : 'motes'}',
                            swatch: moteColor),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // A Mastered skill's Mastery reads as part of the skill: a star,
        // then its effect at this skill's tokens (vault: Combat Feedback).
        _highlightedDescription(
          skill.combatDescription(stats),
          QvType.small.copyWith(color: muted, height: 1.2),
          strong,
          mastery: _masteryText(skill),
          star: goldIconColor(context),
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 10,
          children: [
            Expanded(
              flex: 2,
              child: QvButton(
                height: 48,
                buttonColor: ButtonColor.surfaceContainer,
                onTap: () => context.read<CombatCubit>().setIdle(),
                child: Center(
                  child: Text('Cancel',
                      style:
                          QvType.body.copyWith(color: colorScheme.onSurface)),
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: blocked != null
                  ? SizedBox(
                      height: 48,
                      child: QvPixelBox(
                        style: style,
                        colors: wellColors,
                        kind: QvPixelBoxKind.inset,
                        child: Center(
                          child: Text(blocked,
                              style: QvType.body
                                  .copyWith(color: muted, height: 1)),
                        ),
                      ),
                    )
                  : QvButton(
                      height: 48,
                      buttonColor: ButtonColor.primary,
                      darkened: _casting,
                      onTap: _casting ? null : _cast,
                      child: Center(
                        child: Text(cost > 0 ? 'Cast  ·  $cost AP' : 'Cast',
                            style: QvType.body
                                .copyWith(color: colorScheme.onPrimary)),
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One choice in a room's panel: a Primary button, with an optional muted
/// line under its label (a Shrine blessing's effect).
class QuestRoomChoice {
  final String label;
  final String? detail;
  final VoidCallback onTap;

  const QuestRoomChoice(this.label, {this.detail, required this.onTap});
}

/// What the panel offers in a room that isn't a fight: a title, an optional
/// muted line, and its choices (a chest's Open, a Campfire's Rest, a
/// Shrine's two blessings).
class QuestRoomAction {
  final String title;
  final String? subtitle;
  final List<QuestRoomChoice> choices;

  const QuestRoomAction(
      {required this.title, this.subtitle, required this.choices});
}

class _RoomContent extends StatelessWidget {
  final QuestRoomAction action;

  const _RoomContent({required this.action});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Text(action.title,
            style:
                QvType.title.copyWith(color: colorScheme.onSurface, height: 1)),
        if (action.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(action.subtitle!,
              style: QvType.small.copyWith(color: muted, height: 1.1)),
        ],
        for (final choice in action.choices) ...[
          const SizedBox(height: 10),
          QvButton(
            width: double.infinity,
            height: choice.detail == null ? 56 : 64,
            buttonColor: ButtonColor.primary,
            onTap: choice.onTap,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(choice.label,
                      style: QvType.title
                          .copyWith(color: colorScheme.onPrimary, height: 1)),
                  if (choice.detail != null)
                    Text(choice.detail!,
                        style: QvType.small.copyWith(
                            color: colorScheme.onPrimary.withValues(alpha: 0.8),
                            height: 1.1)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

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

// A skill's combatDescription with the numbers a cast will actually deal or
// grant picked out in [strong].
// A Mastered skill's Mastery text for combat, its numbers filled in for its
// tokens; null when it isn't Mastered or has no Mastery.
String? _masteryText(BaseActiveSkill skill) {
  if (!skill.isMastered) return null;
  final template = skill.data.masteryText ?? skill.data.masteryDescription;
  return template == null ? null : masteryCombatText(template, skill.mastery);
}

Widget _highlightedDescription(
    String text, TextStyle baseStyle, TextStyle strong,
    {String? mastery, Color? star}) {
  final matches = _combatNumberPattern.allMatches(text).toList();
  if (matches.isEmpty && mastery == null) {
    return Text(text, style: baseStyle);
  }

  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    spans.add(
        TextSpan(text: text.substring(match.start, match.end), style: strong));
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  if (mastery != null) {
    spans.add(const TextSpan(text: ' '));
    spans.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: QvIcon(GameIcons.star, size: 12, color: star ?? strong.color!),
      ),
    ));
    spans.add(TextSpan(text: mastery, style: strong));
  }
  // Text.rich, not a bare RichText, so the theme's font still applies.
  return Text.rich(TextSpan(style: baseStyle, children: spans));
}

// Matches the real, already-computed number combatDescription splices into
// its template (see BaseActiveSkill.combatDescription), wherever it
// directly precedes a damage-type or HP callout — highlighted so the number a
// cast will actually deal/grant stands out. Deliberately narrower than "any
// digits in the string": a static rate straight from the template (e.g.
// Firebolt's "20% chance to apply Burn") isn't a per-cast combat-realized
// amount and shouldn't read as one.
final RegExp _combatNumberPattern =
    RegExp(r'\d+(?=\s+(?:Fire Damage|Ice Damage|HP))');

class CombatSkillButton extends StatefulWidget {
  final VoidCallback onTap;
  final BaseActiveSkill skill;
  final bool darkened;
  // Real cooldown timer for this skill (see CombatState.skillCooldowns) —
  // null means never cast yet, which reads the same as "ready" below.
  final ScheduledTimer? cooldownTimer;

  const CombatSkillButton({
    super.key,
    required this.onTap,
    required this.skill,
    required this.darkened,
    this.cooldownTimer,
    this.size = 65,
  });

  final double size;

  @override
  State<CombatSkillButton> createState() => _CombatSkillButtonState();
}

class _CombatSkillButtonState extends State<CombatSkillButton> {
  // Ticks the cooldown countdown text down live between CombatCubit
  // reloads — display-only. Nothing needs to be reconciled when a cooldown actually
  // expires (unlike an enemy attack timer), so this never calls
  // CombatCubit.reload() itself — the next real reload picks up the DB
  // state naturally.
  Timer? _countdownRefreshTimer;

  @override
  void initState() {
    super.initState();
    _countdownRefreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _countdownRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final timer = widget.cooldownTimer;
    final now = Clock.now();
    // Paused cooldowns (between fights) show their frozen time left.
    final remaining =
        timer != null && !timer.isDueAt(now) ? timer.remainingAt(now) : null;
    final onCooldown = remaining != null;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        QvSkillButton(
          skillIconPath: widget.skill.data.iconPath,
          // Tappable on cooldown too, so its details can still be read;
          // _SkillContent is what disables the cast.
          onTap: widget.onTap,
          width: widget.size,
          height: widget.size,
          skillButtonColor: widget.skill.data.buttonColor,
          darkened: widget.darkened || onCooldown,
          mastered: widget.skill.isMastered,
        ),
        if (onCooldown)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Text(
                  DataFormatters.formatCountdown(remaining),
                  textAlign: TextAlign.center,
                  style: QvType.body.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// Why [skill] can't be cast in this fight right now, or null (see
// skillBlockReason). Shared by the skill buttons and the cast panel.
String? combatSkillBlockReason({
  required BaseActiveSkill skill,
  required CombatState combatState,
  required PlayerState playerState,
  required int apCost,
  required int actionPoints,
  required int currentHealth,
  MageMotes? motes,
}) {
  final now = Clock.now();
  final shadow = playerState.rogueShadow;
  return skillBlockReason(
    skill: skill.data,
    apCost: apCost,
    actionPoints: actionPoints,
    cooldownLeft: combatState.skillCooldownFor(skill)?.remainingAt(now),
    motes: motes,
    rage: playerState.warriorRage?.rage,
    shadow: shadow == null ? null : ShadowService.settle(shadow, now).value,
    gateMet: combatState.gateMet(skill.data.gate,
        currentHealth: currentHealth,
        maxHealth: playerState.playerCombatStats?.maxHealth ?? 1),
  );
}
