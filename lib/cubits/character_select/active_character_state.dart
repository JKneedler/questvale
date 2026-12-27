import 'package:equatable/equatable.dart';
import 'package:questvale/data/models/character_summary.dart';
import 'package:questvale/helpers/constants.dart';

enum ActiveCharacterStatus { loading, selecting, playing }

class ActiveCharacterState extends Equatable {
  final ActiveCharacterStatus status;
  // The character being played, and still the one shown in the select
  // page's theme while choosing another. Null before any exists.
  final String? characterId;
  final String? themeId;
  final List<CharacterSummary> characters;

  const ActiveCharacterState({
    this.status = ActiveCharacterStatus.loading,
    this.characterId,
    this.themeId,
    this.characters = const [],
  });

  // Test characters sit outside the 5, with their own cap (QUES-33).
  int get realCount => characters.where((c) => !c.isTest).length;
  int get testCount => characters.where((c) => c.isTest).length;
  bool get atCap => realCount >= maxCharacters;
  bool get atTestCap => testCount >= maxTestCharacters;

  bool get activeIsTest =>
      characters.any((c) => c.id == characterId && c.isTest);

  ActiveCharacterState copyWith({
    ActiveCharacterStatus? status,
    String? characterId,
    String? themeId,
    List<CharacterSummary>? characters,
  }) =>
      ActiveCharacterState(
        status: status ?? this.status,
        characterId: characterId ?? this.characterId,
        themeId: themeId ?? this.themeId,
        characters: characters ?? this.characters,
      );

  @override
  List<Object?> get props => [status, characterId, themeId, characters];
}
