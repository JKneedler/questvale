import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/repositories/combat_marker_repository.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/repositories/status_effect_repository.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:questvale/widgets/qv_effect_chips.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';
import 'package:questvale/helpers/combat_effect_info.dart';
import 'package:sqflite/sqflite.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';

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
  List<CombatMarker> _markers = const [];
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
    final db = context.read<Database>();
    final effects = await StatusEffectRepository(db: db)
        .getInstancesForOwner(widget.enemyId);
    final markers =
        await CombatMarkerRepository(db: db).getMarkersForOwner(widget.enemyId);
    if (mounted) {
      setState(() {
        _effects = effects;
        _markers = markers;
      });
    }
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
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);

    final timer = state.attackTimerFor(enemy);
    final attack = timer == null
        ? null
        : widget.enemyData.attacks
            .firstWhereOrNull((a) => a.name == timer.payload);
    final left = timer?.nextTriggerAt.difference(Clock.now());
    final remaining = left == null || left.isNegative ? Duration.zero : left;
    // A Frozen enemy's timer is halted (rate 0): no countdown to show.
    final frozen = timer?.isPaused ?? false;
    final soon = !frozen && remaining.inMinutes < 10;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        QvShieldedHealthBar(
          currentHealth: enemy.currentHealth,
          maxHealth: widget.enemyData.health,
          shield: shieldIn(_effects),
          insetBackgroundType: QvInsetBackgroundType.surface,
          height: 22,
          child: Text(
            healthWithShield(
                '${enemy.currentHealth} / ${widget.enemyData.health}',
                shieldIn(_effects)),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(attack.name,
                          style: QvType.body
                              .copyWith(color: colorScheme.onSurface)),
                      if (attack.isUltimate)
                        Text('Ultimate',
                            style: QvType.small
                                .copyWith(color: HEALTH_COLOR, height: 1.1)),
                      // What it does besides the hit (C6).
                      for (final effect in attack.effects)
                        Text(effect.summary,
                            style: QvType.small
                                .copyWith(color: muted, height: 1.1)),
                    ],
                  ),
                ),
                QvInfoChip(
                  raised: true,
                  icon: GameIcons.swords,
                  label: '${state.nextAttackDamage[enemy.id] ?? attack.damage}',
                  color: attack.damageType.color,
                ),
                const SizedBox(width: 6),
                QvInfoChip(
                  raised: true,
                  icon: GameIcons.timer,
                  label: frozen
                      ? 'Frozen'
                      : DataFormatters.formatCountdown(remaining),
                  color: frozen
                      ? StatusEffectType.freeze.color
                      : soon
                          ? HEALTH_COLOR
                          : null,
                ),
              ],
            ),
          ),
        ],
        if (_effects.isNotEmpty || _markers.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text('Active effects',
                style: QvType.body.copyWith(color: muted)),
          ),
          // Tap a chip to read what it does (vault: Combat Feedback).
          QvEffectChips(
            items: [
              for (final effect in _effects)
                EffectChipItem(
                  label: effectChipLabel(effect),
                  color: statusSwatchColor(effect.effectType),
                  glow: effect.isCharged,
                  dim: effect.effectType.chargeable && !effect.isCharged,
                  title: effect.effectType.label,
                  description: statusDescription(effect.effectType),
                ),
              for (final marker in _markers)
                if (markerSwatchColor(marker.markerType) != null)
                  EffectChipItem(
                    label: markerChipLabel(marker),
                    color: markerSwatchColor(marker.markerType),
                    glow: marker.markerType.isChargeLike,
                    title: marker.markerType.label,
                    description: markerDescription(marker.markerType),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

// A status chip's text: stacks for a DoT ("Poison x4"), the size for a
// Weakness ("Fire Weakness −25", "Sunder −40%"), else just the name.
String effectChipLabel(StatusEffectInstance effect) {
  final type = effect.effectType;
  final amount = (effect.magnitude * 100).round();
  if (type == StatusEffectType.weaknessPhysical) {
    return '${type.label} −$amount%';
  }
  if (type.isWeakness) return '${type.label} −$amount';
  if (effect.stacks > 1) return '${type.label} x${effect.stacks}';
  return type.label;
}

// A marker chip's text: "Open x2", "Dormant Toxin x5", "Goaded −25%",
// "Marked +10%", else the name.
String markerChipLabel(CombatMarker marker) {
  final type = marker.markerType;
  if (type == CombatMarkerType.goaded) {
    return '${type.label} −${marker.stacks}%';
  }
  if (type == CombatMarkerType.deadline) {
    return '${type.label} +${marker.stacks}% Rage';
  }
  if (type == CombatMarkerType.rallied) {
    return '${type.label}: Rage ×2, Opening ×2';
  }
  if (type == CombatMarkerType.dormantToxin) {
    final stacks = DormantToxin.ripened(marker, Clock.now());
    return '${type.label}: $stacks Poison when hit';
  }
  if (type == CombatMarkerType.turncoat) {
    return '${type.label}: next attack turns';
  }
  if (type == CombatMarkerType.deathMark) {
    return '${type.label}: next ambush hits as a Death Mark';
  }
  if (type == CombatMarkerType.enraged) {
    return '${type.label} +${marker.refId ?? 0}%, ${marker.stacks} '
        '${marker.stacks == 1 ? 'attack' : 'attacks'}';
  }
  if (type == CombatMarkerType.neurotoxin) {
    return '${type.label}: next attack −${marker.stacks}%';
  }
  if (type == CombatMarkerType.festering) {
    return '${type.label}: Poison weakens attacks ×2';
  }
  if (type == CombatMarkerType.deadfall) {
    return '${type.label}: next ambush costs 40';
  }
  // Rigged shows its trick ("Rigged: Tripwire").
  if (type == CombatMarkerType.rigged) {
    final trick = RogueTrick.fromStacks(marker.stacks);
    return trick == null ? type.label : '${type.label}: ${trick.label}';
  }
  if (type == CombatMarkerType.stoneSkin) {
    return '${type.label}: Armor ${marker.refId ?? 0}';
  }
  if (type == CombatMarkerType.challengerMark) {
    return '${type.label} +${marker.stacks}%';
  }
  return marker.stacks > 1 ? '${type.label} x${marker.stacks}' : type.label;
}
