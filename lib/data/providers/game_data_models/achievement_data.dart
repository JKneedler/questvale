import 'package:questvale/helpers/shared_enums.dart';

// The achievement catalogue, `data/achievements.json` (C13; vault:
// Achievements/Overview). Each entry is one ladder shown as one card, its
// steps I → II → III…, all read from one metric.
//
// - A token achievement has at least one step that pays Mastery Tokens;
//   its other steps are badges (Active days 7 and 200, for example).
// - A badge pays nothing (cosmetics come later).
// Stored by id, never by index, so entries can be added, reordered or
// retired freely; enums here are only read from JSON.

enum AchievementKind { token, badge }

// The page's groups, in the order they're shown.
enum AchievementCategory { realWorld, questing, character, crafting }

extension AchievementCategoryLabel on AchievementCategory {
  String get label {
    switch (this) {
      case AchievementCategory.realWorld:
        return 'Real-world';
      case AchievementCategory.questing:
        return 'Questing';
      case AchievementCategory.character:
        return 'Character and class';
      case AchievementCategory.crafting:
        return 'Forge, Runes, Lab, Shop';
    }
  }
}

class AchievementStep {
  // The metric value that reaches the step; null for "all", which the
  // service works out per character (every active skill of the class,
  // every zone's roster, every potion).
  final int? at;
  final int tokens;

  const AchievementStep({this.at, this.tokens = 0});

  bool get isAll => at == null;
  bool get paysTokens => tokens > 0;

  factory AchievementStep.fromJson(Object json) {
    if (json is int) return AchievementStep(at: json);
    if (json == 'all') return const AchievementStep();
    final map = json as Map<String, dynamic>;
    final at = map['at'];
    return AchievementStep(
      at: at == 'all' ? null : at as int,
      tokens: map['tokens'] as int? ?? 0,
    );
  }
}

class AchievementData {
  final String id;
  final AchievementKind kind;
  final AchievementCategory category;
  final String name;
  final String description;
  // What the ladder counts: a counter key, or one of the metrics the
  // service works out from the character's state (AchievementMetrics).
  final String metric;
  final List<AchievementStep> steps;
  // Set on class feats: only that class tracks and shows them.
  final CharacterClass? characterClass;

  const AchievementData({
    required this.id,
    required this.kind,
    required this.category,
    required this.name,
    required this.description,
    required this.metric,
    required this.steps,
    this.characterClass,
  });

  bool get isOneOff => steps.length == 1;

  int get totalTokens => steps.fold(0, (sum, s) => sum + s.tokens);

  bool appliesTo(CharacterClass c) =>
      characterClass == null || characterClass == c;

  factory AchievementData.fromJson(Map<String, dynamic> json) {
    final className = json['class'] as String?;
    return AchievementData(
      id: json['id'] as String,
      kind: AchievementKind.values.byName(json['kind'] as String),
      category: AchievementCategory.values.byName(json['category'] as String),
      name: json['name'] as String,
      description: json['description'] as String,
      metric: json['metric'] as String,
      steps: [
        for (final s in json['steps'] as List<dynamic>)
          AchievementStep.fromJson(s as Object),
      ],
      characterClass:
          className == null ? null : CharacterClass.values.byName(className),
    );
  }

  static List<AchievementData> listFromJson(List<dynamic> json) => [
        for (final entry in json)
          AchievementData.fromJson(entry as Map<String, dynamic>),
      ];
}

// Roman numerals for ladder steps (I–XII).
String achievementStepNumeral(int step) {
  const numerals = [
    'I', 'II', 'III', 'IV', 'V', 'VI', //
    'VII', 'VIII', 'IX', 'X', 'XI', 'XII',
  ];
  return step >= 1 && step <= numerals.length ? numerals[step - 1] : '$step';
}
