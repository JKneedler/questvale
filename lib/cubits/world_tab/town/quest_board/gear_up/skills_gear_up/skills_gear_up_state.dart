import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/character.dart';

class SkillsGearUpState extends Equatable {
  final Character character;
  // Which skill's detail panel is currently open, if any — at most one at
  // a time, tapping the same skill again (or a different one) toggles it.
  final String? expandedSkillId;
  // Mastery Tokens (C13): banked ones, whether a quest is running (moving
  // is shut then) and the gold one move costs (1 Q of the current tier).
  final int bankedTokens;
  final bool inQuest;
  final int movePrice;

  const SkillsGearUpState({
    required this.character,
    this.expandedSkillId,
    this.bankedTokens = 0,
    this.inQuest = false,
    this.movePrice = 0,
  });

  SkillsGearUpState copyWith(
      {Character? character,
      int? bankedTokens,
      bool? inQuest,
      int? movePrice}) {
    return SkillsGearUpState(
      character: character ?? this.character,
      expandedSkillId: expandedSkillId,
      bankedTokens: bankedTokens ?? this.bankedTokens,
      inQuest: inQuest ?? this.inQuest,
      movePrice: movePrice ?? this.movePrice,
    );
  }

  // Character.copyWith's `?? this.field` pattern can't null a field back
  // out — same reasoning as SettingsCubit._unequipped — so toggling the
  // expanded skill back closed needs a dedicated constructor call rather
  // than copyWith.
  SkillsGearUpState withExpandedSkillId(String? id) {
    return SkillsGearUpState(
      character: character,
      expandedSkillId: id,
      bankedTokens: bankedTokens,
      inQuest: inQuest,
      movePrice: movePrice,
    );
  }

  @override
  List<Object?> get props =>
      [character, expandedSkillId, bankedTokens, inQuest, movePrice];
}
