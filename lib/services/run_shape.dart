import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/services/quest_service.dart';

/// The rooms an average full run of a zone holds, by kind (vault: Quests/
/// Overview, "Quest Structure Numbers"; Combat Formulas, "AP per Run").
/// The quest's first room is always a fight; every floor's last room is its
/// mini-boss, and the last floor's is the final boss; every other room rolls
/// a chest at [QuestService.chestChance], otherwise a fight.
class RunShape {
  final double fights;
  final double chests;
  final double miniBossRooms;
  final double bossRooms;

  const RunShape({
    required this.fights,
    required this.chests,
    required this.miniBossRooms,
    required this.bossRooms,
  });

  double get rooms => fights + chests + miniBossRooms + bossRooms;

  /// The run [zone] gives as its data stands: a boss room exists only once
  /// the zone has that boss. With [assumeBosses] every zone is taken to have
  /// both, as designed (vault: Zone Design, "Per-zone data"), which is what
  /// the reward budget plans for before a zone's bosses are written.
  factory RunShape.expected(QuestZone zone,
      {bool assumeBosses = false,
      double chestChance = QuestService.chestChance}) {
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
      fights: 1 + rolled * (1 - chestChance),
      chests: rolled * chestChance,
      miniBossRooms: miniBossRooms,
      bossRooms: bossRooms,
    );
  }
}
