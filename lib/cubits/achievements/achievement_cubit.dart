import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/services/achievement_service.dart';
import 'package:sqflite/sqflite.dart';

class AchievementState extends Equatable {
  // An earned step not yet seen on the Achievements page: the Guild Hall
  // tile's "New" dot.
  final bool hasUnseen;
  final int bankedTokens;
  // The quest screen is up: earns wait until it settles (vault:
  // Achievements/Overview, "Nothing pops up mid-fight").
  final bool questHold;
  // Bumped each time the quest screen settles (the next room has arrived,
  // or the summary shows): the queue may show then, hold or not.
  final int settleSerial;

  const AchievementState({
    this.hasUnseen = false,
    this.bankedTokens = 0,
    this.questHold = false,
    this.settleSerial = 0,
  });

  AchievementState copyWith({
    bool? hasUnseen,
    int? bankedTokens,
    bool? questHold,
    int? settleSerial,
  }) =>
      AchievementState(
        hasUnseen: hasUnseen ?? this.hasUnseen,
        bankedTokens: bankedTokens ?? this.bankedTokens,
        questHold: questHold ?? this.questHold,
        settleSerial: settleSerial ?? this.settleSerial,
      );

  @override
  List<Object?> get props => [hasUnseen, bankedTokens, questHold, settleSerial];
}

// What to show now: the backfill's one summary, then each earn.
class AchievementAnnouncements {
  final AchievementBackfill? backfill;
  final List<AchievementEarn> earns;

  const AchievementAnnouncements({this.backfill, this.earns = const []});

  bool get isEmpty => backfill == null && earns.isEmpty;
}

// The app's view of the active character's achievements (C13), provided
// beside PlayerCubit. Awards happen in the services; this reads what they
// left: the "New" dot, the bank, and the queue of earns to announce.
class AchievementCubit extends Cubit<AchievementState> {
  final AchievementService service;

  AchievementCubit({required Database db, required GameData gameData})
      : service = AchievementService.forGame(db, gameData),
        super(const AchievementState());

  AchievementCubit.withService(this.service) : super(const AchievementState());

  Future<void> refresh(String characterId) async {
    final unseen = await service.hasUnseen(characterId);
    final tokens = await service.bankedTokens(characterId);
    if (!isClosed) {
      emit(state.copyWith(hasUnseen: unseen, bankedTokens: tokens));
    }
  }

  void setQuestHold(bool hold) {
    if (!isClosed && hold != state.questHold) {
      emit(state.copyWith(questHold: hold));
    }
  }

  void settle() {
    if (!isClosed) emit(state.copyWith(settleSerial: state.settleSerial + 1));
  }

  // Takes everything waiting to be shown and marks it shown.
  Future<AchievementAnnouncements> take(String characterId) async {
    final backfill = await service.pendingBackfill(characterId);
    if (backfill != null) await service.clearPendingBackfill(characterId);
    final earns = await service.pendingAnnouncements(characterId);
    if (earns.isNotEmpty) await service.markAnnounced(characterId);
    return AchievementAnnouncements(
        backfill: backfill == null || backfill.isEmpty ? null : backfill,
        earns: earns);
  }

  Future<void> markSeen(String characterId) async {
    await service.markSeen(characterId);
    await refresh(characterId);
  }
}
