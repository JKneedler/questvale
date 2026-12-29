import 'dart:async';

import 'package:flutter/material.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';
import 'package:questvale/widgets/qv_mote_bar.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_cubit.dart';
import 'package:questvale/cubits/todo_tab/todos_overview/todos_overview_state.dart';
import 'package:questvale/data/models/character.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/widgets/qv_rage_bar.dart';
import 'package:questvale/widgets/qv_shadow_bar.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/leveling_service.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/clock.dart';

// Scaffold for the character/combat status block pinned above the todo
// list. XP (level/currentExp), health/AP/mana, in-combat enemy state, enemy
// attack countdowns, and skill cooldowns all read real data from
// TodosOverviewCubit/PlayerCubit. Leveling itself is real now (see
// LevelingService) — completing an encounter can roll currentExp into a
// level-up and grant Skill Points. The exp bar's denominator below reads
// LevelingService.expForLevel, the same curve levelling rolls against.
class CombatStatusCard extends StatefulWidget {
  const CombatStatusCard({super.key});

  @override
  State<CombatStatusCard> createState() => _CombatStatusCardState();
}

class _CombatStatusCardState extends State<CombatStatusCard> {
  Timer? _countdownRefreshTimer;

  @override
  void initState() {
    super.initState();
    // Recomputes nextTriggerAt - now() every second, so the countdown
    // visibly ticks down rather than jumping in chunks — purely
    // presentational when nothing has expired yet. But once an enemy's
    // timer has actually reached zero, ticking the *display* forever isn't
    // enough: nothing else re-triggers reconciliation, so the countdown
    // would otherwise freeze at 00:00 indefinitely instead of resolving
    // the attack and arming the next one. Route through the real reload in
    // that case.
    _countdownRefreshTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (!mounted) return;
        final cubit = context.read<TodosOverviewCubit>();
        final now = Clock.now();
        final hasExpiredAttackTimer =
            cubit.state.activeEncounter?.enemies.any((enemy) {
                  final timer = cubit.state.attackTimerFor(enemy);
                  return timer != null && !timer.nextTriggerAt.isAfter(now);
                }) ??
                false;
        if (hasExpiredAttackTimer) {
          cubit.loadCharacter();
        } else {
          setState(() {});
        }
      },
    );
  }

  @override
  void dispose() {
    _countdownRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<TodosOverviewCubit, TodosOverviewState>(
      builder: (context, state) {
        final character = state.character;
        if (character == null) return const SizedBox.shrink();
        final isExpanded = character.combatStatusCardExpanded;
        final playerSkills = context.watch<PlayerCubit>().state.playerSkills;
        final equippedSkills = [
          playerSkills?.activeSkillSlot1,
          playerSkills?.activeSkillSlot2,
          playerSkills?.activeSkillSlot3,
          playerSkills?.activeSkillSlot4,
          playerSkills?.activeSkillSlot5,
        ].whereType<BaseActiveSkill>().toList();

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          child: QvButton(
            buttonColor: ButtonColor.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Tapping the exp/vitals block toggles the collapsed state —
                // scoped to just this GestureDetector (not the whole card)
                // so tapping a skill button or enemy block below doesn't
                // also collapse the card.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => context
                      .read<TodosOverviewCubit>()
                      .toggleCombatStatusCardExpanded(),
                  child: _Vitals(
                    character: character,
                    mageMotes: state.mageMotes,
                    warriorRage: state.warriorRage,
                    rogueShadow: state.rogueShadow,
                    isExpanded: isExpanded,
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: !isExpanded
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 6),
                            const _SectionHeader(label: 'Skills'),
                            const SizedBox(height: 4),
                            _SkillCooldownRow(
                              skills: equippedSkills,
                              skillCooldowns: state.skillCooldowns,
                            ),
                            const SizedBox(height: 6),
                            const _SectionHeader(label: 'Enemies'),
                            const SizedBox(height: 4),
                            _CombatEnemiesSection(state: state),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// Centered section label with divider lines extending to either side —
// separates the XP/vitals block from Skills, and Skills from Enemies.
class _SectionHeader extends StatelessWidget {
  final String label;
  const _SectionHeader({required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dividerColor = colorScheme.onSurface.withValues(alpha: 0.15);
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    return Row(
      children: [
        Expanded(child: Container(height: 2, color: dividerColor)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: QvPixelBox(
            style: style.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Text(
              label,
              style: QvType.small.copyWith(
                height: 1,
                color: colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ),
        Expanded(child: Container(height: 2, color: dividerColor)),
      ],
    );
  }
}

// Row 2 — one cooldown slot per equipped active skill (up to 5), real
// SkillButtonColor/cooldown data straight from PlayerCubit/TodosOverviewCubit
// — no placeholder generation. An empty loadout (nothing slotted yet) just
// renders no slots, same as a class with fewer than 5 active skills unlocked.
class _SkillCooldownRow extends StatelessWidget {
  final List<BaseActiveSkill> skills;
  final Map<String, ScheduledTimer> skillCooldowns;
  const _SkillCooldownRow({required this.skills, required this.skillCooldowns});

  @override
  Widget build(BuildContext context) {
    if (skills.isEmpty) {
      final colorScheme = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          'No skills equipped',
          textAlign: TextAlign.center,
          style: QvType.small
              .copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6)),
        ),
      );
    }
    return SizedBox(
      height: 40,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(skills.length, (index) {
          final skill = skills[index];
          return Expanded(
            child: Padding(
              padding:
                  EdgeInsets.only(right: index == skills.length - 1 ? 0 : 6),
              child: _SkillCooldownSlot(
                skill: skill,
                cooldownTimer: skillCooldowns[skill.id],
              ),
            ),
          );
        }),
      ),
    );
  }
}

// QvButton's ButtonColor is the generic button colour set; SkillButtonColor is the skill-specific
// icon/border pairing QvSkillButton reads. This slot renders as a plain
// QvButton (no icon), so it maps down to the nearest ButtonColor instead —
// weaponType (Warrior/Rogue's non-elemental skills) has no elemental
// equivalent here, so it falls back to silver, ButtonColor's own neutral
// tone.
ButtonColor _buttonColorForSkill(SkillButtonColor color) {
  switch (color) {
    case SkillButtonColor.weaponType:
      return ButtonColor.silver;
    case SkillButtonColor.fireRed:
      return ButtonColor.fireRed;
    case SkillButtonColor.iceBlue:
      return ButtonColor.iceBlue;
    case SkillButtonColor.arcanePurple:
      return ButtonColor.arcanePurple;
    case SkillButtonColor.poisonGreen:
      // No green skill tone in ButtonColor; Uncommon's green is closest.
      return ButtonColor.uncommon;
  }
}

class _SkillCooldownSlot extends StatelessWidget {
  final BaseActiveSkill skill;
  final ScheduledTimer? cooldownTimer;
  const _SkillCooldownSlot({required this.skill, this.cooldownTimer});

  @override
  Widget build(BuildContext context) {
    final timer = cooldownTimer;
    final now = Clock.now();
    // Paused cooldowns (between fights) show their frozen time left.
    final remaining =
        timer != null && !timer.isDueAt(now) ? timer.remainingAt(now) : null;
    final onCooldown = remaining != null;
    return QvButton(
      buttonColor: _buttonColorForSkill(skill.data.buttonColor),
      darkened: onCooldown,
      child: Center(
        child: onCooldown
            ? Text(
                DataFormatters.formatCountdown(remaining),
                style: QvType.body.copyWith(color: Colors.white),
              )
            : const QvIcon(QvIcons.tick, size: 16, color: Colors.white),
      ),
    );
  }
}

// Row 3 — in-combat enemy state. Real in-combat detection + enemy health;
// placeholder attack timers only (see class doc comment above). Each enemy
// gets its own inset background rather than the row sharing one big panel.
class _CombatEnemiesSection extends StatelessWidget {
  final TodosOverviewState state;
  const _CombatEnemiesSection({required this.state});

  @override
  Widget build(BuildContext context) {
    ColorScheme colorScheme = Theme.of(context).colorScheme;
    if (state.isInActiveCombat) {
      final enemies = List<Enemy>.from(state.activeEncounter!.enemies)
        ..sort((a, b) => a.position.compareTo(b.position));
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: IntrinsicHeight(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              for (final enemy in enemies)
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: _EnemyCard(
                      enemy: enemy,
                      enemyData: state.enemyDataFor(enemy),
                      attackTimer: state.attackTimerFor(enemy),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          "Not in combat — you won't earn AP from battle right now.",
          textAlign: TextAlign.center,
          style: QvType.small
              .copyWith(color: colorScheme.onSurface.withValues(alpha: 0.6)),
        ),
      ),
    );
  }
}

// An enemy card, kept to the three things worth a glance
// from the to-do list: which enemy (sprite), how hurt it is (a slim health
// bar), and when it attacks next (countdown, red in the last minute).
// Everything else lives in the enemy info modal, one tap away.
class _EnemyCard extends StatelessWidget {
  final Enemy enemy;
  final EnemyData? enemyData;
  final ScheduledTimer? attackTimer;
  const _EnemyCard({
    required this.enemy,
    required this.enemyData,
    required this.attackTimer,
  });

  static const _imminent = Duration(minutes: 1);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final data = enemyData;
    final isDead = enemy.currentHealth <= 0;
    final timer = attackTimer;
    final now = Clock.now();
    final countdown = timer == null
        ? null
        : (timer.nextTriggerAt.isAfter(now)
            ? timer.nextTriggerAt.difference(now)
            : Duration.zero);
    final dimmed = colorScheme.onSurface.withValues(alpha: 0.6);

    final sprite = data == null
        ? const SizedBox(width: 44, height: 44)
        : Image.asset(
            'images/enemies/${data.id.toLowerCase()}.png',
            width: 44,
            height: 44,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => SizedBox(
                width: 44,
                height: 44,
                child: Center(
                    child:
                        QvIcon(GameIcons.question, color: dimmed, size: 24))),
          );

    return GestureDetector(
      onTap:
          data == null ? null : () => QvEnemyInfoModal.showModal(context, data),
      child: Opacity(
        opacity: isDead ? 0.45 : 1,
        child: QvPixelBox(
          style: style,
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QVGrayFilter(isEnabled: isDead, child: sprite),
              const SizedBox(height: 2),
              QvBar(
                currentValue: enemy.currentHealth,
                maxValue: data?.health ?? 0,
                insetBackgroundType: QvInsetBackgroundType.secondary,
                height: 12,
                child: const SizedBox.shrink(),
              ),
              const SizedBox(height: 6),
              Text(
                isDead
                    ? 'Defeated'
                    : countdown == null
                        ? '--:--'
                        : DataFormatters.formatCountdown(countdown),
                style: QvType.body.copyWith(
                  color: isDead
                      ? dimmed
                      : countdown != null && countdown < _imminent
                          ? colorScheme.error
                          : colorScheme.onSurface,
                  height: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The AP / level / health / motes block, cut down to two
// rows: AP as the one raised, primary-colored hero next to a level chip
// and slim exp bar, then health (value inside the bar) beside the mote
// pips. Stat labels are dropped — each bar's color already says what it
// is — and the exact exp numbers only show while the card is expanded.
class _Vitals extends StatelessWidget {
  final Character character;
  final MageMotes? mageMotes;
  final WarriorRage? warriorRage;
  final RogueShadow? rogueShadow;
  final bool isExpanded;
  const _Vitals({
    required this.character,
    required this.mageMotes,
    this.warriorRage,
    this.rogueShadow,
    required this.isExpanded,
  });

  static const double _barHeight = 22;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final maxHealth =
        context.watch<PlayerCubit>().state.playerCombatStats?.maxHealth ?? 0;
    final expForNextLevel = LevelingService.expForLevel(character.level);
    final motes =
        character.characterClass == CharacterClass.mage ? mageMotes : null;
    final rage =
        character.characterClass == CharacterClass.warrior ? warriorRage : null;
    final shadow =
        character.characterClass == CharacterClass.rogue ? rogueShadow : null;
    // Room for a raised box's lip and shadow under its content.
    final depth = (style.lip + style.shadow) * style.px;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvPixelBox(
                style: style,
                colors: theme.primaryColors,
                padding: EdgeInsets.fromLTRB(20, 6, 20, 6 + depth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${character.actionPoints}',
                      style: QvType.display.copyWith(
                        color: colorScheme.onPrimary,
                        height: 1,
                      ),
                    ),
                    Text(
                      'of ${context.read<GameData>().balance.apHoldingHardCap} AP',
                      style: QvType.small.copyWith(
                        color: colorScheme.onPrimary,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        QvPixelBox(
                          style: style.withRadius(5),
                          colors: theme.wellColors,
                          kind: QvPixelBoxKind.inset,
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
                          child: Text(
                            'LVL ${character.level}',
                            // Regular weight: synthesized bold turns
                            // the V into a U.
                            style: QvType.body.copyWith(
                              // Plain text colour: exp yellow is unreadable on
                              // light themes; the bar below carries the colour.
                              color: colorScheme.onSurface,
                              height: 1,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (isExpanded)
                          Text(
                            '${character.currentExp} / $expForNextLevel',
                            style: QvType.small.copyWith(
                              color:
                                  colorScheme.onSurface.withValues(alpha: 0.6),
                              height: 1,
                            ),
                          ),
                        const SizedBox(width: 8),
                        QvIcon(
                          isExpanded ? QvIcons.chevronUp : QvIcons.chevronDown,
                          color: colorScheme.onSurface.withValues(alpha: 0.6),
                          size: 12,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    QvBar(
                      currentValue: character.currentExp,
                      maxValue: expForNextLevel,
                      resource: QvBarResource.exp,
                      height: 12,
                      child: const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              flex: 3,
              // The Shield is drawn on the bar (vault: Combat Feedback).
              child: QvShieldedHealthBar(
                currentHealth: character.currentHealth,
                maxHealth: maxHealth,
                shield: context.watch<TodosOverviewCubit>().state.playerShield,
                insetBackgroundType: QvInsetBackgroundType.surface,
                height: _barHeight,
                child: Text(
                  healthWithShield('${character.currentHealth} / $maxHealth',
                      context.watch<TodosOverviewCubit>().state.playerShield),
                  style: QvType.small.copyWith(
                    color: Colors.white,
                    height: 1,
                    // A full outline, so the number reads over the red
                    // fill and over an empty track in any theme.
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
            if (rage != null) ...[
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: QvRageBar(rage: rage, height: _barHeight),
              ),
            ],
            if (shadow != null) ...[
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: QvShadowBar(shadow: shadow, height: _barHeight),
              ),
            ],
            if (motes != null) ...[
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: QvMoteBar(
                  motes: motes,
                  cap: MageMotes.capForLevel(character.level),
                  height: _barHeight,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// One-line AP / level / health summary, for to-do views that don't show
/// the full [CombatStatusCard] (the calendar view).
class CompactVitalsRow extends StatelessWidget {
  const CompactVitalsRow({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final character = context.watch<TodosOverviewCubit>().state.character;
    if (character == null) return const SizedBox.shrink();
    final theme = context.watch<ThemeCubit>().state.theme;
    final maxHealth =
        context.watch<PlayerCubit>().state.playerCombatStats?.maxHealth ?? 0;
    final depth = (style.lip + style.shadow) * style.px;

    return QvPixelBox(
      style: style,
      colors: theme.surfaceContainerColors,
      padding: EdgeInsets.fromLTRB(8, 8, 12, 8 + depth),
      child: Row(
        children: [
          QvPixelBox(
            style: style.withRadius(5),
            colors: theme.primaryColors,
            compact: true,
            padding: EdgeInsets.fromLTRB(10, 4, 10, 4 + depth),
            child: Text(
              '${character.actionPoints}/${context.read<GameData>().balance.apHoldingHardCap} AP',
              style:
                  QvType.body.copyWith(color: colorScheme.onPrimary, height: 1),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            'LVL ${character.level}',
            style:
                QvType.body.copyWith(color: colorScheme.onSurface, height: 1),
          ),
          const SizedBox(width: 12),
          Expanded(
            // The Shield is drawn on the bar (vault: Combat Feedback).
            child: QvShieldedHealthBar(
              currentHealth: character.currentHealth,
              maxHealth: maxHealth,
              shield: context.watch<TodosOverviewCubit>().state.playerShield,
              insetBackgroundType: QvInsetBackgroundType.surface,
              height: 22,
              child: Text(
                healthWithShield('${character.currentHealth} / $maxHealth',
                    context.watch<TodosOverviewCubit>().state.playerShield),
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
        ],
      ),
    );
  }
}
