import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/combat_events/combat_event.dart';
import 'package:questvale/combat_events/combat_event_repository.dart';
import 'package:questvale/combat_events/combat_log.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:sqflite/sqflite.dart';

/// The combat log (vault: Combat Feedback): this fight's events as plain
/// lines, newest first. A playtest tool; see combat_log.dart.
Future<void> showCombatLogSheet(BuildContext context) => showQvPickerSheetModal(
      context,
      title: 'Combat log',
      body: BlocProvider.value(
        value: context.read<CombatCubit>(),
        child: const _CombatLogBody(),
      ),
    );

class _CombatLogBody extends StatefulWidget {
  const _CombatLogBody();

  @override
  State<_CombatLogBody> createState() => _CombatLogBodyState();
}

class _CombatLogBodyState extends State<_CombatLogBody> {
  List<CombatEvent>? _events;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final characterId = context.read<PlayerCubit>().state.character?.id;
    if (characterId == null) return;
    final events = await CombatEventRepository(db: context.read<Database>())
        .eventsFor(characterId);
    if (mounted) setState(() => _events = events.reversed.toList());
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final events = _events;
    final characterId = context.read<PlayerCubit>().state.character?.id ?? '';
    final cubit = context.read<CombatCubit>();
    final skills = context.read<GameData>().skills;
    String skillName(String id) =>
        skills.firstWhereOrNull((s) => s.id == id)?.name ?? 'A skill';
    final time = DateFormat('MMM d, HH:mm');

    if (events == null) return const SizedBox(height: 120);
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
        child: Text('Nothing has happened in this fight yet.',
            style: QvType.body.copyWith(color: muted)),
      );
    }
    return QvFadingScrollable(
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.only(top: 4, bottom: 16),
        itemCount: events.length,
        itemBuilder: (context, index) {
          final e = events[index];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(time.format(e.at),
                    style: QvType.small.copyWith(color: muted, height: 1.1)),
                Text(
                    combatLogLine(e,
                        characterId: characterId,
                        nameOf: (id) =>
                            cubit.nameOf(id, characterId: characterId),
                        skillName: skillName),
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1.1)),
              ],
            ),
          );
        },
      ),
    );
  }
}
