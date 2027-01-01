import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/achievements/achievement_announcer.dart';
import 'package:questvale/cubits/achievements/achievement_cubit.dart';
import 'package:questvale/cubits/achievements/achievements_page.dart';
import 'package:questvale/data/models/achievement_progress.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../services/achievement_fixtures.dart';
import '../sync/sync_fixtures.dart';

class _NoPersistence implements ThemePersistence {
  @override
  Future<String?> loadThemeId() async => null;
  @override
  Future<void> saveThemeId(String themeId) async {}
}

Widget _themed(Widget child) => BlocProvider(
      create: (_) => ThemeCubit(persistence: _NoPersistence()),
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  sqfliteFfiInit();

  group('AchievementAnnouncementPlan', () {
    test('token steps go on the sheet, badges become toasts', () {
      final plan = AchievementAnnouncementPlan.of([
        AchievementEarn(byId('zones_conquered'), 1),
        AchievementEarn(byId('quests_cleared'), 1),
      ]);
      expect(plan.tokenEarns.map((e) => e.achievement.id), ['zones_conquered']);
      expect(plan.tokens, 1);
      expect(plan.toasts, ['Badge earned: Quests cleared I']);
    });

    test('a ladder that climbs twice at once toasts its highest step', () {
      final plan = AchievementAnnouncementPlan.of([
        AchievementEarn(byId('quests_cleared'), 1),
        AchievementEarn(byId('quests_cleared'), 2),
      ]);
      expect(plan.toasts, ['Badge earned: Quests cleared II']);
    });

    test('past three ladders, one toast with the count', () {
      final plan = AchievementAnnouncementPlan.of([
        for (final id in [
          'quests_cleared',
          'enemies_defeated',
          'chests_opened',
          'shrines_used'
        ])
          AchievementEarn(byId(id), 1),
      ]);
      expect(plan.toasts, ['4 badges earned']);
    });

    test('a one-off is named without a step', () {
      final oneOff = catalogue.firstWhere((a) => a.isOneOff);
      expect(achievementEarnTitle(AchievementEarn(oneOff, 1)), oneOff.name);
    });
  });

  test('the backfill summary line', () {
    expect(
        BackfillSummarySheet.line(
            const AchievementBackfill(badges: 12, tokens: 3)),
        '12 badges, 3 Mastery Tokens');
    expect(
        BackfillSummarySheet.line(
            const AchievementBackfill(badges: 1, tokens: 0)),
        '1 badge');
  });

  group('AchievementCubit', () {
    late Database db;
    late AchievementService service;
    late AchievementCubit cubit;

    setUp(() async {
      db = await freshDb();
      service = AchievementService(
          repository: AchievementRepository(db: db),
          catalogue: catalogue,
          zones: zones,
          skills: skills);
      cubit = AchievementCubit.withService(service);
    });
    tearDown(() async {
      await cubit.close();
      await db.close();
    });

    test('an earn shows once, then the dot clears when seen', () async {
      await addCharacter(db, 'a');
      await service.recordFlag('a', 'boss:${zones.first.id}');
      await cubit.refresh('a');
      expect(cubit.state.hasUnseen, isTrue);
      expect(cubit.state.bankedTokens, 1);

      final news = await cubit.take('a');
      expect(news.backfill, isNull);
      expect(ids(news.earns), ['zones_conquered 1']);
      expect((await cubit.take('a')).isEmpty, isTrue);

      // Announced isn't seen: the dot stays until the page is opened.
      await cubit.refresh('a');
      expect(cubit.state.hasUnseen, isTrue);
      await cubit.markSeen('a');
      expect(cubit.state.hasUnseen, isFalse);
    });

    test('the backfill is one summary, not a queue of earns', () async {
      await addCharacter(db, 'a', totalCompleted: 120);
      await service.ensureBackfilled('a');
      final news = await cubit.take('a');
      expect(news.backfill, isNotNull);
      expect(news.backfill!.badges, greaterThan(0));
      expect(news.earns, isEmpty);
      expect((await cubit.take('a')).isEmpty, isTrue);
    });

    test('the quest hold and settle', () {
      cubit.setQuestHold(true);
      expect(cubit.state.questHold, isTrue);
      cubit.settle();
      cubit.settle();
      expect(cubit.state.settleSerial, 2);
      cubit.setQuestHold(false);
      expect(cubit.state.questHold, isFalse);
    });
  });

  group('widgets', () {
    testWidgets('a ladder row shows its step, progress and New dot',
        (tester) async {
      final a = byId('quests_cleared');
      final card = AchievementCard(
        achievement: a,
        progress: AchievementProgress(
            characterId: 'a',
            achievementId: a.id,
            stepReached: 1,
            earnedAt: DateTime(2027),
            announcedStep: 1,
            seenStep: 0),
        value: 3,
        thresholds: [for (final s in a.steps) s.at!],
      );
      await tester.pumpWidget(_themed(AchievementRow(card: card)));
      expect(find.text('Quests cleared I'), findsOneWidget);
      expect(find.text('3 / ${a.steps[1].at}'), findsOneWidget);
      expect(find.byType(NewDot), findsOneWidget);
    });

    testWidgets('the token sheet names the token and what paid it',
        (tester) async {
      await tester.pumpWidget(_themed(TokenEarnedSheet(
          earns: [AchievementEarn(byId('zones_conquered'), 1)])));
      expect(find.text('+1 Mastery Token'), findsOneWidget);
      expect(find.text('Skill tree'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });
  });
}
