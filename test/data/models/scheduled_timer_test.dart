import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/models/scheduled_timer.dart';

ScheduledTimer _cooldown(DateTime start, Duration length) => ScheduledTimer(
      id: 't1',
      ownerId: 'character-1:mage-1-firebolt',
      encounterId: 'encounter-1',
      kind: ScheduledTimerKind.skillCooldown,
      payload: 'mage-1-firebolt',
      remainingWorkMs: length.inMilliseconds,
      segmentStartedAt: start,
      nextTriggerAt: start.add(length),
    );

void main() {
  final start = DateTime(2026, 1, 1, 12);

  test('a running timer counts down to its deadline', () {
    final timer = _cooldown(start, const Duration(hours: 2));
    expect(timer.isPaused, isFalse);
    expect(timer.remainingAt(start.add(const Duration(minutes: 30))),
        const Duration(minutes: 90));
    expect(timer.isDueAt(start.add(const Duration(hours: 3))), isTrue);
  });

  test('pausing freezes the time left, however long it stays paused', () {
    final paused = _cooldown(start, const Duration(hours: 2))
        .pausedAt(start.add(const Duration(minutes: 30)));
    expect(paused.isPaused, isTrue);
    expect(paused.remainingWorkMs, const Duration(minutes: 90).inMilliseconds);
    final muchLater = start.add(const Duration(days: 3));
    expect(paused.remainingAt(muchLater), const Duration(minutes: 90));
    expect(paused.isDueAt(muchLater), isFalse);
    // Anything that only reads the deadline also sees it as not due.
    expect(paused.nextTriggerAt.isAfter(muchLater), isTrue);
  });

  test('resuming picks up where it stopped', () {
    final paused = _cooldown(start, const Duration(hours: 2))
        .pausedAt(start.add(const Duration(minutes: 30)));
    final resumeAt = start.add(const Duration(days: 1));
    final resumed = paused.resumedAt(resumeAt);
    expect(resumed.isPaused, isFalse);
    expect(resumed.nextTriggerAt, resumeAt.add(const Duration(minutes: 90)));
    expect(resumed.remainingAt(resumeAt.add(const Duration(minutes: 60))),
        const Duration(minutes: 30));
  });

  test('pausing a paused timer or resuming a running one changes nothing',
      () {
    final running = _cooldown(start, const Duration(hours: 2));
    expect(identical(running.resumedAt(start), running), isTrue);
    final paused = running.pausedAt(start);
    expect(identical(paused.pausedAt(start.add(const Duration(hours: 1))),
            paused),
        isTrue);
  });
}
