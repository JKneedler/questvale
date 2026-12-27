import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/services/mastery_service.dart';

SkillMastery _mastered(int tokens) =>
    SkillMastery(level: 5, apSpent: SkillMastery.thresholdAp, tokens: tokens);

void main() {
  test('fills token-scaled numbers', () {
    const flurry = 'On a crit, it strikes again at {50>100}% of its damage.';
    expect(masteryCombatText(flurry, _mastered(0)),
        'On a crit, it strikes again at 50% of its damage.');
    expect(masteryCombatText(flurry, _mastered(1)),
        'On a crit, it strikes again at 67% of its damage.');
    expect(masteryCombatText(flurry, _mastered(3)),
        'On a crit, it strikes again at 100% of its damage.');
  });

  test('durations, plurals and token-only parts', () {
    expect(masteryCombatText('Exposed for {2>6:h}.', _mastered(1)),
        'Exposed for 3h 20m.');
    expect(masteryCombatText('Exposed for {2>6:h}.', _mastered(0)),
        'Exposed for 2h.');
    expect(
        masteryCombatText('Slowing {1>3} other {enemy|enemies}.', _mastered(0)),
        'Slowing 1 other enemy.');
    expect(
        masteryCombatText('Slowing {1>3} other {enemy|enemies}.', _mastered(3)),
        'Slowing 3 other enemies.');
    const relentless = 'Its cooldown resets.[[ Next one deals {0>50}% more.]]';
    expect(masteryCombatText(relentless, _mastered(0)), 'Its cooldown resets.');
    expect(masteryCombatText(relentless, _mastered(3)),
        'Its cooldown resets. Next one deals 50% more.');
  });

  test('every Mastery has combat text that renders cleanly', () {
    final skills = jsonDecode(File('data/skills.json').readAsStringSync())
        as List<dynamic>;
    for (final skill in skills.cast<Map<String, dynamic>>()) {
      if (skill['masteryDescription'] == null) continue;
      final template = skill['masteryText'] as String?;
      expect(template, isNotNull, reason: '${skill['id']} has no masteryText');
      for (var tokens = 0; tokens <= 3; tokens++) {
        final text = masteryCombatText(template!, _mastered(tokens));
        expect(text, isNot(matches(RegExp(r'[{}\[\]]'))),
            reason: '${skill['id']} at $tokens tokens: $text');
        expect(text, isNot(contains('Tokens')), reason: '${skill['id']}');
      }
    }
  });
}
