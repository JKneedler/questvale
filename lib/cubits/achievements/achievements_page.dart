import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite/sqflite.dart';

enum AchievementsTab { tokens, badges }

/// The Achievements page, opened by the Guild Hall tile (C13; vault:
/// Achievements/Overview, "Where They're Shown"). A Tokens | Badges
/// segmented control, then each category as a section label over a well
/// of ladders. A ladder shows its steps as pips (gold for a step that pays
/// a token), its next threshold with a bar, and a "New" dot until seen.
/// Leaving the page marks everything seen.
///
/// B13 adds guild quests as a second top-level segment (Achievements |
/// Guild quests); this widget is then that segment's body.
class AchievementsPage extends StatefulWidget {
  const AchievementsPage({super.key});

  @override
  State<AchievementsPage> createState() => _AchievementsPageState();
}

class _AchievementsPageState extends State<AchievementsPage> {
  AchievementsTab _tab = AchievementsTab.tokens;
  List<AchievementCard> _cards = const [];
  int _banked = 0;
  int _badges = 0;
  bool _loaded = false;

  late final AchievementService _service = AchievementService.forGame(
      context.read<Database>(), context.read<GameData>());
  late final String _characterId =
      context.read<PlayerCubit>().state.character!.id;
  AchievementCubit? _cubit;

  @override
  void initState() {
    super.initState();
    _cubit = context.read<AchievementCubit?>();
    _load();
  }

  @override
  void dispose() {
    // Everything on the page has now been seen.
    final cubit = _cubit;
    final service = _service;
    final id = _characterId;
    if (cubit != null) {
      cubit.markSeen(id);
    } else {
      service.markSeen(id);
    }
    super.dispose();
  }

  Future<void> _load() async {
    final cards = await _service.cards(_characterId);
    final banked = await _service.bankedTokens(_characterId);
    final badges = await _service.badgeCount(_characterId);
    if (!mounted) return;
    setState(() {
      _cards = cards;
      _banked = banked;
      _badges = badges;
      _loaded = true;
    });
  }

  int get _tokensEarned => _cards.fold(0, (sum, c) {
        var tokens = 0;
        for (var i = 0; i < c.stepReached; i++) {
          tokens += c.achievement.steps[i].tokens;
        }
        return sum + tokens;
      });

  int get _tokensTotal =>
      _cards.fold(0, (sum, c) => sum + c.achievement.totalTokens);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final kind = _tab == AchievementsTab.tokens
        ? AchievementKind.token
        : AchievementKind.badge;
    final shown = [
      for (final c in _cards)
        if (c.achievement.kind == kind) c,
    ];

    final list = <Widget>[];
    for (final category in AchievementCategory.values) {
      final cards =
          shown.where((c) => c.achievement.category == category).toList();
      if (cards.isEmpty) continue;
      list.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(category.label, style: QvType.body.copyWith(color: muted)),
      ));
      list.add(_Well(children: [
        for (final c in cards) AchievementRow(card: c),
      ]));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            _Chip(
              icon: QvIcon(GameIcons.star,
                  size: 12, color: goldIconColor(context)),
              text: '$_banked banked',
            ),
          ],
        ),
        const SizedBox(height: 12),
        QvSegmentedControl<AchievementsTab>(
          insetType: QvInsetBackgroundType.surface,
          itemSize: 44,
          highlightWidthFraction: 0.94,
          items: const [
            QvSegmentedControlItem(
                value: AchievementsTab.tokens, label: 'Tokens'),
            QvSegmentedControlItem(
                value: AchievementsTab.badges, label: 'Badges'),
          ],
          selectedValue: _tab,
          onChanged: (t) => setState(() => _tab = t),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
              _tab == AchievementsTab.tokens
                  ? '$_tokensEarned of $_tokensTotal Mastery Tokens earned. '
                      'Spend them on Mastered skills in the skill tree.'
                  : '$_badges badges earned. A record of what you\'ve done; '
                      'they pay nothing yet.',
              style: QvType.small.copyWith(color: muted, height: 1.2)),
        ),
        Expanded(
          child: !_loaded
              ? const SizedBox.shrink()
              : QvFadingScrollable(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 12),
                    children: list,
                  ),
                ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final Widget icon;
  final String text;

  const _Chip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final colorScheme = Theme.of(context).colorScheme;
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      compact: true,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        icon,
        const SizedBox(width: 6),
        Text(text,
            style:
                QvType.body.copyWith(color: colorScheme.onSurface, height: 1)),
      ]),
    );
  }
}

class _Well extends StatelessWidget {
  final List<Widget> children;

  const _Well({required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final colorScheme = Theme.of(context).colorScheme;
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0)
            Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                color: colorScheme.onSurface.withValues(alpha: 0.08)),
          children[i],
        ],
      ]),
    );
  }
}

/// The "New" dot: one small pixel block in Primary.
class NewDot extends StatelessWidget {
  final double size;

  const NewDot({super.key, this.size = 8});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        color: Theme.of(context).colorScheme.primary,
      );
}

/// One ladder: its name and step, the pips, then progress to the next
/// step. An unearned one-off is greyed out.
class AchievementRow extends StatelessWidget {
  final AchievementCard card;

  const AchievementRow({super.key, required this.card});

  static final _number = NumberFormat.decimalPattern();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final a = card.achievement;
    final reached = card.stepReached;
    final next = card.nextThreshold;
    final title = a.isOneOff || reached == 0
        ? a.name
        : '${a.name} ${achievementStepNumeral(reached)}';

    String? status;
    if (card.isComplete) {
      status = a.isOneOff ? 'Earned' : 'Every step earned';
    } else if (next != null && next > 1) {
      final pays = a.steps[reached].tokens;
      status = '${_number.format(min(card.value, next))} / '
          '${_number.format(next)}'
          '${pays > 0 ? '  ·  +$pays Mastery Token' : ''}';
    } else if (a.steps[reached].paysTokens) {
      status = '+${a.steps[reached].tokens} Mastery Token';
    }

    return Opacity(
      opacity: a.isOneOff && reached == 0 ? 0.5 : 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              if (card.isNew) ...[
                const NewDot(),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(title,
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1.1)),
              ),
              if (!a.isOneOff) _Pips(card: card),
            ]),
            const SizedBox(height: 2),
            Text(a.description,
                style: QvType.small.copyWith(color: muted, height: 1.1)),
            if (status != null) ...[
              const SizedBox(height: 6),
              Row(children: [
                if (!card.isComplete && next != null && next > 1) ...[
                  Expanded(
                    child: QvBar(
                      currentValue: min(card.value, next),
                      maxValue: next,
                      resource: QvBarResource.exp,
                      height: 10,
                      radius: 2,
                      child: const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(status,
                    style: QvType.small.copyWith(
                        color: card.isComplete ? colorScheme.onSurface : muted,
                        height: 1)),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

// One pip per step: filled once earned, gold where the step pays a token.
class _Pips extends StatelessWidget {
  final AchievementCard card;

  const _Pips({required this.card});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final gold = goldIconColor(context);
    final steps = card.achievement.steps;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < steps.length; i++)
        Container(
          width: 6,
          height: 6,
          margin: const EdgeInsets.only(left: 3),
          color: i < card.stepReached
              ? (steps[i].paysTokens ? gold : colorScheme.onSurface)
              : (steps[i].paysTokens ? gold : colorScheme.onSurface)
                  .withValues(alpha: 0.2),
        ),
    ]);
  }
}
