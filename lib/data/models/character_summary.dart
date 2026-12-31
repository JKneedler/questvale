import 'package:equatable/equatable.dart';
import 'package:questvale/helpers/shared_enums.dart';

// What the character select page shows for one character, read without
// loading its gear or skills (CharacterRepository.getCharacterSummaries).
class CharacterSummary extends Equatable {
  final String id;
  final String name;
  final CharacterClass characterClass;
  final int level;
  final DateTime? lastPlayedAt;
  final bool inQuest;
  // A developer test character (QUES-33).
  final bool isTest;
  // Another device holds it (vault: Accounts and Data Ownership, "Two
  // devices"): this device keeps a copy it can't play until it takes the
  // character over.
  final bool heldElsewhere;

  const CharacterSummary({
    required this.id,
    required this.name,
    required this.characterClass,
    required this.level,
    this.lastPlayedAt,
    this.inQuest = false,
    this.isTest = false,
    this.heldElsewhere = false,
  });

  @override
  List<Object?> get props => [
        id,
        name,
        characterClass,
        level,
        lastPlayedAt,
        inQuest,
        isTest,
        heldElsewhere
      ];
}
