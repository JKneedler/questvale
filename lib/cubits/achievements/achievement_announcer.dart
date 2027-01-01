import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:questvale/cubits/home/nav_cubit.dart';
import 'package:questvale/cubits/home/nav_state.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/cubits/world_tab/town/skills_row.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

/// "Step name" for an earn: "Quests cleared II", or just the name for a
/// one-off ("First Legendary").
String achievementEarnTitle(AchievementEarn earn) => earn.achievement.isOneOff
    ? earn.achievement.name
    : '${earn.achievement.name} ${achievementStepNumeral(earn.step)}';

/// What the announcer shows for a batch of earns: every token step on one
/// sheet, then the badges as toasts (the highest step per ladder; past three
/// ladders, one toast with the count).
class AchievementAnnouncementPlan {
  final List<AchievementEarn> tokenEarns;
  final List<String> toasts;

  const AchievementAnnouncementPlan(
      {required this.tokenEarns, required this.toasts});

  int get tokens => tokenEarns.fold(0, (sum, e) => sum + e.tokens);

  static const maxBadgeToasts = 3;

  factory AchievementAnnouncementPlan.of(List<AchievementEarn> earns) {
    final tokenEarns = [
      for (final e in earns)
        if (e.paysTokens) e,
    ];
    final best = <String, AchievementEarn>{};
    for (final e in earns) {
      if (e.paysTokens) continue;
      final had = best[e.achievement.id];
      if (had == null || e.step > had.step) best[e.achievement.id] = e;
    }
    final badges = best.values.toList();
    final toasts = badges.length > maxBadgeToasts
        ? ['${badges.length} badges earned']
        : [for (final b in badges) 'Badge earned: ${achievementEarnTitle(b)}'];
    return AchievementAnnouncementPlan(tokenEarns: tokenEarns, toasts: toasts);
  }
}

/// Shows achievement earns as they happen (C13; vault: Achievements/
/// Overview, "How earning feels"): the one "While you were away" sheet after
/// the backfill, a "+1 Mastery Token" sheet for token steps and a toast per
/// badge. It looks whenever the character reloads, the tab changes or the
/// quest screen settles. While the quest screen is up on the World tab,
/// earns wait until it settles (the next room has arrived, or the summary
/// shows) or closes, so nothing pops up mid-fight.
class AchievementAnnouncer extends StatefulWidget {
  final Widget child;

  const AchievementAnnouncer({super.key, required this.child});

  @override
  State<AchievementAnnouncer> createState() => _AchievementAnnouncerState();
}

class _AchievementAnnouncerState extends State<AchievementAnnouncer> {
  static const _debounce = Duration(milliseconds: 400);

  Timer? _timer;
  bool _settled = false;
  bool _running = false;
  bool _again = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool get _held =>
      context.read<AchievementCubit>().state.questHold &&
      context.read<NavCubit>().state.tab == 0;

  void _schedule({bool settled = false}) {
    _settled = _settled || settled;
    _timer?.cancel();
    _timer = Timer(_debounce, _run);
  }

  Future<void> _run() async {
    if (!mounted) return;
    if (_running) {
      _again = true;
      return;
    }
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) return;
    final cubit = context.read<AchievementCubit>();
    final settled = _settled;
    _settled = false;
    _running = true;
    try {
      await cubit.refresh(character.id);
      if (!mounted || (_held && !settled)) return;
      final news = await cubit.take(character.id);
      if (!mounted || news.isEmpty) return;
      await _show(news);
      await cubit.refresh(character.id);
    } finally {
      _running = false;
    }
    if (_again && mounted) {
      _again = false;
      _schedule();
    }
  }

  Future<void> _show(AchievementAnnouncements news) async {
    final backfill = news.backfill;
    if (backfill != null) {
      final skills = await showAchievementSheet(
          context, (_) => BackfillSummarySheet(backfill: backfill));
      if (!mounted) return;
      if (skills == true) {
        showSkillsSheet(context);
        return;
      }
    }
    final plan = AchievementAnnouncementPlan.of(news.earns);
    if (plan.tokenEarns.isNotEmpty) {
      final skills = await showAchievementSheet(
          context, (_) => TokenEarnedSheet(earns: plan.tokenEarns));
      if (!mounted) return;
      if (skills == true) showSkillsSheet(context);
    }
    for (final message in plan.toasts) {
      if (!mounted) return;
      showMessageToast(context, message);
      await Future<void>.delayed(messageToastDuration(message));
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocListener(
      listeners: [
        BlocListener<PlayerCubit, PlayerState>(
          listener: (_, __) => _schedule(),
        ),
        BlocListener<NavCubit, NavState>(
          listenWhen: (a, b) => a.tab != b.tab,
          listener: (_, __) => _schedule(),
        ),
        BlocListener<AchievementCubit, AchievementState>(
          listenWhen: (a, b) =>
              a.settleSerial != b.settleSerial || (a.questHold && !b.questHold),
          listener: (_, state) => _schedule(settled: true),
        ),
      ],
      child: widget.child,
    );
  }
}

/// Opens an achievement sheet on the root navigator. It pops true for
/// "Skill tree", which the caller opens from its own context (the skill
/// tree needs PlayerCubit and GameData, which sit below the root).
Future<bool?> showAchievementSheet(
        BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: builder,
    );

class _SheetShell extends StatelessWidget {
  final String title;
  final Widget? leading;
  final List<Widget> children;

  const _SheetShell(
      {required this.title, this.leading, required this.children});

  @override
  Widget build(BuildContext context) => QvBackground(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvSheetHeader(title: title, leading: leading),
              ...children,
            ],
          ),
        ),
      );
}

Widget _buttons(BuildContext context,
    {required String secondary,
    required String primary,
    required VoidCallback onPrimary}) {
  final colorScheme = Theme.of(context).colorScheme;
  return Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(children: [
      Expanded(
        child: QvButton(
          height: 48,
          buttonColor: ButtonColor.surface,
          onTap: () => Navigator.of(context).pop(),
          child: Center(
              child: Text(secondary,
                  style: QvType.body.copyWith(color: colorScheme.onSurface))),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: QvButton(
          height: 48,
          buttonColor: ButtonColor.primary,
          onTap: onPrimary,
          child: Center(
              child: Text(primary,
                  style: QvType.body.copyWith(color: colorScheme.onPrimary))),
        ),
      ),
    ]),
  );
}

/// "+1 Mastery Token": which achievement paid it, the new bank, and a way
/// to the skill tree where tokens are spent.
class TokenEarnedSheet extends StatelessWidget {
  final List<AchievementEarn> earns;

  const TokenEarnedSheet({super.key, required this.earns});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final tokens = earns.fold<int>(0, (sum, e) => sum + e.tokens);
    return _SheetShell(
      title: '+$tokens Mastery Token${tokens == 1 ? '' : 's'}',
      leading: QvIcon(GameIcons.star, size: 20, color: goldIconColor(context)),
      children: [
        for (final e in earns)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(achievementEarnTitle(e),
                    style: QvType.body.copyWith(color: colorScheme.onSurface)),
                Text(e.achievement.description,
                    style: QvType.small.copyWith(color: muted, height: 1.1)),
              ],
            ),
          ),
        const SizedBox(height: 4),
        Text(
            'Spend it on a Mastered skill in the skill tree. '
            'Unspent tokens are kept.',
            style: QvType.small.copyWith(color: muted, height: 1.2)),
        _buttons(context,
            secondary: 'Later',
            primary: 'Skill tree',
            onPrimary: () => Navigator.of(context).pop(true)),
      ],
    );
  }
}

/// "While you were away": the one summary of what the backfill found in
/// the save, shown once after the update instead of a toast per badge.
class BackfillSummarySheet extends StatelessWidget {
  final AchievementBackfill backfill;

  const BackfillSummarySheet({super.key, required this.backfill});

  static String line(AchievementBackfill b) {
    final parts = <String>[
      if (b.badges > 0) '${b.badges} badge${b.badges == 1 ? '' : 's'}',
      if (b.tokens > 0) '${b.tokens} Mastery Token${b.tokens == 1 ? '' : 's'}',
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return _SheetShell(
      title: 'While you were away',
      leading:
          QvIcon(GameIcons.trophy, size: 20, color: goldIconColor(context)),
      children: [
        Text(line(backfill),
            style: QvType.title.copyWith(color: colorScheme.onSurface)),
        const SizedBox(height: 4),
        Text(
            'Achievements have arrived. These were earned by what you had '
            'already done. See them all in the Guild Hall in Town.',
            style: QvType.small.copyWith(color: muted, height: 1.2)),
        if (backfill.tokens > 0)
          _buttons(context,
              secondary: 'Close',
              primary: 'Skill tree',
              onPrimary: () => Navigator.of(context).pop(true))
        else
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: QvButton(
              height: 48,
              buttonColor: ButtonColor.primary,
              onTap: () => Navigator.of(context).pop(),
              child: Center(
                  child: Text('Got it',
                      style:
                          QvType.body.copyWith(color: colorScheme.onPrimary))),
            ),
          ),
      ],
    );
  }
}
