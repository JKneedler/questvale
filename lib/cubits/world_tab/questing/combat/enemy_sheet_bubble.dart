import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/repositories/status_effect_repository.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:sqflite/sqflite.dart';

/// The enemy sheet from a fight: the same sheet as everywhere else, plus
/// how this particular enemy is doing right now.
Future<void> showCombatEnemySheet(
    BuildContext context, Enemy enemy, EnemyData enemyData) {
  return QvEnemyInfoModal.showModal(
    context,
    enemyData,
    liveStatus: BlocProvider.value(
      value: context.read<CombatCubit>(),
      child: _LiveEnemyStatus(enemyId: enemy.id, enemyData: enemyData),
    ),
  );
}

/// Health, next attack and active effects. Stays live while the sheet is
/// open, and closes the sheet if the enemy falls (a burn can finish it).
class _LiveEnemyStatus extends StatefulWidget {
  final String enemyId;
  final EnemyData enemyData;

  const _LiveEnemyStatus({required this.enemyId, required this.enemyData});

  @override
  State<_LiveEnemyStatus> createState() => _LiveEnemyStatusState();
}

class _LiveEnemyStatusState extends State<_LiveEnemyStatus> {
  // Display only: the battlefield behind the sheet keeps its own ticker,
  // which is what resolves an attack when it comes due.
  late final Timer _ticker;
  List<StatusEffectInstance> _effects = const [];
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _loadEffects();
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  Future<void> _loadEffects() async {
    final effects = await StatusEffectRepository(db: context.read<Database>())
        .getInstancesForOwner(widget.enemyId);
    if (mounted) setState(() => _effects = effects);
  }

  Enemy? _enemyIn(CombatState state) =>
      state.enemies.firstWhereOrNull((e) => e.id == widget.enemyId);

  void _onCombatChanged(BuildContext context, CombatState state) {
    final enemy = _enemyIn(state);
    final gone = enemy == null ||
        enemy.currentHealth <= 0 ||
        state.status == CombatStatus.complete;
    if (!gone) {
      _loadEffects();
    } else if (!_closing) {
      _closing = true;
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CombatCubit, CombatState>(
      listener: _onCombatChanged,
      builder: (context, state) {
        final enemy = _enemyIn(state);
        if (enemy == null) return const SizedBox.shrink();
        return _build(context, state, enemy);
      },
    );
  }

  Widget _build(BuildContext context, CombatState state, Enemy enemy) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final style = QvPixelStyleScope.of(context)!;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);

    final timer = state.attackTimerFor(enemy);
    final attack = timer == null
        ? null
        : widget.enemyData.attacks
            .firstWhereOrNull((a) => a.name == timer.payload);
    final left = timer?.nextTriggerAt.difference(DateTime.now());
    final remaining = left == null || left.isNegative ? Duration.zero : left;
    final soon = remaining.inMinutes < 10;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        QvBar(
          currentValue: enemy.currentHealth,
          maxValue: widget.enemyData.health,
          resource: QvBarResource.health,
          insetBackgroundType: QvInsetBackgroundType.surface,
          size: QvBarSize.mini,
          height: 22,
          child: Text(
            '${enemy.currentHealth} / ${widget.enemyData.health}',
            style: QvType.small.copyWith(
              color: Colors.white,
              height: 1,
              shadows: const [
                Shadow(color: Colors.black, offset: Offset(1, 1)),
                Shadow(color: Colors.black, offset: Offset(-1, 1)),
                Shadow(color: Colors.black, offset: Offset(1, -1)),
                Shadow(color: Colors.black, offset: Offset(-1, -1)),
              ],
            ),
          ),
        ),
        if (timer != null && attack != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child:
                Text('Next attack', style: QvType.body.copyWith(color: muted)),
          ),
          QvPixelBox(
            style: style.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(attack.name,
                      style:
                          QvType.body.copyWith(color: colorScheme.onSurface)),
                ),
                QvInfoChip(
                  raised: true,
                  icon: Symbols.swords_rounded,
                  label: '${attack.damage}',
                  color: attack.damageType.color,
                ),
                const SizedBox(width: 6),
                QvInfoChip(
                  raised: true,
                  icon: Symbols.timer_rounded,
                  label: DataFormatters.formatCountdown(remaining),
                  color: soon ? HEALTH_COLOR : null,
                ),
              ],
            ),
          ),
        ],
        if (_effects.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text('Active effects',
                style: QvType.body.copyWith(color: muted)),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final effect in _effects)
                QvInfoChip(
                  label: effect.stacks > 1
                      ? '${effect.effectType.label} x${effect.stacks}'
                      : effect.effectType.label,
                  color: effect.effectType.color,
                ),
            ],
          ),
        ],
      ],
    );
  }
}
