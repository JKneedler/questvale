import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/services/quest_service.dart';

/// The rooms an average full run of a zone holds, by kind (vault: Quests/
/// Overview, "Quest Structure Numbers"; Combat Formulas, "AP per Run").
/// The quest's first room is always a fight; every floor's last room is its
/// mini-boss, and the last floor's is the final boss; every other room rolls
/// a chest, a Shrine, a Campfire or a Stranded Merchant at QuestService's
/// chances, otherwise a fight. (The one-per-floor caps are left out: at 5%
/// and 2% a second one on a floor is rare.)
class RunShape {
  final double fights;
  final double chests;
  final double shrines;
  final double campfires;
  final double merchants;
  final double miniBossRooms;
  final double bossRooms;

  const RunShape({
    required this.fights,
    required this.chests,
    this.shrines = 0,
    this.campfires = 0,
    this.merchants = 0,
    required this.miniBossRooms,
    required this.bossRooms,
  });

  double get rooms =>
      fights +
      chests +
      shrines +
      campfires +
      merchants +
      miniBossRooms +
      bossRooms;

  /// The run [zone] gives as its data stands: a boss room exists only once
  /// the zone has that boss. With [assumeBosses] every zone is taken to have
  /// both, as designed (vault: Zone Design, "Per-zone data"), which is what
  /// the reward budget plans for before a zone's bosses are written.
  factory RunShape.expected(QuestZone zone,
      {bool assumeBosses = false,
      double chestChance = QuestService.chestChance,
      double shrineChance = QuestService.shrineChance,
      double campfireChance = QuestService.campfireChance,
      double merchantChance = QuestService.merchantChance}) {
    final floors = (zone.minFloors + zone.maxFloors) / 2;
    final roomsPerFloor =
        (zone.minEncountersPerFloor + zone.maxEncountersPerFloor) / 2;
    final rooms = floors * roomsPerFloor;
    if (rooms <= 0) {
      return const RunShape(
          fights: 0, chests: 0, miniBossRooms: 0, bossRooms: 0);
    }
    final miniBossRooms =
        (assumeBosses || zone.miniBoss != null) ? floors - 1 : 0.0;
    final bossRooms = (assumeBosses || zone.boss != null) ? 1.0 : 0.0;
    // Everything but the first room and the boss rooms rolls.
    final rolled = rooms - 1 - miniBossRooms - bossRooms;
    return RunShape(
      fights: 1 +
          rolled *
              (1 -
                  chestChance -
                  shrineChance -
                  campfireChance -
                  merchantChance),
      chests: rolled * chestChance,
      shrines: rolled * shrineChance,
      campfires: rolled * campfireChance,
      merchants: rolled * merchantChance,
      miniBossRooms: miniBossRooms,
      bossRooms: bossRooms,
    );
  }
}
