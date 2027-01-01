import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/gear_up/skills_gear_up/skills_gear_up_state.dart';
import 'package:questvale/data/models/character_skill.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/mastery_service.dart';

/// A Mastered skill's effect text with [tokens] spent on it: its
/// masteryText's {base>max} numbers filled in, or the plain description
/// for a Mastery without token steps.
String? masteryEffectText(SkillData skill, int tokens) {
  final template = skill.masteryText;
  if (template == null) return skill.masteryDescription;
  return masteryCombatText(
      template,
      SkillMastery(
          level: SkillMastery.requiredLevel,
          apSpent: SkillMastery.thresholdAp,
          tokens: tokens));
}

final _gold = NumberFormat.decimalPattern();

/// "Tokens n / 3" on a Mastered skill's detail, with **Add token** (spends
/// a banked one, any time) and **Move token** (to another Mastered skill
/// for 1 Q, outside a quest). C13; vault: Skills Overview → Mastery.
class MasteryTokensRow extends StatelessWidget {
  final SkillData skill;
  final CharacterSkill owned;

  const MasteryTokensRow({super.key, required this.skill, required this.owned});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final gold = goldIconColor(context);
    final state = context.watch<SkillsGearUpCubit>().state;
    final mastery = SkillMastery.of(owned);
    final tokens = mastery.activeTokens;
    final canAdd = state.bankedTokens > 0 && mastery.canTakeToken;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text('Tokens $tokens / ${SkillMastery.maxTokens}',
                style: QvType.small.copyWith(color: colorScheme.onSurface)),
            const SizedBox(width: 6),
            for (var i = 0; i < SkillMastery.maxTokens; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(left: 3),
                color: i < tokens ? gold : gold.withValues(alpha: 0.2),
              ),
          ]),
          if (canAdd || tokens > 0) ...[
            const SizedBox(height: 8),
            Row(children: [
              if (tokens > 0)
                Expanded(
                  child: _SmallButton(
                    label: 'Move token',
                    primary: false,
                    enabled: !state.inQuest,
                    onTap: () {
                      if (!state.inQuest) _move(context, state);
                    },
                  ),
                ),
              if (tokens > 0 && canAdd) const SizedBox(width: 8),
              if (canAdd)
                Expanded(
                  child: _SmallButton(
                    label: 'Add token',
                    primary: true,
                    enabled: true,
                    onTap: () => _add(context, state),
                  ),
                ),
            ]),
            if (tokens > 0 && state.inQuest)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Tokens can be moved outside a quest.',
                    style: QvType.small.copyWith(color: muted)),
              ),
          ],
        ],
      ),
    );
  }

  void _add(BuildContext context, SkillsGearUpState state) {
    final cubit = context.read<SkillsGearUpCubit>();
    final next = SkillMastery.of(owned).activeTokens + 1;
    final banked = state.bankedTokens;
    QvConfirmationModal.showModal(
      context,
      title: 'Add a token to ${skill.masteryName ?? skill.name}?',
      description: 'With $next token${next == 1 ? '' : 's'}: '
          '${masteryEffectText(skill, next)}\n\n'
          'You have $banked banked. Moving it later costs gold.',
      confirmLabel: 'Add token',
      onConfirm: () async {
        await cubit.addToken(skill.id);
      },
    );
  }

  Future<void> _move(BuildContext context, SkillsGearUpState state) async {
    final cubit = context.read<SkillsGearUpCubit>();
    final gameData = context.read<GameData>();
    final targets = [
      for (final s in state.character.skills)
        if (s.skillId != owned.skillId && SkillMastery.of(s).isMastered) s,
    ];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => _MoveTargetSheet(
        from: skill,
        targets: [
          for (final t in targets)
            if (gameData.skills.firstWhereOrNull((d) => d.id == t.skillId) !=
                null)
              _MoveTarget(
                  gameData.skills.firstWhere((d) => d.id == t.skillId), t),
        ],
      ),
    );
    if (chosen == null || !context.mounted) return;
    final to = gameData.skills.firstWhere((d) => d.id == chosen);
    final price = state.movePrice;
    final gold = state.character.gold;
    final target = targets.firstWhere((t) => t.skillId == chosen);
    final next = SkillMastery.of(target).activeTokens + 1;
    if (gold < price) {
      QvConfirmationModal.showModal(
        context,
        title: 'Not enough gold',
        description: 'Moving a token costs ${_gold.format(price)} gold '
            '(1 Q of your tier). You have ${_gold.format(gold)}.',
        confirmLabel: 'OK',
        onConfirm: () async {},
      );
      return;
    }
    QvConfirmationModal.showModal(
      context,
      title: 'Move a token for ${_gold.format(price)} gold?',
      description: 'From ${skill.name} to ${to.name}.\n\n'
          '${to.masteryName ?? to.name} with $next '
          'token${next == 1 ? '' : 's'}: ${masteryEffectText(to, next)}',
      confirmLabel: 'Move token',
      onConfirm: () async {
        await cubit.moveToken(skill.id, chosen);
      },
    );
  }
}

class _MoveTarget {
  final SkillData data;
  final CharacterSkill owned;

  const _MoveTarget(this.data, this.owned);
}

/// Picks the Mastered skill a token moves to. A full one is greyed out.
class _MoveTargetSheet extends StatelessWidget {
  final SkillData from;
  final List<_MoveTarget> targets;

  const _MoveTargetSheet({required this.from, required this.targets});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final theme = context.watch<ThemeCubit>().state.theme;
    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const QvSheetHeader(title: 'Move a token to'),
              Text('A token from ${from.name} goes to the skill you pick.',
                  style: QvType.small.copyWith(color: muted, height: 1.2)),
              const SizedBox(height: 12),
              if (targets.isEmpty)
                Text('No other skill is Mastered yet.',
                    style: QvType.body.copyWith(color: muted))
              else
                Flexible(
                  child: QvPixelBox(
                    style: QvPixelStyle.standard.withRadius(5),
                    colors: theme.wellColors,
                    kind: QvPixelBoxKind.inset,
                    child: SingleChildScrollView(
                      child: Column(children: [
                        for (var i = 0; i < targets.length; i++) ...[
                          if (i > 0)
                            Container(
                                height: 2,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                color: colorScheme.onSurface
                                    .withValues(alpha: 0.08)),
                          _targetRow(context, targets[i]),
                        ],
                      ]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _targetRow(BuildContext context, _MoveTarget t) {
    final colorScheme = Theme.of(context).colorScheme;
    final mastery = SkillMastery.of(t.owned);
    final full = !mastery.canTakeToken;
    return Opacity(
      opacity: full ? 0.5 : 1,
      child: InkWell(
        onTap: full ? null : () => Navigator.of(context).pop(t.data.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Text(t.data.name,
                    style: QvType.body.copyWith(color: colorScheme.onSurface)),
              ),
              Text(
                  full
                      ? 'Full'
                      : 'Tokens ${mastery.activeTokens} / ${SkillMastery.maxTokens}',
                  style: QvType.small.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.6))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _SmallButton extends StatelessWidget {
  final String label;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;

  const _SmallButton(
      {required this.label,
      required this.primary,
      required this.enabled,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: QvButton(
        height: 40,
        buttonColor: primary ? ButtonColor.primary : ButtonColor.surface,
        onTap: onTap,
        child: Center(
          child: Text(label,
              style: QvType.body.copyWith(
                  color:
                      primary ? colorScheme.onPrimary : colorScheme.onSurface)),
        ),
      ),
    );
  }
}
