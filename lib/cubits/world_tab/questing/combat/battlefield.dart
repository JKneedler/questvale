import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/cubits/world_tab/questing/combat/enemy_sheet.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_rewards.dart';
import 'package:questvale/cubits/world_tab/questing/quest_sheets.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/shared_enums.dart';

/// The battlefield: the player on the left, enemies down the
/// right, each with a nameplate that shows its health and its next attack
/// (how hard, what type, how soon) without having to tap it.
class Battlefield extends StatefulWidget {
  const Battlefield({super.key});

  @override
  State<Battlefield> createState() => _BattlefieldState();
}

class _BattlefieldState extends State<Battlefield> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Ticks the nameplate countdowns once a second. When one reaches zero,
    // reload through the cubit so the attack actually resolves.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final cubit = context.read<CombatCubit>();
      final now = DateTime.now();
      final due = cubit.state.attackTimers.values
          .any((t) => !t.nextTriggerAt.isAfter(now));
      if (due) {
        cubit.reload();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  // Choosing a target while a skill is open, otherwise the enemy's sheet.
  void _onEnemyTap(BuildContext context, CombatState state, int index,
      List<EnemyData> zoneEnemies) {
    final enemy = state.enemies[index];
    if (enemy.currentHealth <= 0) return;
    if (state.status == CombatStatus.targetingSkill) {
      context.read<CombatCubit>().targetEnemy(index);
    } else if (state.status == CombatStatus.idle) {
      showCombatEnemySheet(context, enemy,
          zoneEnemies.firstWhere((d) => d.id == enemy.enemyDataId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final combatState = context.watch<CombatCubit>().state;
    final zone = context.read<QuestEncounterCubit>().questZone;
    final dismissable = combatState.status == CombatStatus.confirmingFlee;

    return Stack(
      children: [
        Row(
          children: [
            Expanded(
              child: Center(
                child: GestureDetector(
                  // Only when nothing else is being chosen.
                  onTap: () {
                    if (combatState.status == CombatStatus.idle) {
                      showPlayerSheet(context);
                    }
                  },
                  child: const QuestPlayerSprite(),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 16, 12),
                child: LayoutBuilder(builder: (context, constraints) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minHeight: constraints.maxHeight),
                      child: Column(
                        // Grouped around the middle, level with the
                        // player, rather than spread over the full height.
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (int i = 0; i < combatState.enemies.length; i++)
                            Padding(
                              // The middle enemy steps forward a little.
                              padding: EdgeInsets.only(
                                  top: i == 0 ? 0 : 12,
                                  right:
                                      combatState.enemies.length == 3 && i == 1
                                          ? 28
                                          : 0),
                              child: _Enemy(
                                enemy: combatState.enemies[i],
                                enemyData: zone.enemies.firstWhere((d) =>
                                    d.id == combatState.enemies[i].enemyDataId),
                                attackTimer: combatState
                                    .attackTimerFor(combatState.enemies[i]),
                                nextAttackDamage: combatState.nextAttackDamage[
                                    combatState.enemies[i].id],
                                onTap: () => _onEnemyTap(
                                    context, combatState, i, zone.enemies),
                                isTargeted: combatState.status ==
                                        CombatStatus.targetingSkill &&
                                    (combatState.target.getEnemyIndex() == i ||
                                        (combatState.target ==
                                                SkillTarget.all &&
                                            combatState
                                                    .enemies[i].currentHealth >
                                                0)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
        // While the panel shows a detail view, any tap on the battlefield
        // dismisses it.
        if (dismissable)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => context.read<CombatCubit>().setIdle(),
            ),
          ),
      ],
    );
  }
}

class _Enemy extends StatelessWidget {
  final Enemy enemy;
  final EnemyData enemyData;
  final ScheduledTimer? attackTimer;
  final int? nextAttackDamage;
  final VoidCallback onTap;
  final bool isTargeted;

  const _Enemy({
    required this.enemy,
    required this.enemyData,
    required this.attackTimer,
    this.nextAttackDamage,
    required this.onTap,
    required this.isTargeted,
  });

  static const double _plateWidth = 116;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final defeated = enemy.currentHealth <= 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: _plateWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 22,
                  child: isTargeted
                      ? QvBlinking(
                          duration: const Duration(milliseconds: 500),
                          minOpacity: 0.5,
                          curve: Curves.bounceInOut,
                          isBlinking: true,
                          child: Stack(
                            children: [
                              // A hard shadow, so it shows on any scene.
                              Transform.translate(
                                offset: const Offset(1, 1),
                                child: const QvIcon(QvIcons.marker,
                                    size: 20, color: Colors.black),
                              ),
                              QvIcon(QvIcons.marker,
                                  size: 20, color: colorScheme.primary),
                            ],
                          ),
                        )
                      : null,
                ),
                Opacity(
                  opacity: defeated ? 0.3 : 1,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.rotationY(3.1415926535),
                    child: Image.asset(
                      'images/enemies/${enemyData.id.toLowerCase()}.png',
                      filterQuality: FilterQuality.none,
                      width: 64,
                      height: 64,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(width: 22),
              ],
            ),
            const SizedBox(height: 2),
            if (!defeated)
              _Nameplate(
                enemy: enemy,
                enemyData: enemyData,
                attackTimer: attackTimer,
                nextAttackDamage: nextAttackDamage,
                isTargeted: isTargeted,
              ),
          ],
        ),
      ),
    );
  }
}

/// Health bar with its number, then the next attack: a blade in the
/// attack's damage-type colour with the damage on the left, the time left
/// on the right (red when it's close).
class _Nameplate extends StatelessWidget {
  final Enemy enemy;
  final EnemyData enemyData;
  final ScheduledTimer? attackTimer;
  // The attack after damage reduction (step 0); falls back to its listed
  // damage when unknown.
  final int? nextAttackDamage;
  final bool isTargeted;

  const _Nameplate({
    required this.enemy,
    required this.enemyData,
    required this.attackTimer,
    this.nextAttackDamage,
    required this.isTargeted,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final depth = ((style.lip + style.shadow) * style.px).toDouble();

    final timer = attackTimer;
    final attack = timer == null
        ? null
        : enemyData.attacks.firstWhereOrNull((a) => a.name == timer.payload);
    Duration? remaining;
    if (timer != null) {
      final now = DateTime.now();
      remaining = timer.nextTriggerAt.isAfter(now)
          ? timer.nextTriggerAt.difference(now)
          : Duration.zero;
    }
    // A Frozen enemy's timer is halted (rate 0): show "Frozen", not a
    // ten-year countdown.
    final frozen = timer?.isPaused ?? false;
    final soon = !frozen && remaining != null && remaining.inMinutes < 10;
    final typeColor = attack?.damageType.color ?? muted;
    final timeColor = frozen
        ? StatusEffectType.freeze.color!
        : soon
            ? HEALTH_COLOR
            : muted;

    return QvPixelBox(
      style: style.withRadius(4),
      // The target's plate gets a Primary rim: the blinking marker alone
      // is easy to miss over the scene.
      colors: isTargeted
          ? QvPixelColors(
              main: theme.surfaceColors.main,
              light: theme.primaryColors.main,
              dark: theme.primaryColors.main)
          : theme.surfaceColors,
      compact: true,
      padding: EdgeInsets.fromLTRB(8, 7, 8, 7 + depth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                // The same rounded bar as the player's health, at a
                // smaller corner radius to suit its height.
                child: QvBar(
                  radius: 3,
                  currentValue: enemy.currentHealth,
                  maxValue: enemyData.health,
                  resource: QvBarResource.health,
                  insetBackgroundType: theme.isLight
                      ? QvInsetBackgroundType.surface
                      : QvInsetBackgroundType.surfaceContainer,
                  height: 12,
                  child: const SizedBox.shrink(),
                ),
              ),
              const SizedBox(width: 5),
              // As wide as this enemy's full health reads, so the bar
              // doesn't change length as the number loses a digit.
              Stack(
                alignment: Alignment.centerRight,
                children: [
                  Opacity(
                    opacity: 0,
                    child: Text('${enemyData.health}',
                        style: QvType.small.copyWith(height: 1)),
                  ),
                  Text('${enemy.currentHealth}',
                      style: QvType.small
                          .copyWith(color: colorScheme.onSurface, height: 1)),
                ],
              ),
            ],
          ),
          if (timer != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                QvIcon(GameIcons.swords, size: 12, color: typeColor),
                const SizedBox(width: 4),
                Text(
                    attack == null
                        ? '?'
                        : '${nextAttackDamage ?? attack.damage}',
                    style: QvType.small
                        .copyWith(color: colorScheme.onSurface, height: 1)),
                const Spacer(),
                QvIcon(GameIcons.timer, size: 12, color: timeColor),
                const SizedBox(width: 4),
                Text(
                    frozen
                        ? 'Frozen'
                        : DataFormatters.formatCountdown(remaining!),
                    style: QvType.small.copyWith(color: timeColor, height: 1)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
