import 'package:equatable/equatable.dart';

class NavState extends Equatable {
  final int tab;

  // Bumped by NavCubit.requestCombatRefresh() — a lightweight cross-tab
  // signal for "an admin action changed something CombatCubit's live state
  // won't otherwise notice" (e.g. Settings' Reset all skill cooldowns).
  // NavCubit is the one cubit both SettingsPage and QuestEncounterView
  // already sit under (see HomeView's MultiBlocProvider), so it doubles as
  // the signal channel rather than inventing a dedicated event bus — a live
  // CombatCubit (only provided while a combat encounter is actually in
  // progress — see QuestEncounterView's build) isn't reachable directly
  // from Settings since IndexedStack keeps every tab's Navigator in its own
  // sibling subtree. Just a counter (not a bool) so two requests in a row
  // without an intervening rebuild still both register as changes.
  final int combatRefreshRequestId;

  const NavState({
    required this.tab,
    this.combatRefreshRequestId = 0,
  });

  NavState copyWith({
    int? tab,
    int? combatRefreshRequestId,
  }) {
    return NavState(
      tab: tab ?? this.tab,
      combatRefreshRequestId:
          combatRefreshRequestId ?? this.combatRefreshRequestId,
    );
  }

  @override
  List<Object?> get props => [tab, combatRefreshRequestId];
}
