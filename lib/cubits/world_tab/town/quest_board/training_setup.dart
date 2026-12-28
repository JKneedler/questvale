import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:sqflite/sqflite.dart';

/// Training Grounds' setup (vault: Account Page, "Training Grounds"): 1–3
/// slots (no fight holds more than 3 enemies, B11), each a dummy variant (the first is never empty). Saved as it changes, so the next visit
/// starts from the last setup; the fight is made from it.
class TrainingSetup extends StatefulWidget {
  static const maxSlots = 3;

  final QuestZone zone;

  const TrainingSetup({super.key, required this.zone});

  @override
  State<TrainingSetup> createState() => _TrainingSetupState();
}

class _TrainingSetupState extends State<TrainingSetup> {
  late final DevRepository _repository =
      DevRepository(db: context.read<Database>());
  List<String?> _slots = List.filled(TrainingSetup.maxSlots, null);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = (await _repository.getTrainingSetup())
        .where((id) => _data(id) != null)
        .take(TrainingSetup.maxSlots)
        .toList();
    final ids = saved.isEmpty ? [widget.zone.enemies.first.id] : saved;
    if (!mounted) return;
    setState(() => _slots = [
          for (var i = 0; i < TrainingSetup.maxSlots; i++)
            i < ids.length ? ids[i] : null,
        ]);
    await _save();
  }

  EnemyData? _data(String? id) =>
      widget.zone.enemies.firstWhereOrNull((e) => e.id == id);

  Future<void> _save() async {
    final ids = _slots.whereType<String>().toList();
    await _repository.setTrainingSetup(ids);
  }

  Future<void> _pick(int slot) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) => DevSheetShell(
        title: 'Slot ${slot + 1}',
        children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (slot > 0)
              DevChoiceChip(
                label: 'Empty',
                selected: _slots[slot] == null,
                onTap: () => Navigator.pop(context, ''),
              ),
            for (final enemy in widget.zone.enemies)
              DevChoiceChip(
                label: enemy.name,
                selected: _slots[slot] == enemy.id,
                onTap: () => Navigator.pop(context, enemy.id),
              ),
          ]),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _slots[slot] = chosen.isEmpty ? null : chosen;
      // Keep the filled slots together at the front.
      final ids = _slots.whereType<String>().toList();
      _slots = [
        for (var i = 0; i < TrainingSetup.maxSlots; i++)
          i < ids.length ? ids[i] : null,
      ];
    });
    await _save();
  }

  static String _describe(EnemyData enemy) {
    final parts = <String>[
      if (enemy.role != EnemyRole.normal)
        enemy.role.name[0].toUpperCase() + enemy.role.name.substring(1),
      if (enemy.armor > 0) '${enemy.armor} Armor',
      for (final entry in enemy.resists.entries)
        '${entry.key.name[0].toUpperCase()}${entry.key.name.substring(1)} '
            '${entry.value >= 1 ? 'immune' : entry.value < 0 ? 'weak' : '${(entry.value * 100).round()}%'}',
      enemy.attacks.isEmpty
          ? 'No attacks'
          : 'Hits ${enemy.attacks.first.damage} every '
              '${(enemy.attacks.first.cooldown * 60).round()} min',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final filled = _slots.whereType<String>().length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DevLabel('Dummies'),
        DevWell(children: [
          for (var i = 0; i < TrainingSetup.maxSlots; i++)
            if (i <= filled)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _pick(i),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Row(children: [
                      Expanded(
                        child: Builder(builder: (context) {
                          final enemy = _data(_slots[i]);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(enemy?.name ?? 'Add a dummy',
                                  style: QvType.body.copyWith(
                                      height: 1.1,
                                      color: enemy == null
                                          ? muted
                                          : colorScheme.onSurface)),
                              if (enemy != null)
                                Text(_describe(enemy),
                                    style: QvType.small
                                        .copyWith(color: muted, height: 1.1)),
                            ],
                          );
                        }),
                      ),
                      QvIcon(
                          _slots[i] == null
                              ? QvIcons.plus
                              : QvIcons.chevronRight,
                          color: muted,
                          size: 12),
                    ]),
                  ),
                ),
              ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
              'Dummies have 1,000,000 health and pay nothing. One fight; '
              'the setup is kept for next time.',
              style: QvType.small.copyWith(color: muted, height: 1.1)),
        ),
      ],
    );
  }
}
