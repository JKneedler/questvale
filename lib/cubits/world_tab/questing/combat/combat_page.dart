import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/services/reaction_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/cubits/home/nav_cubit.dart';
import 'package:questvale/cubits/home/nav_state.dart';
import 'package:questvale/cubits/world_tab/questing/combat/battlefield.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/widgets/qv_damage_toast.dart';

// Reacts to the fight (finished, damage taken, refresh requests) around the
// battlefield. CombatCubit is provided by QuestEncounterView.
class CombatView extends StatelessWidget {
  const CombatView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CombatCubit, CombatState>(
        builder: (context, combatState) {
      return MultiBlocListener(
        listeners: [
          BlocListener<CombatCubit, CombatState>(
            listenWhen: (prev, next) =>
                prev.status != CombatStatus.complete &&
                next.status == CombatStatus.complete,
            listener: (context, combatState) async {
              if (combatState.status == CombatStatus.complete) {
                await context.read<QuestEncounterCubit>().completeEncounter();
              }
            },
          ),
          BlocListener<CombatCubit, CombatState>(
            listenWhen: (prev, next) =>
                prev.status != CombatStatus.defeated &&
                next.status == CombatStatus.defeated,
            listener: (context, combatState) =>
                context.read<QuestEncounterCubit>().onPlayerDefeated(),
          ),
          // Thermal Shock: say what the reactions banked (the pop itself is
          // on the enemy's nameplate).
          BlocListener<CombatCubit, CombatState>(
            listenWhen: (prev, next) =>
                next.lastReactions.isNotEmpty &&
                !identical(next.lastReactions, prev.lastReactions),
            listener: (context, combatState) => showMessageToast(
                context, reactionSummary(combatState.lastReactions)),
          ),
          BlocListener<CombatCubit, CombatState>(
            listenWhen: (prev, next) =>
                next.lastEnemyDamageTaken != null &&
                next.lastEnemyDamageTaken != prev.lastEnemyDamageTaken,
            listener: (context, combatState) =>
                showDamageToast(context, combatState.lastEnemyDamageTaken!),
          ),
          // See NavState.combatRefreshRequestId's doc comment — an admin
          // action elsewhere (Settings' Reset all skill cooldowns) can
          // change DB state this page's own CombatCubit has no other way
          // to learn about while it sits mounted-but-backgrounded under
          // HomeView's IndexedStack.
          BlocListener<NavCubit, NavState>(
            listenWhen: (prev, next) =>
                next.combatRefreshRequestId != prev.combatRefreshRequestId,
            listener: (context, navState) =>
                context.read<CombatCubit>().reload(),
          ),
        ],
        child: const Battlefield(),
      );
    });
  }
}
