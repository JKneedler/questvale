import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:questvale/cubits/world_tab/questing/combat/floating_numbers.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/cubits/world_tab/questing/combat/enemy_sheet.dart';
import 'package:questvale/cubits/world_tab/questing/quest_encounter/quest_encounter_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/quest_rewards.dart';
import 'package:questvale/cubits/world_tab/questing/scene/scene_art.dart';
import 'package:questvale/cubits/world_tab/questing/quest_sheets.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/scheduled_timer.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:questvale/data/providers/game_data_models/enemy_break.dart';
import 'package:questvale/data/providers/game_data_models/enemy_data.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/combat_effect_info.dart';
import 'package:questvale/combat_events/combat_log.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_log_sheet.dart';
import 'package:questvale/cubits/world_tab/questing/combat/away_recap_sheet.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:questvale/widgets/qv_shield_bar.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/services/zone_modifiers.dart';
import 'package:questvale/cubits/world_tab/questing/combat/player_effects.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/data/skills/dormant_toxin.dart';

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
  // Where floating numbers rise from: the scene, the player's sprite and
  // each enemy's sprite (by Enemy.id).
  final _sceneKey = GlobalKey();
  final _playerKey = GlobalKey();
  final Map<String, GlobalKey> _enemyKeys = {};
  final _numbersKey = GlobalKey<FloatingNumbersLayerState>();

  GlobalKey _enemyKey(String id) => _enemyKeys.putIfAbsent(id, GlobalKey.new);

  // The top centre of [anchor]'s sprite in the scene's coordinates.
  Offset? _anchorFor(String anchor) {
    final key = anchor == playerAnchor ? _playerKey : _enemyKeys[anchor];
    final box = key?.currentContext?.findRenderObject() as RenderBox?;
    final scene = _sceneKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || scene == null || !box.attached) return null;
    return scene.globalToLocal(
        box.localToGlobal(Offset(box.size.width / 2, box.size.height * 0.2)));
  }

  // Plays what just happened as floating numbers, only while the fight is
  // on screen (a backgrounded tab leaves them unseen for the recap).
  void _playLive(BuildContext context, CombatState state) {
    if (!TickerMode.valuesOf(context).enabled) return;
    final characterId = context.read<PlayerCubit>().state.character?.id;
    if (characterId == null) return;
    final numbers = [
      for (final event in state.liveEvents)
        floatingNumberFor(event, characterId)
    ].whereType<FloatingNumber>().toList();
    _numbersKey.currentState?.play(numbers);
    context.read<CombatCubit>().markEventsSeen(state.liveEvents);
  }

  // Opens the "While you were away" sheet for what happened off screen,
  // only while the fight is on screen; it's marked seen when it closes.
  Future<void> _showAway(BuildContext context, CombatState state) async {
    final recap = state.awayRecap;
    if (recap == null || !TickerMode.valuesOf(context).enabled) return;
    final cubit = context.read<CombatCubit>();
    cubit.recapOpened(recap);
    await showAwayRecapSheet(context, recap, onSeeLog: _seeLog(context));
    await cubit.recapClosed(recap);
  }

  // "See full log" while the combat log is shown (developer mode).
  VoidCallback? _seeLog(BuildContext context) =>
      combatLogVisible(developerMode: context.read<DeveloperModeCubit>().state)
          ? () => showCombatLogSheet(context)
          : null;

  // Whether the fight was on screen at the last tick: coming back to the
  // tab reloads, so what happened meanwhile opens as a recap.
  bool _wasVisible = true;

  @override
  void initState() {
    super.initState();
    // Ticks the nameplate countdowns once a second. When one reaches zero,
    // reload through the cubit so the attack actually resolves.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final cubit = context.read<CombatCubit>();
      final visible = TickerMode.valuesOf(context).enabled;
      final cameBack = visible && !_wasVisible;
      _wasVisible = visible;
      if (cameBack) {
        cubit.reload();
        return;
      }
      final now = Clock.now();
      final statusDue = cubit.state.nextStatusDue;
      final due = cubit.state.attackTimers.values
              .any((t) => !t.nextTriggerAt.isAfter(now)) ||
          (statusDue != null && !statusDue.isAfter(now));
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

  // Master of Tricks: aiming a trick, tap yourself; otherwise, when
  // nothing else is being chosen, the player sheet.
  void _onPlayerTap(BuildContext context, CombatState combatState) {
    if (combatState.canAimAtSelf) {
      context.read<CombatCubit>().targetSelf();
    } else if (combatState.status == CombatStatus.idle) {
      showPlayerSheet(context,
          onYou: BlocProvider.value(
              value: context.read<CombatCubit>(),
              child: const PlayerEffectsSection()));
    }
  }

  // Each living enemy's slot, kept between builds so a summon or a death
  // moves as few enemies as possible.
  Map<String, BattleSlot> _slots = const {};
  // The last slot each enemy stood in: a fallen enemy fades out there.
  final Map<String, BattleSlot> _lastSlots = {};

  // How long an enemy takes to walk to a new slot.
  static const _move = Duration(milliseconds: 450);

  // Arrivals (vault: Animations and Transitions, "Arriving in a room").
  // The fight's first enemies walk in one after another when the room was
  // just made, not when the app reopens on an old fight; anyone who turns
  // up later (a summon) walks in at once. Each id's place in line, or
  // null for one already standing there.
  final Map<String, int?> _arrivalOrder = {};
  bool _firstEnemiesSeen = false;

  bool get _roomIsFresh {
    final encounter = context.read<QuestEncounterCubit>().state.encounter;
    return encounter != null &&
        SceneArrival.isFresh(encounter.createdAt, Clock.now());
  }

  void _noteArrivals(List<Enemy> living) {
    if (living.isEmpty) return;
    if (!_firstEnemiesSeen) {
      _firstEnemiesSeen = true;
      final fresh = _roomIsFresh;
      for (int i = 0; i < living.length; i++) {
        _arrivalOrder[living[i].id] = fresh ? i : null;
      }
      return;
    }
    for (final e in living) {
      _arrivalOrder.putIfAbsent(e.id, () => 0);
    }
  }

  // The nameplate's width, and how far above the sprite's box it sits.
  static const double _plateWidth = 112;
  static const double _plateGap = 2;

  // The enemies, placed by slot (vault: Bubble Style, "Battlefield
  // layout"): sprites from the back of the field to the front, then every
  // living enemy's nameplate over its head, above all sprites.
  List<Widget> _enemyLayers(BuildContext context, SceneGeometry g,
      CombatState state, QuestZone zone) {
    final enemies = state.enemies;
    _noteArrivals([
      for (final e in enemies)
        if (e.currentHealth > 0) e
    ]);
    _slots = assignSlots([
      for (final e in enemies)
        if (e.currentHealth > 0)
          SlotEnemy(e.id, isBoss: zone.dataFor(e)?.role.isBoss ?? false),
    ], _slots);
    _lastSlots.addAll(_slots);

    final placed = <_PlacedEnemy>[];
    for (int i = 0; i < enemies.length; i++) {
      final enemy = enemies[i];
      final data = zone.dataFor(enemy);
      final slot = _slots[enemy.id] ?? _lastSlots[enemy.id];
      if (data == null || slot == null) continue;
      placed.add(_PlacedEnemy(
          i, enemy, data, g.slotBox(slot, SpriteSize.forRole(data.role))));
    }
    placed.sort((a, b) => a.box.bottom.compareTo(b.box.bottom));

    bool targeted(int i) =>
        state.status == CombatStatus.targetingSkill &&
        (state.target.getEnemyIndex() == i ||
            (state.target == SkillTarget.all &&
                state.enemies[i].currentHealth > 0));

    final width = g.scene.width;
    return [
      for (final p in placed)
        AnimatedPositioned(
          key: ValueKey('sprite-${p.enemy.id}'),
          duration: _move,
          curve: Curves.easeInOut,
          left: p.box.left,
          top: p.box.top,
          width: p.box.width,
          height: p.box.height,
          child: SceneArrivalIn(
            enabled: _arrivalOrder[p.enemy.id] != null,
            delay: SceneArrival.delayFor(_arrivalOrder[p.enemy.id] ?? 0),
            distance: width - p.box.left,
            child: p.enemy.currentHealth <= 0
                // A fallen enemy fades out where it stood.
                ? IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0.3, end: 0),
                      duration: const Duration(milliseconds: 900),
                      builder: (context, opacity, child) =>
                          Opacity(opacity: opacity, child: child),
                      child: _EnemySprite(
                          spriteKey: _enemyKey(p.enemy.id),
                          enemyData: p.data,
                          breaks: breaksFired(
                              state.enemyMarkers[p.enemy.id] ?? const []),
                          isTargeted: false),
                    ),
                  )
                : GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _onEnemyTap(context, state, p.index, zone),
                    child: _EnemySprite(
                      spriteKey: _enemyKey(p.enemy.id),
                      enemyData: p.data,
                      breaks: breaksFired(
                          state.enemyMarkers[p.enemy.id] ?? const []),
                      isTargeted: targeted(p.index),
                      shockSerial: state.shockSerials[p.enemy.id],
                    ),
                  ),
          ),
        ),
      for (final p in placed)
        if (p.enemy.currentHealth > 0)
          AnimatedPositioned(
            key: ValueKey('plate-${p.enemy.id}'),
            duration: _move,
            curve: Curves.easeInOut,
            left: (p.box.center.dx - _plateWidth / 2)
                .clamp(4.0, width - 4 - _plateWidth)
                .toDouble(),
            bottom: g.scene.height - p.box.top + _plateGap,
            width: _plateWidth,
            child: SceneArrivalIn(
              enabled: _arrivalOrder[p.enemy.id] != null,
              fadeOnly: true,
              delay: SceneArrival.labelDelayFor(_arrivalOrder[p.enemy.id] ?? 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _onEnemyTap(context, state, p.index, zone),
                child: _Nameplate(
                  enemy: p.enemy,
                  enemyData: p.data,
                  attackTimer: state.attackTimerFor(p.enemy),
                  nextAttackDamage: state.nextAttackDamage[p.enemy.id],
                  resourcePreview: state.nextAttackResource[p.enemy.id],
                  isTargeted: targeted(p.index),
                  statuses: state.enemyStatuses[p.enemy.id] ?? const [],
                  markers: state.enemyMarkers[p.enemy.id] ?? const [],
                ),
              ),
            ),
          ),
    ];
  }

  // Choosing a target while a skill is open, otherwise the enemy's sheet.
  void _onEnemyTap(
      BuildContext context, CombatState state, int index, QuestZone zone) {
    final enemy = state.enemies[index];
    if (enemy.currentHealth <= 0) return;
    if (state.status == CombatStatus.targetingSkill) {
      context.read<CombatCubit>().targetEnemy(index);
    } else if (state.status == CombatStatus.idle) {
      final data = zone.dataFor(enemy);
      if (data != null) showCombatEnemySheet(context, enemy, data);
    }
  }

  @override
  Widget build(BuildContext context) {
    final combatState = context.watch<CombatCubit>().state;
    final zone = context.read<QuestEncounterCubit>().questZone;
    final dismissable = combatState.status == CombatStatus.confirmingFlee;

    return MultiBlocListener(
      listeners: [
        BlocListener<CombatCubit, CombatState>(
          listenWhen: (prev, next) =>
              next.liveEvents.isNotEmpty &&
              !identical(next.liveEvents, prev.liveEvents),
          listener: _playLive,
        ),
        BlocListener<CombatCubit, CombatState>(
          listenWhen: (prev, next) =>
              next.awayRecap != null &&
              !identical(next.awayRecap, prev.awayRecap),
          listener: _showAway,
        ),
      ],
      child: Stack(
        key: _sceneKey,
        children: [
          Positioned.fill(
            child: LayoutBuilder(builder: (context, constraints) {
              final g = SceneGeometry(
                  constraints.biggest, MediaQuery.of(context).devicePixelRatio);
              final playerBox = g.playerBox;
              final hasStatuses =
                  _shownStatuses(combatState.playerStatuses).isNotEmpty ||
                      combatState.playerMarkers.isNotEmpty;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fromRect(
                    rect: playerBox,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // Only when nothing else is being chosen.
                      onTap: () => _onPlayerTap(context, combatState),
                      child: KeyedSubtree(
                          key: _playerKey, child: const QuestPlayerSprite()),
                    ),
                  ),
                  // Under the player's feet: the aim chip and their
                  // statuses.
                  if (combatState.canAimAtSelf || hasStatuses)
                    Positioned(
                      top: g.groundY + SceneStage.belowGap,
                      left: playerBox.center.dx - 70,
                      width: 140,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _onPlayerTap(context, combatState),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (combatState.canAimAtSelf) ...[
                              _AimAtSelfChip(
                                  aimed:
                                      combatState.target == SkillTarget.self),
                              const SizedBox(height: 4),
                            ],
                            if (hasStatuses)
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 120),
                                child: _StatusRow(
                                  statuses: _shownStatuses(
                                      combatState.playerStatuses),
                                  markers: combatState.playerMarkers,
                                  center: true,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ..._enemyLayers(context, g, combatState, zone),
                ],
              );
            }),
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
          // Reopens the last "While you were away" recap until the fight
          // ends.
          if (combatState.lastRecap != null &&
              combatState.status != CombatStatus.complete)
            Positioned(
              top: 4,
              left: 0,
              right: 0,
              child: Center(
                child: QvButton(
                  height: 44,
                  buttonColor: ButtonColor.surface,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onTap: () => showAwayRecapSheet(
                      context, combatState.lastRecap!,
                      onSeeLog: _seeLog(context)),
                  child: Center(
                    child: Text('While away',
                        style: QvType.body.copyWith(
                            color: Theme.of(context).colorScheme.onSurface,
                            height: 1)),
                  ),
                ),
              ),
            ),
          // The zone's modifier, on every room (B11): tap for its rule.
          if (zone.modifier != null &&
              combatState.status != CombatStatus.complete)
            Positioned(
              bottom: 8,
              left: 12,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    showMessageToast(context, zone.modifier!.description),
                child: Builder(builder: (context) {
                  // The Tide (Shattered Coast): which tide, and when it
                  // turns.
                  final tide = zone.modifier!.id == ZoneModifiers.tide
                      ? ZoneModifiers.tideOf(
                          combatState.zoneClocks, Clock.now())
                      : null;
                  if (tide != null) {
                    return _ModifierChip(
                        name: tide.high ? 'High tide' : 'Low tide',
                        next: tide.turnsAt);
                  }
                  // The Snowstorm (Frostbound): blowing, or when it's next.
                  final storm = zone.modifier!.id == ZoneModifiers.snowstorm
                      ? ZoneModifiers.stormOf(
                          combatState.zoneClocks, Clock.now())
                      : null;
                  if (storm != null) {
                    return _ModifierChip(
                        name: storm.blowing ? 'Snowstorm' : 'Next snowstorm',
                        next: storm.changesAt);
                  }
                  // The Abyssal pull (Heart of the Abyss): the open window
                  // after a pull, or the next pull.
                  final abyss = zone.modifier!.id == ZoneModifiers.abyssalPull
                      ? ZoneModifiers.abyssOf(
                          combatState.zoneClocks, Clock.now())
                      : null;
                  if (abyss != null) {
                    final open = abyss.open(Clock.now());
                    return _ModifierChip(
                        name: open ? 'Abyss open' : 'Next pull',
                        next: open ? abyss.windowEnds : abyss.nextPull);
                  }
                  return _ModifierChip(
                      name: zone.modifier!.name,
                      // Rockfall's clock (Cragspire).
                      next: zone.modifier!.id == ZoneModifiers.rockfall
                          ? ZoneModifiers.nextRockfall(combatState.zoneClocks)
                          : null);
                }),
              ),
            ),
          // The combat log, a playtest tool (developer mode; see
          // combat_log.dart).
          if (combatLogVisible(
                  developerMode: context.watch<DeveloperModeCubit>().state) &&
              combatState.status != CombatStatus.complete)
            Positioned(
              top: 4,
              left: 12,
              child: QvButton(
                width: 52,
                height: 44,
                buttonColor: ButtonColor.surface,
                padding: EdgeInsets.zero,
                onTap: () => showCombatLogSheet(context),
                child: Center(
                  child: Text('Log',
                      style: QvType.body.copyWith(
                          color: Theme.of(context).colorScheme.onSurface,
                          height: 1)),
                ),
              ),
            ),
          // Floating numbers sit above everything in the scene.
          Positioned.fill(
            child:
                FloatingNumbersLayer(key: _numbersKey, anchorFor: _anchorFor),
          ),
        ],
      ),
    );
  }
}

class _PlacedEnemy {
  // Its index in CombatState.enemies (what SkillTarget.enemy1–3 count).
  final int index;
  final Enemy enemy;
  final EnemyData data;
  final Rect box;

  const _PlacedEnemy(this.index, this.enemy, this.data, this.box);
}

/// An enemy's sprite in its size class's box, facing the player, with the
/// target marker in front of it and "Shock!" over its head.
class _EnemySprite extends StatelessWidget {
  // On the sprite, so floating numbers can find it.
  final Key? spriteKey;
  final EnemyData enemyData;
  // Its breaks so far, for bosses that change look (QUES-15).
  final int breaks;
  final bool isTargeted;
  final int? shockSerial;

  const _EnemySprite({
    this.spriteKey,
    required this.enemyData,
    this.breaks = 0,
    required this.isTargeted,
    this.shockSerial,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        KeyedSubtree(
          key: spriteKey,
          child: SceneSprite(
            asset: enemySpriteAssets(enemyData.id, breaks: breaks).first,
            fallbacks: enemySpriteAssets(enemyData.id, breaks: breaks)
                .skip(1)
                .toList(),
            size: SpriteSize.forRole(enemyData.role),
            flip: true,
          ),
        ),
        if (isTargeted)
          Positioned(
            left: -20,
            top: 0,
            bottom: 0,
            child: Center(
              child: QvBlinking(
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
              ),
            ),
          ),
        if (shockSerial != null)
          Positioned(
            top: -6,
            child: _ShockPop(key: ValueKey(shockSerial)),
          ),
      ],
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
  // What the hit would give the Warrior ("+N Rage"); null for other
  // classes.
  final int? resourcePreview;
  final bool isTargeted;
  final List<StatusEffectInstance> statuses;
  final List<CombatMarker> markers;

  const _Nameplate({
    required this.enemy,
    required this.enemyData,
    required this.attackTimer,
    this.nextAttackDamage,
    this.resourcePreview,
    required this.isTargeted,
    this.statuses = const [],
    this.markers = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final resourceIsShadow =
        context.watch<PlayerCubit>().state.character?.characterClass ==
            CharacterClass.rogue;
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
      final now = Clock.now();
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
      padding: EdgeInsets.fromLTRB(7, 6, 7, 6 + depth),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // An Elite, mini-boss or boss says so above its bar.
          if (enemyData.role.label != null) ...[
            Text(enemyData.role.label!,
                style: QvType.small
                    .copyWith(color: colorScheme.primary, height: 1)),
            const SizedBox(height: 5),
          ],
          Row(
            children: [
              Expanded(
                // The same rounded bar as the player's health, at a
                // smaller corner radius to suit its height.
                child: QvShieldedHealthBar(
                  radius: 3,
                  currentHealth: enemy.currentHealth,
                  maxHealth: enemyData.health,
                  shield: shieldIn(statuses),
                  insetBackgroundType: theme.isLight
                      ? QvInsetBackgroundType.surface
                      : QvInsetBackgroundType.surfaceContainer,
                  height: 12,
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
                  Text(
                      healthWithShield(
                          '${enemy.currentHealth}', shieldIn(statuses)),
                      style: QvType.small
                          .copyWith(color: colorScheme.onSurface, height: 1)),
                ],
              ),
            ],
          ),
          if (_shownStatuses(statuses).isNotEmpty ||
              _shownMarkers(markers).isNotEmpty) ...[
            const SizedBox(height: 6),
            _StatusRow(
                statuses: _shownStatuses(statuses),
                markers: _shownMarkers(markers)),
          ],
          // A boss's next break, shown in advance (B11).
          if (nextBreak(enemyData, markers) != null) ...[
            const SizedBox(height: 6),
            Text(
                'At ${nextBreak(enemyData, markers)!.atLabel}: '
                '${nextBreak(enemyData, markers)!.name}',
                style: QvType.small.copyWith(color: muted, height: 1)),
          ],
          if (timer != null) ...[
            const SizedBox(height: 6),
            // A boss's Ultimate is telegraphed (vault: Combat Overview).
            if (attack != null && attack.isUltimate) ...[
              Text('Ultimate: ${attack.name}',
                  style: QvType.small.copyWith(color: HEALTH_COLOR, height: 1)),
              const SizedBox(height: 5),
            ],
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
                if (resourcePreview != null) ...[
                  const SizedBox(width: 6),
                  // Rage (a flame) or Shadow (a mint swatch: a sprung
                  // trick's refill).
                  if (resourceIsShadow)
                    Container(width: 8, height: 8, color: SHADOW_COLOR)
                  else
                    QvIcon(GameIcons.flame, size: 12, color: RAGE_COLOR),
                  const SizedBox(width: 2),
                  Text('+$resourcePreview',
                      style: QvType.small
                          .copyWith(color: colorScheme.onSurface, height: 1)),
                ],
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

// How many breaks an enemy has fired, from its breaksFired marker.
int breaksFired(List<CombatMarker> markers) =>
    markers
        .firstWhereOrNull((m) => m.markerType == CombatMarkerType.breaksFired)
        ?.stacks ??
    0;

// The break [enemyData] fires next, from its breaksFired marker; null when
// it has none left.
EnemyBreak? nextBreak(EnemyData enemyData, List<CombatMarker> markers) {
  final fired = breaksFired(markers);
  return fired < enemyData.breaks.length ? enemyData.breaks[fired] : null;
}

// The statuses a swatch row shows: all but a Shield, which is drawn on the
// health bar.
List<StatusEffectInstance> _shownStatuses(List<StatusEffectInstance> all) =>
    all.where((e) => e.effectType != StatusEffectType.shield).toList();

// The markers a nameplate shows: Open (the Warrior can spend it),
// Staggered (it can't be pushed back again), Goaded and Marked (its next
// hit is weakened / gives Challenger's Mark). The enemy sheet lists all.
List<CombatMarker> _shownMarkers(List<CombatMarker> all) =>
    all.where((m) => markerSwatchColor(m.markerType) != null).toList();

/// A compact row of swatches, one per status or marker, with no labels
/// (vault: Combat Feedback, "Statuses"; the sheets name them). A stacking
/// status shows its count beside its square. A **charged** status (one a
/// reaction can still use; vault: Status Effects, charged / spent) has a
/// bright swatch with a light ring; a **spent** one is dimmed.
class _StatusRow extends StatelessWidget {
  final List<StatusEffectInstance> statuses;
  final List<CombatMarker> markers;
  final bool center;

  const _StatusRow(
      {required this.statuses, this.markers = const [], this.center = false});

  // The count beside a swatch: stacks of a stacking status or marker.
  static int? _count(StatusEffectInstance effect) {
    switch (effect.effectType) {
      case StatusEffectType.burn:
      case StatusEffectType.poison:
      case StatusEffectType.frenzy:
      case StatusEffectType.momentum:
        return effect.stacks > 1 ? effect.stacks : null;
      default:
        return null;
    }
  }

  static int? _markerCount(CombatMarker marker) {
    switch (marker.markerType) {
      case CombatMarkerType.open:
        return marker.stacks > 1 ? marker.stacks : null;
      case CombatMarkerType.dormantToxin:
        return DormantToxin.ripened(marker, Clock.now());
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final effect in statuses)
          _entry(
            context,
            color: statusSwatchColor(effect.effectType),
            charged: effect.isCharged,
            dimmed: effect.effectType.chargeable && !effect.isCharged,
            count: _count(effect),
          ),
        for (final marker in markers)
          if (markerSwatchColor(marker.markerType) != null)
            _entry(
              context,
              color: markerSwatchColor(marker.markerType)!,
              charged: marker.markerType.isChargeLike,
              count: _markerCount(marker),
            ),
      ],
    );
  }

  Widget _entry(BuildContext context,
      {required Color color,
      required bool charged,
      bool dimmed = false,
      int? count}) {
    final colorScheme = Theme.of(context).colorScheme;
    const style = QvPixelStyle.standard;
    return Opacity(
      opacity: dimmed ? 0.45 : 1,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 10,
            height: 10,
            child: QvPixelBox(
              style: style.withRadius(2),
              compact: true,
              colors: QvInfoChip.glowColors(color),
              padding: EdgeInsets.zero,
              child: charged
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.85),
                            width: 1),
                      ),
                    )
                  : const SizedBox.expand(),
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 2),
            Text('$count',
                style: QvType.small
                    .copyWith(color: colorScheme.onSurface, height: 1)),
          ],
        ],
      ),
    );
  }
}

/// Master of Tricks: while a single-target trick is being aimed, a chip
/// under the player says it can go on them ("Tap to rig yourself"), and
/// turns Primary once they're the target.
class _AimAtSelfChip extends StatelessWidget {
  final bool aimed;

  const _AimAtSelfChip({required this.aimed});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final colorScheme = Theme.of(context).colorScheme;
    return QvPixelBox(
      style: QvPixelStyle.standard.withRadius(4),
      colors: aimed ? theme.primaryColors : theme.surfaceContainerColors,
      compact: true,
      padding: const EdgeInsets.fromLTRB(6, 3, 6, 5),
      child: Text(aimed ? 'Rigging you' : 'Tap to rig yourself',
          style: QvType.small.copyWith(
              color: aimed ? colorScheme.onPrimary : colorScheme.onSurface,
              height: 1)),
    );
  }
}

/// "Shock!" rising over an enemy when a Thermal Shock reaction fires on it
/// (vault: Mage skill tree, Element Reactions). Plays once per key.
class _ShockPop extends StatefulWidget {
  const _ShockPop({super.key});

  @override
  State<_ShockPop> createState() => _ShockPopState();
}

class _ShockPopState extends State<_ShockPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = _controller.value;
          if (t >= 1) return const SizedBox.shrink();
          final opacity = t < 0.15 ? t / 0.15 : (t > 0.7 ? (1 - t) / 0.3 : 1.0);
          return Transform.translate(
            offset: Offset(0, -18 * t),
            child: Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
          );
        },
        child: Stack(
          children: [
            Transform.translate(
              offset: const Offset(1, 1),
              child: Text('Shock!',
                  style: QvType.body.copyWith(color: Colors.black, height: 1)),
            ),
            Text('Shock!',
                style: QvType.body.copyWith(color: Colors.white, height: 1)),
          ],
        ),
      ),
    );
  }
}

// The zone modifier's chip, with a countdown when the modifier runs on a
// clock (Rockfall: "Rockfall · 03:20").
class _ModifierChip extends StatefulWidget {
  final String name;
  final DateTime? next;

  const _ModifierChip({required this.name, this.next});

  @override
  State<_ModifierChip> createState() => _ModifierChipState();
}

class _ModifierChipState extends State<_ModifierChip> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && widget.next != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.next;
    if (next == null) return QvInfoChip(raised: true, label: widget.name);
    final left = next.difference(Clock.now());
    return QvInfoChip(
        raised: true,
        label: '${widget.name} · '
            '${DataFormatters.formatCountdown(left.isNegative ? Duration.zero : left)}');
  }
}
