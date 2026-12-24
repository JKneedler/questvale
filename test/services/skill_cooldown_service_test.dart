import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/repositories/scheduled_timer_repository.dart';
import 'package:questvale/services/skill_cooldown_service.dart';

// In-memory stand-in for the parts of ScheduledTimerRepository that
// SkillCooldownService uses.
class _FakeTimerRepository implements ScheduledTimerRepository {
  final Map<String, ScheduledTimer> timers = {};

  @override
  Future<Map<String, ScheduledTimer>> getSkillCooldownsForCharacter(
          String characterId) async =>
      {
        for (final t in timers.values)
          if (t.kind == ScheduledTimerKind.skillCooldown &&
              t.ownerId.startsWith('$characterId:'))
            t.payload: t
      };

  @override
  Future<void> updateTimer(ScheduledTimer timer) async =>
      timers[timer.id] = timer;

  @override
  Future<void> deleteTimersByOwnerId(String ownerId) async =>
      timers.removeWhere((_, t) => t.ownerId == ownerId);

  @override
  Future<void> deleteSkillCooldownsForCharacter(String characterId) async =>
      timers.removeWhere((_, t) =>
          t.kind == ScheduledTimerKind.skillCooldown &&
          t.ownerId.startsWith('$characterId:'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ScheduledTimer _cooldown(String skillId, DateTime start, Duration length) =>
    ScheduledTimer(
      id: 'timer-$skillId',
      ownerId: 'character-1:$skillId',
      encounterId: 'encounter-1',
      kind: ScheduledTimerKind.skillCooldown,
      payload: skillId,
      remainingWorkMs: length.inMilliseconds,
      segmentStartedAt: start,
      nextTriggerAt: start.add(length),
    );

void main() {
  final start = DateTime(2026, 1, 1, 12);
  late _FakeTimerRepository repository;
  late SkillCooldownService service;

  setUp(() {
    repository = _FakeTimerRepository();
    service = SkillCooldownService.withRepository(repository);
  });

  test('a cooldown carries its time left from one fight to the next', () async {
    repository.timers['timer-a'] =
        _cooldown('a', start, const Duration(hours: 2));

    // Fight won 30 minutes in; the next fight starts a day later.
    await service.pauseAll('character-1',
        now: start.add(const Duration(minutes: 30)));
    final nextFight = start.add(const Duration(days: 1));
    await service.resumeAll('character-1', now: nextFight);

    final timer = repository.timers['timer-a']!;
    expect(timer.isPaused, isFalse);
    expect(timer.remainingAt(nextFight), const Duration(minutes: 90));
  });

  test('pausing drops cooldowns that already finished', () async {
    repository.timers['timer-a'] =
        _cooldown('a', start, const Duration(minutes: 10));
    repository.timers['timer-b'] =
        _cooldown('b', start, const Duration(hours: 1));

    await service.pauseAll('character-1',
        now: start.add(const Duration(minutes: 20)));

    expect(repository.timers.keys, ['timer-b']);
    expect(repository.timers['timer-b']!.isPaused, isTrue);
  });

  test('resuming twice is the same as resuming once', () async {
    repository.timers['timer-a'] =
        _cooldown('a', start, const Duration(hours: 2)).pausedAt(start);
    final fight = start.add(const Duration(hours: 5));
    await service.resumeAll('character-1', now: fight);
    await service.resumeAll('character-1',
        now: fight.add(const Duration(minutes: 30)));
    expect(repository.timers['timer-a']!.nextTriggerAt,
        fight.add(const Duration(hours: 2)));
  });

  test('ending the quest clears every cooldown of that character', () async {
    repository.timers['timer-a'] =
        _cooldown('a', start, const Duration(hours: 2));
    repository.timers['other'] = _cooldown('x', start, const Duration(hours: 2))
        .copyWith(id: 'other', ownerId: 'character-2:x');

    await service.clearAll('character-1');

    expect(repository.timers.keys, ['other']);
  });
}
