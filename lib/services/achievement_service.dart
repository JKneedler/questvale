import 'package:collection/collection.dart';
import 'package:questvale/data/models/achievement_progress.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/achievement_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/data/repositories/achievement_repository.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/mastery_service.dart';
import 'package:sqflite/sqflite.dart';

// The metrics the catalogue's ladders read (data/achievements.json). Any
// metric not listed in [derived] is a plain counter under its own name.
class AchievementMetrics {
  AchievementMetrics._();

  // Counters (events and bests), recorded by hooks.
  static const activeDays = 'activeDays';
  static const habitStreakDays = 'habitStreakDays';
  static const steadyHands = 'steadyHands';
  static const perfectWeeks = 'perfectWeeks';
  static const hardTasks = 'hardTasks';
  static const earlyRiserDays = 'earlyRiserDays';
  static const backOnTrack = 'backOnTrack';
  static const questsCleared = 'questsCleared';
  static const enemiesDefeated = 'enemiesDefeated';
  static const elitesDefeated = 'elitesDefeated';
  static const miniBossesDefeated = 'miniBossesDefeated';
  static const chestsOpened = 'chestsOpened';
  static const shrinesUsed = 'shrinesUsed';
  static const campfiresRested = 'campfiresRested';
  static const merchantsMet = 'merchantsMet';
  static const ambushesSurvived = 'ambushesSurvived';
  static const bigHit = 'bigHit';
  static const questsFled = 'questsFled';
  static const backOnYourFeet = 'backOnYourFeet';
  static const motesSpent = 'motesSpent';
  static const rageFilled = 'rageFilled';
  static const rogueAmbushes = 'rogueAmbushes';
  static const raiseRarity = 'raiseRarity';
  static const epicDrops = 'epicDrops';
  static const legendaryDrops = 'legendaryDrops';
  static const runesFused = 'runesFused';
  static const goldEarned = 'goldEarned';
  static const itemsSold = 'itemsSold';

  // Worked out from keyed counters.
  static const zonesConquered = 'zonesConquered'; // keys boss:{zoneId}
  static const zoneVeteran = 'zoneVeteran'; // best of clears:{zoneId}
  static const bestiaryZones = 'bestiaryZones'; // keys kill:{enemyDataId}

  // Worked out from the character's state, so the backfill can prove them.
  static const level = 'level';
  static const skillsAtLv5 = 'skillsAtLv5';
  static const masteredSkills = 'masteredSkills';
  static const completions = 'completions';
  static const tier6Legendary = 'tier6Legendary';
  static const allSlotsLegendary = 'allSlotsLegendary';
  static const legendaryRune = 'legendaryRune';
  static const everySocketFilled = 'everySocketFilled';
  static const potionsBrewed = 'potionsBrewed';
  static const potionsAtLv5 = 'potionsAtLv5';
  static const brewingRank = 'brewingRank';
  static const flaskTier = 'flaskTier';

  // Keyed counter prefixes.
  static const bossPrefix = 'boss:';
  static const clearsPrefix = 'clears:';
  static const killPrefix = 'kill:';

  static const keyed = {zonesConquered, zoneVeteran, bestiaryZones};

  static const state = {
    level,
    skillsAtLv5,
    masteredSkills,
    completions,
    tier6Legendary,
    allSlotsLegendary,
    legendaryRune,
    everySocketFilled,
    potionsBrewed,
    potionsAtLv5,
    brewingRank,
    flaskTier,
    // A counter, but also read from CharacterStats.longestStreakAchieved.
    habitStreakDays,
  };

  // The metric a counter key feeds.
  static String forKey(String key) {
    if (key.startsWith(bossPrefix)) return zonesConquered;
    if (key.startsWith(clearsPrefix)) return zoneVeteran;
    if (key.startsWith(killPrefix)) return bestiaryZones;
    return key;
  }
}

// One step of one ladder, earned.
class AchievementEarn {
  final AchievementData achievement;
  // 1 = step I.
  final int step;

  const AchievementEarn(this.achievement, this.step);

  int get tokens => achievement.steps[step - 1].tokens;
  bool get paysTokens => tokens > 0;

  @override
  String toString() => 'AchievementEarn(${achievement.id} $step)';
}

// What the one-time backfill found, for the "While you were away" sheet.
class AchievementBackfill {
  final int badges;
  final int tokens;

  const AchievementBackfill({required this.badges, required this.tokens});

  bool get isEmpty => badges == 0 && tokens == 0;
}

// One card on the Achievements page.
class AchievementCard {
  final AchievementData achievement;
  final AchievementProgress? progress;
  final int value;
  // Each step's threshold, "all" worked out for this character.
  final List<int> thresholds;

  const AchievementCard({
    required this.achievement,
    required this.progress,
    required this.value,
    required this.thresholds,
  });

  int get stepReached => progress?.stepReached ?? 0;
  bool get isComplete => stepReached >= thresholds.length;
  bool get isNew => progress?.isNew ?? false;
  // The next step's threshold, or null once every step is earned.
  int? get nextThreshold => isComplete ? null : thresholds[stepReached];
}

// Achievements (C13; vault: Achievements/Overview). Per character: hooks
// record events into counters, state checks read the save, and every step
// reached is awarded at once (no claim step). A token step adds to the
// character's banked Mastery Tokens. Earns wait in a queue (progress rows
// whose announcedStep is behind) until the UI can show them.
class AchievementService {
  final AchievementRepository repository;
  final List<AchievementData> catalogue;
  // Real zones only (GameData.questZones): dev zones never count.
  final List<QuestZone> zones;
  final List<SkillData> skills;

  AchievementService({
    required this.repository,
    required this.catalogue,
    this.zones = const [],
    this.skills = const [],
  });

  // The app's service: the shipped catalogue, real zones and skills.
  factory AchievementService.forGame(DatabaseExecutor db, GameData gameData) =>
      AchievementService(
        repository: AchievementRepository(db: db),
        catalogue: gameData.achievements,
        zones: gameData.questZones,
        skills: gameData.skills,
      );

  // The loaded game data, set once by GameData.load (like Clock), so hooks
  // deep in services can award without GameData being passed down. Unset
  // (tests that don't load it), [forDb] is null and hooks do nothing.
  static GameData? _game;
  static void useGameData(GameData? gameData) => _game = gameData;
  static AchievementService? forDb(DatabaseExecutor db) =>
      _game == null ? null : AchievementService.forGame(db, _game!);

  static const backfilledKey = 'meta:backfilled';
  // Characters known to be backfilled, to skip the check on every event.
  final Set<String> _backfilled = {};
  static const backfillBadgesKey = 'meta:backfillBadges';
  static const backfillTokensKey = 'meta:backfillTokens';

  // ---- Recording ----

  // Adds [by] to a counter and awards what it reaches.
  Future<List<AchievementEarn>> increment(String characterId, String key,
      {int by = 1}) async {
    if (by <= 0) return const [];
    await ensureBackfilled(characterId);
    await repository.addToCounter(characterId, key, by);
    return evaluate(characterId, metrics: {AchievementMetrics.forKey(key)});
  }

  // Raises a best (biggest hit, longest streak) to [value] if higher.
  Future<List<AchievementEarn>> recordBest(
      String characterId, String key, int value) async {
    await ensureBackfilled(characterId);
    final rose = await repository.raiseCounter(characterId, key, value);
    if (!rose) return const [];
    return evaluate(characterId, metrics: {AchievementMetrics.forKey(key)});
  }

  // Sets a flag counter (a zone's boss killed, an enemy type defeated).
  Future<List<AchievementEarn>> recordFlag(String characterId, String key) =>
      recordBest(characterId, key, 1);

  // Re-checks the ladders read from the character's state (level, skills,
  // gear, runes, potions, flask); call after anything that changes them.
  Future<List<AchievementEarn>> checkState(String characterId) =>
      evaluate(characterId, metrics: AchievementMetrics.state);

  // Awards every step [characterId] has reached on the ladders reading
  // [metrics] (all ladders when null). Runs the one-time backfill first,
  // so an old save's earns show as one summary, not as a toast each.
  Future<List<AchievementEarn>> evaluate(String characterId,
      {Set<String>? metrics}) async {
    await ensureBackfilled(characterId);
    return _evaluate(characterId, metrics: metrics);
  }

  Future<List<AchievementEarn>> _evaluate(String characterId,
      {Set<String>? metrics,
      bool silent = false,
      bool everything = false}) async {
    final state = await repository.readState(characterId);
    if (state == null) return const [];
    final ladders = [
      for (final a in catalogue)
        if (a.appliesTo(state.characterClass) &&
            (metrics == null || metrics.contains(a.metric)))
          a,
    ];
    if (ladders.isEmpty) return const [];
    final counters = await repository.getCounters(characterId);
    final progress = {
      for (final p in await repository.getProgress(characterId))
        p.achievementId: p,
    };
    final now = Clock.now();
    final earns = <AchievementEarn>[];
    var tokens = 0;
    for (final a in ladders) {
      final value = metricValue(a.metric, state, counters);
      final reached = everything
          ? a.steps.length
          : stepsReached(thresholdsFor(a, state), value);
      final old = progress[a.id];
      final before = old?.stepReached ?? 0;
      if (reached <= before) continue;
      for (var step = before + 1; step <= reached; step++) {
        final earn = AchievementEarn(a, step);
        earns.add(earn);
        tokens += earn.tokens;
      }
      final base = old ??
          AchievementProgress(characterId: characterId, achievementId: a.id);
      await repository.upsertProgress(base.copyWith(
        stepReached: reached,
        earnedAt: now,
        announcedStep: silent ? reached : null,
      ));
    }
    if (tokens > 0) await repository.addBankedTokens(characterId, tokens);
    return earns;
  }

  // ---- Backfill ----

  // The one-time backfill (vault: Achievements/Overview, "Retroactivity"):
  // everything the save can prove is awarded silently, and the totals are
  // kept for the "While you were away" sheet. Event counters start at 0,
  // so only state ladders can pay here. Returns the totals the first time
  // (null after).
  // Runs before anything is recorded, so a new event on an old save is
  // announced as usual rather than folded into the summary.
  Future<AchievementBackfill?> ensureBackfilled(String characterId) async {
    if (catalogue.isEmpty || _backfilled.contains(characterId)) return null;
    if (await repository.getCounter(characterId, backfilledKey) > 0) {
      _backfilled.add(characterId);
      return null;
    }
    if (await repository.readState(characterId) == null) return null;
    _backfilled.add(characterId);
    await repository.setCounter(characterId, backfilledKey, 1);
    final earns = await _evaluate(characterId, silent: true);
    final summary = AchievementBackfill(
      badges: earns.where((e) => !e.paysTokens).length,
      tokens: earns.fold(0, (sum, e) => sum + e.tokens),
    );
    if (!summary.isEmpty) {
      await repository.setCounter(
          characterId, backfillBadgesKey, summary.badges);
      await repository.setCounter(
          characterId, backfillTokensKey, summary.tokens);
    }
    return summary;
  }

  // The backfill's totals if its sheet hasn't been shown yet.
  Future<AchievementBackfill?> pendingBackfill(String characterId) async {
    final counters = await repository.getCounters(characterId);
    final badges = counters[backfillBadgesKey];
    final tokens = counters[backfillTokensKey];
    if (badges == null && tokens == null) return null;
    return AchievementBackfill(badges: badges ?? 0, tokens: tokens ?? 0);
  }

  Future<void> clearPendingBackfill(String characterId) async {
    await repository.deleteCounter(characterId, backfillBadgesKey);
    await repository.deleteCounter(characterId, backfillTokensKey);
  }

  // ---- The queue and "New" dots ----

  // Earned steps not yet shown, oldest first.
  Future<List<AchievementEarn>> pendingAnnouncements(String characterId) async {
    final rows = (await repository.getProgress(characterId))
        .where((p) => p.stepReached > p.announcedStep)
        .toList()
      ..sort((a, b) =>
          (a.earnedAt ?? DateTime(0)).compareTo(b.earnedAt ?? DateTime(0)));
    return [
      for (final p in rows)
        if (_byId(p.achievementId) != null)
          for (var step = p.announcedStep + 1; step <= p.stepReached; step++)
            if (step <= _byId(p.achievementId)!.steps.length)
              AchievementEarn(_byId(p.achievementId)!, step),
    ];
  }

  Future<void> markAnnounced(String characterId, {String? achievementId}) =>
      repository.markAnnounced(characterId, achievementId: achievementId);

  Future<void> markSeen(String characterId, {String? achievementId}) =>
      repository.markSeen(characterId, achievementId: achievementId);

  Future<bool> hasUnseen(String characterId) async =>
      (await repository.getProgress(characterId)).any((p) => p.isNew);

  // ---- Reading ----

  Future<int> bankedTokens(String characterId) =>
      repository.getBankedTokens(characterId);

  // Earned badge steps (steps that pay no tokens), for the Account page's
  // live "All characters" total.
  Future<int> badgeCount(String characterId) async {
    var count = 0;
    for (final p in await repository.getProgress(characterId)) {
      final a = _byId(p.achievementId);
      if (a == null) continue;
      for (var i = 0; i < p.stepReached && i < a.steps.length; i++) {
        if (!a.steps[i].paysTokens) count++;
      }
    }
    return count;
  }

  // Dev kit (test characters only, checked by the caller): every ladder the
  // class tracks reaches its last step now, paying its tokens. The earns
  // queue for the announcer like real ones.
  Future<List<AchievementEarn>> earnEverything(String characterId) async {
    await ensureBackfilled(characterId);
    return _evaluate(characterId, everything: true);
  }

  // Dev kit: clears the character's achievements and banked tokens (spent
  // tokens stay on their skills). The backfill runs again on the next
  // event or reload.
  Future<void> resetAll(String characterId) async {
    await repository.deleteAll(characterId);
    _backfilled.remove(characterId);
  }

  // Dev kit: banks [count] tokens.
  Future<void> grantTokens(String characterId, int count) =>
      repository.addBankedTokens(characterId, count);

  // Badges across several characters: the Account page's "All characters"
  // total (QUES-72) passes its real characters' ids. Worked out live,
  // nothing stored (vault: Accounts and Data Ownership).
  Future<int> badgeCountAcross(Iterable<String> characterIds) async {
    var count = 0;
    for (final id in characterIds) {
      count += await badgeCount(id);
    }
    return count;
  }

  // Every ladder the character's class tracks, with its progress.
  Future<List<AchievementCard>> cards(String characterId) async {
    final state = await repository.readState(characterId);
    if (state == null) return const [];
    final counters = await repository.getCounters(characterId);
    final progress = {
      for (final p in await repository.getProgress(characterId))
        p.achievementId: p,
    };
    return [
      for (final a in catalogue)
        if (a.appliesTo(state.characterClass))
          AchievementCard(
            achievement: a,
            progress: progress[a.id],
            value: metricValue(a.metric, state, counters),
            thresholds: thresholdsFor(a, state),
          ),
    ];
  }

  AchievementData? _byId(String id) =>
      catalogue.firstWhereOrNull((a) => a.id == id);

  // ---- Metrics (pure) ----

  // Steps reached in order: a step counts only once every step before it
  // has.
  static int stepsReached(List<int> thresholds, int value) {
    var reached = 0;
    for (final t in thresholds) {
      if (value < t) break;
      reached++;
    }
    return reached;
  }

  List<int> thresholdsFor(AchievementData a, AchievementState state) => [
        for (final s in a.steps) s.at ?? allFor(a.metric, state.characterClass),
      ];

  // What "all" means for [metric].
  int allFor(String metric, CharacterClass characterClass) {
    switch (metric) {
      case AchievementMetrics.masteredSkills:
        return _activeSkillIds(characterClass).length;
      case AchievementMetrics.bestiaryZones:
      case AchievementMetrics.zonesConquered:
        return zones.length;
      case AchievementMetrics.potionsBrewed:
      case AchievementMetrics.potionsAtLv5:
        return Potion.all.length;
    }
    throw ArgumentError('No "all" for metric $metric');
  }

  Set<String> _activeSkillIds(CharacterClass characterClass) => {
        for (final s in skills)
          if (s.characterClass == characterClass && s.type == SkillType.active)
            s.id,
      };

  int metricValue(
      String metric, AchievementState state, Map<String, int> counters) {
    int counter(String key) => counters[key] ?? 0;
    int flag(bool b) => b ? 1 : 0;
    final worn = [
      for (final item in state.gear)
        if (state.wornIds.contains(item.id)) item,
    ];
    switch (metric) {
      case AchievementMetrics.level:
        return state.level;
      case AchievementMetrics.skillsAtLv5:
        return state.skills.where((s) => s.level >= 5).length;
      case AchievementMetrics.masteredSkills:
        // Passives are never cast, so only actives can be Mastered; with
        // no skill data (tests) every Mastered row counts.
        final actives = _activeSkillIds(state.characterClass);
        return state.skills
            .where((s) =>
                (skills.isEmpty || actives.contains(s.skillId)) &&
                SkillMastery.of(s).isMastered)
            .length;
      case AchievementMetrics.completions:
        return state.totalCompleted;
      case AchievementMetrics.habitStreakDays:
        // The saved longest streak is taken as days covered (vault:
        // Retroactivity); hooks record the live count in days.
        final saved = state.longestStreakAchieved;
        final live = counter(metric);
        return saved > live ? saved : live;
      case AchievementMetrics.tier6Legendary:
        return flag(
            state.gear.any((g) => g.tier >= 6 && g.rarity == Rarity.legendary));
      case AchievementMetrics.allSlotsLegendary:
        return flag(worn.length >= 8 &&
            worn.every((g) => g.rarity == Rarity.legendary));
      case AchievementMetrics.legendaryRune:
        return flag(state.runes.any((r) => r.rarity == Rarity.legendary));
      case AchievementMetrics.everySocketFilled:
        var sockets = 0;
        var filled = true;
        for (final item in worn) {
          final open = RuneSockets.countFor(item.type.slot, item.rarity);
          sockets += open;
          final socketed = state.runes
              .where((r) =>
                  r.equipmentId == item.id && (r.socketIndex ?? 99) < open)
              .length;
          if (socketed < open) filled = false;
        }
        return flag(worn.length >= 8 && sockets > 0 && filled);
      case AchievementMetrics.potionsBrewed:
        return state.potions.where((p) => p.level >= 1).length;
      case AchievementMetrics.potionsAtLv5:
        return state.potions.where((p) => p.level >= Potion.maxLevel).length;
      case AchievementMetrics.brewingRank:
        return BrewingRank.rankFor(
            state.potions.fold(0, (sum, p) => sum + p.level));
      case AchievementMetrics.flaskTier:
        return state.flaskTier;
      case AchievementMetrics.zonesConquered:
        return zones
            .where(
                (z) => counter('${AchievementMetrics.bossPrefix}${z.id}') > 0)
            .length;
      case AchievementMetrics.zoneVeteran:
        var best = 0;
        counters.forEach((key, value) {
          if (key.startsWith(AchievementMetrics.clearsPrefix) && value > best) {
            best = value;
          }
        });
        return best;
      case AchievementMetrics.bestiaryZones:
        return zones
            .where((z) =>
                z.shownEnemies.isNotEmpty &&
                z.shownEnemies.every((e) =>
                    counter('${AchievementMetrics.killPrefix}${e.id}') > 0))
            .length;
    }
    return counter(metric);
  }
}
