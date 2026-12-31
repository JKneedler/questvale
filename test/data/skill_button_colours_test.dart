import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/providers/game_data_models/skill_data.dart';
import 'package:questvale/helpers/shared_enums.dart';

// QUES-42: a skill button's rim is its build's colour, core skills are grey,
// and every plate is one neutral near-black (vault: Color Palette → Skill
// Button Colours; Bubble Style → Skill button).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const builds = {
    CharacterClass.mage: {
      SkillButtonColor.pyromancer,
      SkillButtonColor.cryomancer,
      SkillButtonColor.duelist,
    },
    CharacterClass.warrior: {
      SkillButtonColor.juggernaut,
      SkillButtonColor.berserker,
      SkillButtonColor.vanguard,
    },
    CharacterClass.rogue: {
      SkillButtonColor.assassin,
      SkillButtonColor.poison,
      SkillButtonColor.trickster,
    },
  };

  test('rims and the plate match the vault palette', () {
    expect(SkillButtonColor.plateColor, const Color(0xFF26262D));
    const hex = {
      SkillButtonColor.core: 0xFF7D7F8A,
      SkillButtonColor.pyromancer: 0xFFC22F27,
      SkillButtonColor.cryomancer: 0xFF367AE0,
      SkillButtonColor.duelist: 0xFF6A2BAA,
      SkillButtonColor.juggernaut: 0xFF3F78B5,
      SkillButtonColor.berserker: 0xFFB3302A,
      SkillButtonColor.vanguard: 0xFFC79A2E,
      SkillButtonColor.assassin: 0xFF961634,
      SkillButtonColor.poison: 0xFF5E9E1F,
      SkillButtonColor.trickster: 0xFF8C46C8,
    };
    expect(hex.keys.toSet(), SkillButtonColor.values.toSet());
    for (final entry in hex.entries) {
      expect(entry.key.primaryColor, Color(entry.value),
          reason: '${entry.key}');
    }
  });

  group('skills.json', () {
    late List<SkillData> skills;
    setUpAll(() async {
      skills = (await GameData.load()).skills;
    });

    test('every skill is core or one of its own class\'s three builds', () {
      expect(skills, hasLength(109));
      for (final skill in skills) {
        final allowed = {
          SkillButtonColor.core,
          ...builds[skill.characterClass]!,
        };
        expect(allowed, contains(skill.buttonColor), reason: skill.name);
      }
    });

    test('every build has skills, and the basic attacks are core', () {
      for (final classBuilds in builds.values) {
        for (final build in classBuilds) {
          expect(skills.where((s) => s.buttonColor == build), isNotEmpty,
              reason: '$build');
        }
      }
      for (final name in ['Slash', 'Quick Strike', 'Arcane Bolt']) {
        expect(skills.firstWhere((s) => s.name == name).buttonColor,
            SkillButtonColor.core,
            reason: name);
      }
    });

    test('the rulings confirmed by the user (2026-12-31)', () {
      const rulings = {
        'Firebolt': SkillButtonColor.pyromancer,
        'Frost Shard': SkillButtonColor.cryomancer,
        'Kindling Spirit': SkillButtonColor.core,
        'Battle-Hardened': SkillButtonColor.core,
        'War Cry': SkillButtonColor.core,
        'Provoke': SkillButtonColor.vanguard,
        'Challenge': SkillButtonColor.vanguard,
        'Battle Sense': SkillButtonColor.vanguard,
        'Ambush': SkillButtonColor.assassin,
        'Cunning': SkillButtonColor.core,
        'Snare': SkillButtonColor.trickster,
        'Unseen': SkillButtonColor.trickster,
        'Dirty Fighting': SkillButtonColor.poison,
      };
      for (final entry in rulings.entries) {
        expect(skills.firstWhere((s) => s.name == entry.key).buttonColor,
            entry.value,
            reason: entry.key);
      }
    });
  });
}
