// Misc potions (vault: Potions/Overview, "The 12 potions"; decided
// 2026-12-29, C3). One per zone, each countering what its home zone throws
// at you, brewed at the Lab from the zone's herb and two of its enemies'
// parts. The first brew unlocks a potion at Lv1; each rebrew raises it a
// level, up to Lv5. Levels raise potency only, linearly from the Lv1 value
// to 2× at Lv5. Every buff lasts 3 fights at every level; a cleanse is
// instant. Saved by id, so the order here is free.

// What a potion's effect does. Parsed by nothing and saved nowhere (the
// potion is saved by id), so the order is free.
enum PotionEffectKind {
  damage, // +% damage, into the +% damage pool
  damageReduction, // into the step-0 pool, under its cap
  fireResist,
  iceResist,
  poisonResist,
  allResist, // the three elemental resists
  tenacity, // enemy statuses on you last % shorter
  statusDuration, // your statuses on enemies last % longer
  shield, // a Shield of % max HP on drinking
}

class PotionEffect {
  final PotionEffectKind kind;
  // The Lv1 value; Lv5 is twice this.
  final double base;

  const PotionEffect(this.kind, this.base);

  double valueAt(int level) => Potion.potencyAt(base, level);

  String describeAt(int level) {
    final pct = '+${(valueAt(level) * 100).round()}%';
    switch (kind) {
      case PotionEffectKind.damage:
        return '$pct damage';
      case PotionEffectKind.damageReduction:
        return '$pct damage reduction';
      case PotionEffectKind.fireResist:
        return '$pct Fire resist';
      case PotionEffectKind.iceResist:
        return '$pct Ice resist';
      case PotionEffectKind.poisonResist:
        return '$pct Poison resist';
      case PotionEffectKind.allResist:
        return '$pct to every resist';
      case PotionEffectKind.tenacity:
        return '$pct Tenacity';
      case PotionEffectKind.statusDuration:
        return '$pct Status Duration';
      case PotionEffectKind.shield:
        return 'a Shield of ${(valueAt(level) * 100).round()}% max health';
    }
  }
}

// How much a potion cleanses of the enemy statuses on you.
enum PotionCleanse {
  none,
  // Fieldgrass Tonic: 1 status at Lv1–2, 2 at Lv3–4, all at Lv5, longest
  // remaining first.
  byLevel,
  // Nightshade Purge: every status and timed mark (Condemned, Eclipsed).
  allWithMarks,
}

class Potion {
  /// The potion's 24px art (QUES-15). Until it's drawn, a tinted interface
  /// icon stands in ([PotionTile]).
  String get artPath => 'images/potions/$id.png';

  final String id;
  final String name;
  final String zoneId;
  final String herbId;
  final List<String> partIds;
  final List<PotionEffect> effects;
  final PotionCleanse cleanse;
  // What it's for, one short line ("Your first statuses").
  final String counters;

  const Potion({
    required this.id,
    required this.name,
    required this.zoneId,
    required this.herbId,
    required this.partIds,
    this.effects = const [],
    this.cleanse = PotionCleanse.none,
    required this.counters,
  });

  static const int maxLevel = 5;
  // Every buff lasts this many fights (the fight you drink in counts).
  static const int fights = 3;

  // Lv1 ×1, Lv2 ×1.25 … Lv5 ×2.
  static double potencyAt(double base, int level) =>
      base * (1 + 0.25 * (level.clamp(1, maxLevel) - 1));

  // Statuses a by-level cleanse removes; null = all of them.
  static int? cleanseCountAt(int level) =>
      level >= 5 ? null : (level >= 3 ? 2 : 1);

  bool get hasBuff => effects.isNotEmpty;

  // The whole effect at [level], in one line.
  String describeAt(int level) {
    final parts = <String>[];
    switch (cleanse) {
      case PotionCleanse.byLevel:
        final n = cleanseCountAt(level);
        parts.add(n == null
            ? 'Cleanses every enemy status on you'
            : 'Cleanses $n enemy status${n == 1 ? '' : 'es'} on you');
        break;
      case PotionCleanse.allWithMarks:
        parts.add('Cleanses every enemy status and mark on you');
        break;
      case PotionCleanse.none:
        break;
    }
    if (hasBuff) {
      final buffs = [for (final e in effects) e.describeAt(level)];
      final joined = buffs.length == 1
          ? buffs.first
          : '${buffs.sublist(0, buffs.length - 1).join(', ')} and ${buffs.last}';
      if (effects.first.kind == PotionEffectKind.shield) {
        parts.add('Grants $joined for $fights fights');
      } else {
        parts.add('$joined for $fights fights');
      }
    }
    final text = parts.join(', then ');
    return text[0].toUpperCase() + text.substring(1);
  }

  static Potion? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  static Potion? forZone(String zoneId) {
    for (final p in all) {
      if (p.zoneId == zoneId) return p;
    }
    return null;
  }

  static const List<Potion> all = [
    Potion(
      id: 'fieldgrass-tonic',
      name: 'Fieldgrass Tonic',
      zoneId: 'fieldlands',
      herbId: 'fieldgrass',
      partIds: ['adder-fang', 'vole-whisker'],
      cleanse: PotionCleanse.byLevel,
      counters: 'Your first statuses (Poison, Slow)',
    ),
    Potion(
      id: 'wildheart-tonic',
      name: 'Wildheart Tonic',
      zoneId: 'verdant-hollow',
      herbId: 'glade-moss',
      partIds: ['bear-claw', 'thorn-vine'],
      effects: [PotionEffect(PotionEffectKind.damage, 0.10)],
      counters: 'Enemies that heal off their hits',
    ),
    Potion(
      id: 'mireleaf-antidote',
      name: 'Mireleaf Antidote',
      zoneId: 'ashfen-marsh',
      herbId: 'mireleaf',
      partIds: ['leech-sac', 'bile-gland'],
      effects: [PotionEffect(PotionEffectKind.poisonResist, 0.15)],
      counters: 'Poison hits and DoTs',
    ),
    Potion(
      id: 'stoneskin-draught',
      name: 'Stoneskin Draught',
      zoneId: 'cragspire-foothills',
      herbId: 'crag-thyme',
      partIds: ['shale-core', 'ogre-knuckle'],
      effects: [PotionEffect(PotionEffectKind.damageReduction, 0.08)],
      counters: 'Heavy hitters and Rockfall',
    ),
    Potion(
      id: 'cinderroot-ward',
      name: 'Cinderroot Ward',
      zoneId: 'ember-caverns',
      herbId: 'cinderroot',
      partIds: ['cinder-wing', 'hound-ember'],
      effects: [PotionEffect(PotionEffectKind.fireResist, 0.15)],
      counters: 'Fire hits and Burns',
    ),
    Potion(
      id: 'steadfast-brew',
      name: 'Steadfast Brew',
      zoneId: 'howling-steppe',
      herbId: 'windgrass',
      partIds: ['bison-horn', 'dire-wolf-pelt'],
      effects: [PotionEffect(PotionEffectKind.tenacity, 0.25)],
      counters: 'Sunder and pack riders',
    ),
    Potion(
      id: 'brine-elixir',
      name: 'Brine Elixir',
      zoneId: 'shattered-coast',
      herbId: 'sea-fennel',
      partIds: ['crab-claw', 'troll-barnacle'],
      effects: [PotionEffect(PotionEffectKind.shield, 0.10)],
      counters: 'Hits that strip or ignore your Shield',
    ),
    Potion(
      id: 'prism-draught',
      name: 'Prism Draught',
      zoneId: 'obsidian-depths',
      herbId: 'glassbloom',
      partIds: ['prism-lens', 'obsidian-core'],
      effects: [
        PotionEffect(PotionEffectKind.damage, 0.08),
        PotionEffect(PotionEffectKind.damageReduction, 0.05),
      ],
      counters: 'Heavy Armor and reflected hits',
    ),
    Potion(
      id: 'frostcap-draught',
      name: 'Frostcap Draught',
      zoneId: 'frostbound-expanse',
      herbId: 'frostcap',
      partIds: ['rime-dust', 'mammoth-ivory'],
      effects: [
        PotionEffect(PotionEffectKind.iceResist, 0.15),
        PotionEffect(PotionEffectKind.tenacity, 0.15),
      ],
      counters: 'Ice hits and Slow on you',
    ),
    Potion(
      id: 'gravebloom-elixir',
      name: 'Gravebloom Elixir',
      zoneId: 'tomb-of-whispers',
      herbId: 'gravebloom',
      partIds: ['rattler-bone', 'shade-wisp'],
      effects: [
        PotionEffect(PotionEffectKind.damage, 0.08),
        PotionEffect(PotionEffectKind.statusDuration, 0.15),
      ],
      counters: 'The dead that rise again',
    ),
    Potion(
      id: 'nightshade-purge',
      name: 'Nightshade Purge',
      zoneId: 'eclipsed-citadel',
      herbId: 'nightshade-lily',
      partIds: ['priests-halo', 'knights-seal'],
      cleanse: PotionCleanse.allWithMarks,
      effects: [PotionEffect(PotionEffectKind.damageReduction, 0.05)],
      counters: 'Condemn, and rare huge hits',
    ),
    Potion(
      id: 'voidmoss-elixir',
      name: 'Voidmoss Elixir',
      zoneId: 'heart-of-the-abyss',
      herbId: 'voidmoss',
      partIds: ['void-ichor', 'echo-shard'],
      effects: [
        PotionEffect(PotionEffectKind.allResist, 0.10),
        PotionEffect(PotionEffectKind.damageReduction, 0.05),
      ],
      counters: 'Volleys and a boss that adapts',
    ),
  ];
}

// Brewing Rank (vault: Potions/Overview, "Brewing Proficiency"): counted
// in total potion levels, 60 at most. Ranks II and III open the 2nd and
// 3rd misc potion slots; the first opens with the Lab at level 20.
class BrewingRank {
  BrewingRank._();

  static const List<String> titles = [
    'Novice Brewer',
    'Apprentice Brewer',
    'Adept Brewer',
    'Master Brewer',
    'Grandmaster Brewer',
  ];
  // Total potion levels each rank needs.
  static const List<int> thresholds = [1, 10, 25, 40, 60];
  static const int labLevel = 20;

  // 0 = no rank yet (nothing brewed), else 1–5.
  static int rankFor(int totalLevels) {
    var rank = 0;
    for (var i = 0; i < thresholds.length; i++) {
      if (totalLevels >= thresholds[i]) rank = i + 1;
    }
    return rank;
  }

  // Total levels for the next rank, or null at Grandmaster.
  static int? nextThreshold(int totalLevels) {
    for (final t in thresholds) {
      if (totalLevels < t) return t;
    }
    return null;
  }

  // Misc potion slots: none before the Lab, 1 with it, 2 at Rank II and 3
  // (the most) at Rank III.
  static int slotsFor({required int characterLevel, required int totalLevels}) {
    if (characterLevel < labLevel) return 0;
    final rank = rankFor(totalLevels);
    if (rank >= 3) return 3;
    if (rank >= 2) return 2;
    return 1;
  }

  static const List<String> _numerals = ['I', 'II', 'III', 'IV', 'V'];
  static String numeral(int rank) => _numerals[rank - 1];
}
