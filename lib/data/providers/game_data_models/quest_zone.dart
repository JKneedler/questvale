import 'package:collection/collection.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';

// A zone's environmental modifier (vault: Zone Design, "Environmental
// modifiers"; B11): a trade, a threat plus an exploit, on every room of the
// zone's quests. Shown as a chip on the Quest Board and in combat. Its rule
// is code keyed by [id] (ZoneModifiers); the text is for the player.
class ZoneModifier {
  final String id;
  final String name;
  // The one-sentence rule.
  final String description;

  const ZoneModifier(
      {required this.id, required this.name, required this.description});

  factory ZoneModifier.fromJson(Map<String, dynamic> json) => ZoneModifier(
        id: json['id'] as String,
        name: json['name'] as String,
        description: (json['description'] as String?) ?? '',
      );
}

class QuestZone {
  final String id;
  final String name;
  final int requiredLevel;
  final int maxLevel;
  // The zone's tier, I to VI, two zones each (vault: Tiers, "Tiers and
  // Zones"): sets its upgrade material, gear drops and enemy armor scale.
  final int tier;
  final int minFloors;
  final int maxFloors;
  final int minEncountersPerFloor;
  final int maxEncountersPerFloor;

  // The completion bonus, paid only when the last room of the last floor
  // is cleared; fleeing or dying keeps everything else but not this
  // (vault: Quests/Overview, "Completion Bonus and Chest Gold").
  final int completionMinGold;
  final int completionMaxGold;
  final int completionExp;
  // The tier's upgrade material, also paid only on a full clear: a count
  // in [completionMinMaterials, completionMaxMaterials] (vault:
  // Quests/Overview, budgeted per AP like gold). GameData resolves the
  // material from the zone's tier; null when the zone pays none.
  final String? completionMaterialId;
  // The zone's herb (C3): dropped by its normal enemies and bosses, brewed
  // into its potion; null in dev zones.
  final String? herbId;
  final int completionMinMaterials;
  final int completionMaxMaterials;
  final List<EnemyData> enemies;
  // A developer zone (Training Grounds; vault: Account Page, "Training
  // Grounds"): from data/dev_zones.json, never in questZones, shown only in
  // developer mode on a test character.
  final bool isDev;
  // Developer Room Tour: every room of a quest in this fixed order, one
  // per encounter, instead of rolling them. Each is an EncounterType's
  // name, or "elite" (a fight led by an Elite). Empty for every real zone.
  final List<String> scriptedRooms;
  // A developer zone that borrows another zone's enemies (by id), ahead
  // of its own; GameData.load fills them in.
  final String? enemiesFrom;
  // At most one per zone; none in Fieldlands.
  final ZoneModifier? modifier;
  // The zone's background is dark under the status bar, so quest screens
  // use light status-bar icons (QUES-51; vault: App Structure, "Status-bar
  // style on quest screens"). From the zone's "darkScene"; false (dark
  // icons) when missing, dev zones included.
  final bool darkScene;

  QuestZone({
    required this.id,
    required this.name,
    required this.requiredLevel,
    required this.maxLevel,
    this.tier = 1,
    required this.minFloors,
    required this.maxFloors,
    required this.minEncountersPerFloor,
    required this.maxEncountersPerFloor,
    required this.completionMinGold,
    required this.completionMaxGold,
    required this.completionExp,
    this.completionMaterialId,
    this.herbId,
    this.completionMinMaterials = 0,
    this.completionMaxMaterials = 0,
    this.enemies = const [],
    this.isDev = false,
    this.scriptedRooms = const [],
    this.enemiesFrom,
    this.modifier,
    this.darkScene = false,
  });

  // The enemies a normal fight picks from: everything but the zone's
  // mini-boss and final boss, which only appear in their own rooms
  // (vault: Quests/Overview, "Boss rooms").
  // Companions and retired placeholders never come into a normal fight.
  List<EnemyData> get normalEnemies => [
        for (final e in enemies)
          if (e.role == EnemyRole.normal && !e.retired) e,
      ];

  // What the Quest Board lists: everything but the retired placeholders.
  List<EnemyData> get shownEnemies => [
        for (final e in enemies)
          if (!e.retired) e,
      ];

  // [boss]'s companions' data, in its order (unknown ids are skipped).
  List<EnemyData> companionsOf(EnemyData boss) => [
        for (final id in boss.companions)
          ...enemies.where((e) => e.id == id).take(1),
      ];

  // [enemy]'s data as it fights: its zone entry, scaled up if it spawned as
  // an Elite. Every lookup of a live enemy's data goes through here so
  // health, hits, timers and rewards all see the same numbers.
  // A returning mini-boss gets its return specials.
  EnemyData? dataFor(Enemy enemy) {
    final data = enemies.firstWhereOrNull((d) => d.id == enemy.enemyDataId);
    if (data == null) return null;
    if (enemy.returnCount > 0 && data.returns.isNotEmpty) {
      return _returnData.putIfAbsent('${data.id}#${enemy.returnCount}',
          () => data.withReturns(enemy.returnCount));
    }
    if (!enemy.isElite) return data;
    return _eliteData.putIfAbsent(data.id, data.asElite);
  }

  final Map<String, EnemyData> _eliteData = {};
  final Map<String, EnemyData> _returnData = {};

  // The zone's mini-boss and final boss: entries in its enemy list tagged
  // "role": "miniBoss" / "boss" (one of each; null until the zone has one).
  // A retired placeholder boss is never the zone's boss.
  EnemyData? get miniBoss => enemies
      .firstWhereOrNull((e) => e.role == EnemyRole.miniBoss && !e.retired);
  EnemyData? get boss =>
      enemies.firstWhereOrNull((e) => e.role == EnemyRole.boss && !e.retired);

  @override
  String toString() {
    return 'QuestZone(id: $id, name: $name, requiredLevel: $requiredLevel, maxLevel: $maxLevel, tier: $tier, minFloors: $minFloors, maxFloors: $maxFloors, minEncountersPerFloor: $minEncountersPerFloor, maxEncountersPerFloor: $maxEncountersPerFloor, completionMinGold: $completionMinGold, completionMaxGold: $completionMaxGold, completionExp: $completionExp, completionMaterialId: $completionMaterialId, completionMinMaterials: $completionMinMaterials, completionMaxMaterials: $completionMaxMaterials, enemies: $enemies)';
  }

  QuestZone copyWith({
    String? name,
    int? requiredLevel,
    int? maxLevel,
    int? tier,
    int? minFloors,
    int? maxFloors,
    int? minEncountersPerFloor,
    int? maxEncountersPerFloor,
    int? completionMinGold,
    int? completionMaxGold,
    int? completionExp,
    String? completionMaterialId,
    int? completionMinMaterials,
    int? completionMaxMaterials,
    List<EnemyData>? enemies,
    bool? isDev,
    List<String>? scriptedRooms,
  }) {
    return QuestZone(
      id: id,
      name: name ?? this.name,
      requiredLevel: requiredLevel ?? this.requiredLevel,
      maxLevel: maxLevel ?? this.maxLevel,
      tier: tier ?? this.tier,
      minFloors: minFloors ?? this.minFloors,
      maxFloors: maxFloors ?? this.maxFloors,
      minEncountersPerFloor:
          minEncountersPerFloor ?? this.minEncountersPerFloor,
      maxEncountersPerFloor:
          maxEncountersPerFloor ?? this.maxEncountersPerFloor,
      completionMinGold: completionMinGold ?? this.completionMinGold,
      completionMaxGold: completionMaxGold ?? this.completionMaxGold,
      completionExp: completionExp ?? this.completionExp,
      completionMaterialId: completionMaterialId ?? this.completionMaterialId,
      completionMinMaterials:
          completionMinMaterials ?? this.completionMinMaterials,
      completionMaxMaterials:
          completionMaxMaterials ?? this.completionMaxMaterials,
      enemies: enemies ?? this.enemies,
      isDev: isDev ?? this.isDev,
      scriptedRooms: scriptedRooms ?? this.scriptedRooms,
      enemiesFrom: enemiesFrom,
      modifier: modifier,
      herbId: herbId,
      darkScene: darkScene,
    );
  }
}
