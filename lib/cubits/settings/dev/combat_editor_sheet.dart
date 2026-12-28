import 'package:questvale/helpers/clock.dart';
import 'package:questvale/data/models/rogue_shadow.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/widgets/qv_shadow_bar.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/home/player_state.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/cubits/settings/dev/time_skip_sheet.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_state.dart';
import 'package:questvale/data/models/enemy.dart';
import 'package:questvale/data/models/mage_motes.dart';
import 'package:questvale/data/models/warrior_rage.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/data/skills/base_active_skill.dart';
import 'package:questvale/data/skills/scorch.dart';
import 'package:questvale/services/combat_editor_service.dart';
import 'package:questvale/services/time_skip_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:sqflite/sqflite.dart';
import 'package:provider/provider.dart';
import 'package:questvale/cubits/world_tab/town/skill_slot_sheet.dart';
import 'package:questvale/data/providers/game_data.dart';

/// Opens the developer combat editor over the current fight.
Future<void> showCombatEditorSheet(BuildContext context) {
  final db = context.read<Database>();
  final combatCubit = context.read<CombatCubit>();
  final playerCubit = context.read<PlayerCubit>();
  final gameData = context.read<GameData>();
  return showDevSheet(
    context,
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: combatCubit),
        BlocProvider.value(value: playerCubit),
      ],
      // The sheet opens above the game's providers; the skill slot picker
      // it opens needs these.
      child: Provider<Database>.value(
        value: db,
        child: Provider<GameData>.value(
          value: gameData,
          child: CombatEditorSheet(
            service: CombatEditorService(db: db),
            timeSkipService: TimeSkipService(db: db),
          ),
        ),
      ),
    ),
  );
}

enum _Segment { you, enemies, time }

/// Developer → combat editor (vault: Account Page, "Combat editor"): set
/// up any state in the current fight. Three segments: You (health, motes,
/// your statuses), Enemies (health, statuses, Attack now) and Time. Each
/// edit is saved at once and the fight reloads behind the sheet, which
/// stays open. Rage and Shadow join the You segment with C7 and C11.
class CombatEditorSheet extends StatefulWidget {
  final CombatEditorService service;
  final TimeSkipService timeSkipService;
  const CombatEditorSheet(
      {super.key, required this.service, required this.timeSkipService});

  @override
  State<CombatEditorSheet> createState() => _CombatEditorSheetState();
}

class _CombatEditorSheetState extends State<CombatEditorSheet> {
  _Segment _segment = _Segment.enemies;
  String? _enemyId;
  List<StatusEffectInstance> _statuses = const [];
  bool _busy = false;

  CombatCubit get _combat => context.read<CombatCubit>();
  PlayerState get _player => context.read<PlayerCubit>().state;
  String get _characterId => _player.character!.id;

  @override
  void initState() {
    super.initState();
    _enemyId = _combat.state.enemies
            .firstWhereOrNull((enemy) => enemy.currentHealth > 0)
            ?.id ??
        _combat.state.enemies.firstWhereOrNull((_) => true)?.id;
    _loadStatuses();
  }

  String? get _targetId => _segment == _Segment.you ? _characterId : _enemyId;

  Future<void> _loadStatuses() async {
    final targetId = _targetId;
    final statuses = targetId == null
        ? <StatusEffectInstance>[]
        : await widget.service.statusEffectService.statusEffectRepository
            .getInstancesForOwner(targetId);
    if (mounted) setState(() => _statuses = statuses);
  }

  // Runs one edit, reloads the fight behind the sheet, then the list here.
  Future<void> _edit(Future<String?> Function() edit) async {
    if (_busy) return;
    setState(() => _busy = true);
    final problem = await edit();
    await _combat.reload();
    await _loadStatuses();
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) showMessageToast(context, problem);
  }

  Future<String?> _ok(Future<bool> done) async =>
      await done ? null : CombatEditorService.notTest;

  @override
  Widget build(BuildContext context) {
    return DevSheetShell(
      title: 'Combat editor',
      children: [
        QvSegmentedControl<_Segment>(
          insetType: QvInsetBackgroundType.surface,
          itemSize: 44,
          highlightWidthFraction: 0.94,
          items: const [
            QvSegmentedControlItem(value: _Segment.you, label: 'You'),
            QvSegmentedControlItem(value: _Segment.enemies, label: 'Enemies'),
            QvSegmentedControlItem(value: _Segment.time, label: 'Time'),
          ],
          selectedValue: _segment,
          onChanged: (segment) {
            setState(() => _segment = segment);
            _loadStatuses();
          },
        ),
        const SizedBox(height: 4),
        BlocBuilder<CombatCubit, CombatState>(
          builder: (context, combat) => BlocBuilder<PlayerCubit, PlayerState>(
            builder: (context, player) {
              switch (_segment) {
                case _Segment.you:
                  return _you(player, combat);
                case _Segment.enemies:
                  return _enemies(combat, player);
                case _Segment.time:
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TimeSkipPanel(
                        characterId: _characterId,
                        service: widget.timeSkipService),
                  );
              }
            },
          ),
        ),
      ],
    );
  }

  // ---- You ----

  Widget _you(PlayerState player, CombatState combat) {
    final character = player.character!;
    final maxHealth = player.playerCombatStats!.maxHealth;
    final motes = player.mageMotes;
    final cap = MageMotes.capForLevel(character.level);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DevLabel('Health'),
        _HealthPicker(
          current: character.currentHealth,
          max: maxHealth,
          allowZero: false,
          enabled: !_busy,
          onPick: (health) => _edit(() => _ok(widget.service
              .setPlayerHealth(_characterId, health, maxHealth: maxHealth))),
        ),
        if (motes != null) ...[
          DevLabel('Motes · ${motes.totalMotes} / $cap'),
          DevWell(children: [
            _row(
                'Fire',
                DevStepper(
                  value: motes.fireMotes,
                  min: 0,
                  max: cap - motes.iceMotes,
                  onChanged: (fire) => _edit(() async {
                    final saved = await widget.service.setMotes(_characterId,
                        fire: fire, ice: motes.iceMotes, cap: cap);
                    return saved == null ? CombatEditorService.notTest : null;
                  }),
                )),
            _row(
                'Ice',
                DevStepper(
                  value: motes.iceMotes,
                  min: 0,
                  max: cap - motes.fireMotes,
                  onChanged: (ice) => _edit(() async {
                    final saved = await widget.service.setMotes(_characterId,
                        fire: motes.fireMotes, ice: ice, cap: cap);
                    return saved == null ? CombatEditorService.notTest : null;
                  }),
                )),
          ]),
        ],
        if (player.warriorRage != null) ...[
          DevLabel('Rage · ${player.warriorRage!.rage} / ${WarriorRage.cap}'),
          DevWell(children: [
            _row(
                'Rage',
                DevStepper(
                  value: player.warriorRage!.rage,
                  min: 0,
                  max: WarriorRage.cap,
                  step: 10,
                  onChanged: (rage) => _edit(() async {
                    final saved =
                        await widget.service.setRage(_characterId, rage);
                    return saved == null ? CombatEditorService.notTest : null;
                  }),
                )),
          ]),
        ],
        if (player.rogueShadow != null) ...[
          DevLabel('Shadow · '
              '${QvShadowBar.label(player.rogueShadow!, Clock.now())}'),
          DevWell(children: [
            _row(
                'Shadow',
                DevStepper(
                  value: ShadowService.settle(player.rogueShadow!, Clock.now())
                      .value,
                  min: 0,
                  max: RogueShadow.cap,
                  step: 10,
                  onChanged: (shadow) => _edit(() async {
                    final saved =
                        await widget.service.setShadow(_characterId, shadow);
                    return saved == null ? CombatEditorService.notTest : null;
                  }),
                )),
          ]),
        ],
        const DevLabel('Skills'),
        _skillSlots(player),
        const SizedBox(height: 8),
        QvButton(
          width: double.infinity,
          height: 48,
          buttonColor: ButtonColor.surfaceContainer,
          darkened: _busy,
          onTap: _busy
              ? null
              : () =>
                  _edit(() => _ok(widget.service.resetCooldowns(_characterId))),
          child: Center(
            child: Text('Reset cooldowns',
                style: QvType.body
                    .copyWith(color: Theme.of(context).colorScheme.onSurface)),
          ),
        ),
        ..._statusSection(
          targetId: _characterId,
          player: player,
          enemy: null,
        ),
        if (player.rogueShadow != null) ..._selfTrickSection(combat),
      ],
    );
  }

  // ---- Enemies ----

  Widget _enemies(CombatState combat, PlayerState player) {
    final enemies = combat.enemies;
    if (enemies.isEmpty) return const DevLabel('No enemies in this fight.');
    final enemy =
        enemies.firstWhereOrNull((e) => e.id == _enemyId) ?? enemies.first;
    final data = _combat.combatService.enemyDataFor(enemy);
    final maxHealth = data?.health ?? enemy.currentHealth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DevLabel('Enemy'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in enemies)
              DevChoiceChip(
                label: '${e.position + 1}. '
                    '${_combat.combatService.enemyDataFor(e)?.name ?? 'Enemy'}'
                    '${e.currentHealth <= 0 ? ' (dead)' : ''}',
                selected: e.id == enemy.id,
                onTap: () {
                  setState(() => _enemyId = e.id);
                  _loadStatuses();
                },
              ),
          ],
        ),
        const DevLabel('Health'),
        _HealthPicker(
          current: enemy.currentHealth,
          max: maxHealth,
          allowZero: true,
          enabled: !_busy,
          onPick: (health) => _edit(() => _ok(widget.service.setEnemyHealth(
              _characterId, enemy, health,
              maxHealth: maxHealth))),
        ),
        ..._statusSection(targetId: enemy.id, player: player, enemy: enemy),
        ..._markerSection(combat, enemy),
        const SizedBox(height: 12),
        QvButton(
          width: double.infinity,
          height: 52,
          buttonColor: ButtonColor.primary,
          darkened: _busy || enemy.currentHealth <= 0,
          onTap: _busy || enemy.currentHealth <= 0
              ? null
              : () => _edit(() async =>
                  await widget.service.attackNow(_characterId, enemy.id)
                      ? null
                      : 'It can\'t attack right now (Frozen, or no attacks).'),
          child: Center(
            child: Text('Attack now',
                style: QvType.body
                    .copyWith(color: Theme.of(context).colorScheme.onPrimary)),
          ),
        ),
      ],
    );
  }

  // Master of Tricks: a trick rigged on yourself, set or cleared outright
  // (one at a time; setting another replaces it).
  List<Widget> _selfTrickSection(CombatState combat) {
    final colorScheme = Theme.of(context).colorScheme;
    final rigged = combat.playerMarkers
        .firstWhereOrNull((m) => m.markerType == CombatMarkerType.rigged);
    return [
      const DevLabel('Rigged on you'),
      DevWell(children: [
        for (final trick
            in RogueTrick.values.where((t) => t != RogueTrick.smokeBomb))
          _row(
            '${trick.label} · '
            '${RogueTrick.fromStacks(rigged?.stacks ?? 0) == trick ? 'on' : 'off'}',
            QvButton(
              buttonColor: ButtonColor.surfaceContainer,
              darkened: _busy,
              onTap: _busy
                  ? null
                  : () {
                      final on =
                          RogueTrick.fromStacks(rigged?.stacks ?? 0) == trick;
                      _edit(() => _ok(widget.service.setMarker(_characterId,
                          enemyId: _characterId,
                          markerType: CombatMarkerType.rigged,
                          on: !on,
                          stacks: trick.code)));
                    },
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Text(
                  RogueTrick.fromStacks(rigged?.stacks ?? 0) == trick
                      ? 'Clear'
                      : 'Set',
                  style: QvType.small.copyWith(color: colorScheme.onSurface)),
            ),
          ),
      ]),
    ];
  }

  // ---- Markers (enemies) ----

  // Open (charged or spent) and Staggered, set or cleared outright.
  List<Widget> _markerSection(CombatState combat, Enemy enemy) {
    final colorScheme = Theme.of(context).colorScheme;
    final markers = combat.enemyMarkers[enemy.id] ?? const <CombatMarker>[];
    Widget row(CombatMarkerType type, String onLabel, String offLabel,
        {int stacks = 1, String? label, bool matchStacks = false}) {
      final on = markers.any(
          (m) => m.markerType == type && (!matchStacks || m.stacks == stacks));
      return _row(
        '${label ?? type.label} · ${on ? onLabel : offLabel}',
        QvButton(
          buttonColor: ButtonColor.surfaceContainer,
          darkened: _busy || enemy.currentHealth <= 0,
          onTap: _busy || enemy.currentHealth <= 0
              ? null
              : () => _edit(() => _ok(widget.service.setMarker(_characterId,
                  enemyId: enemy.id,
                  markerType: type,
                  on: !on,
                  stacks: stacks))),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Text(on ? 'Clear' : 'Set',
              style: QvType.small.copyWith(color: colorScheme.onSurface)),
        ),
      );
    }

    return [
      const DevLabel('Markers'),
      DevWell(children: [
        row(CombatMarkerType.open, 'charged', 'spent'),
        row(CombatMarkerType.staggered, 'on', 'off'),
        for (final trick in RogueTrick.values)
          row(CombatMarkerType.rigged, 'on', 'off',
              stacks: trick.code,
              label: 'Rigged (${trick.label})',
              matchStacks: true),
        // Planted now at 1 stack; a time skip ripens it.
        row(CombatMarkerType.dormantToxin, 'planted', 'none'),
        // Marked for Death's jumped mark, for 12h.
        row(CombatMarkerType.deathMark, 'on', 'off', stacks: 12),
      ]),
    ];
  }

  // ---- Statuses (both targets) ----

  List<Widget> _statusSection(
      {required String targetId,
      required PlayerState player,
      required Enemy? enemy}) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return [
      const DevLabel('Statuses'),
      DevWell(children: [
        if (_statuses.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Text('None', style: QvType.small.copyWith(color: muted)),
          ),
        for (final status in _statuses)
          _row(
            _statusLabel(status),
            QvButton(
              buttonColor: ButtonColor.surfaceContainer,
              darkened: _busy,
              onTap: _busy
                  ? null
                  : () => _edit(() => _ok(widget.service.clearStatus(
                      _characterId,
                      targetId: targetId,
                      effectType: status.effectType))),
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Text('Clear',
                  style: QvType.small.copyWith(color: colorScheme.onSurface)),
            ),
          ),
        if (_statuses.length > 1)
          _row(
            '',
            QvButton(
              buttonColor: ButtonColor.surfaceContainer,
              darkened: _busy,
              onTap: _busy
                  ? null
                  : () => _edit(() =>
                      _ok(widget.service.clearAll(_characterId, targetId))),
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Text('Clear all',
                  style: QvType.small.copyWith(color: colorScheme.onSurface)),
            ),
          ),
      ]),
      const DevLabel('Apply a status'),
      _StatusComposer(
        key: ValueKey(targetId),
        player: enemy == null,
        enabled: !_busy && (enemy == null || enemy.currentHealth > 0),
        defaultStrength: (status) => _defaultStrength(status, player, enemy),
        onApply: (request) => _edit(() => widget.service.applyStatus(
              _characterId,
              targetId: targetId,
              encounterId: _combat.encounterId,
              request: request,
            )),
      ),
    ];
  }

  String _statusLabel(StatusEffectInstance status) {
    final dev = DevStatus.values
        .firstWhereOrNull((d) => d.effectType == status.effectType);
    final name = dev?.label ?? status.effectType.name;
    final parts = <String>[name];
    if (status.stacks > 1) parts.add('×${status.stacks}');
    if (dev != null && dev.chargeable) {
      parts.add(status.isCharged ? 'charged' : 'spent');
    }
    return parts.join(' · ');
  }

  // A status's strength as a Lv5 skill would put it on (vault: "strength
  // defaults to the Lv5 skill"): a Burn tick from your Attack Power,
  // Scorch's Lv5 Fire Weakness, a shield of a fifth of your health.
  int _defaultStrength(DevStatus status, PlayerState player, Enemy? enemy) {
    final stats = player.playerCombatStats!;
    switch (status.strength) {
      case DevStrength.tick:
        if (enemy == null) return (stats.maxHealth * 0.02).ceil();
        final tick =
            BaseActiveSkill.burnTickDamage(_combat.combatService, stats, enemy);
        return tick < 1 ? 1 : tick;
      case DevStrength.percent:
        if (status == DevStatus.weaknessFire) {
          final scorch = context
              .read<PlayerCubit>()
              .skillService
              .getSkillById('mage-3-scorch', level: 5);
          if (scorch is Scorch) return (scorch.weaknessAmount * 100).round();
        }
        if (status == DevStatus.warCry) return 40;
        if (status == DevStatus.retaliate) return 60;
        return 20;
      case DevStrength.amount:
        return (stats.maxHealth * 0.2).round();
      case DevStrength.none:
        return 0;
    }
  }

  // The five skill slots; tapping one opens Town Square's slot picker, so
  // skills can be swapped mid-fight without fleeing. The skill bar below
  // the sheet follows, since assigning reloads PlayerCubit.
  Widget _skillSlots(PlayerState player) {
    final skills = player.playerSkills;
    final slots = [
      skills?.activeSkillSlot1,
      skills?.activeSkillSlot2,
      skills?.activeSkillSlot3,
      skills?.activeSkillSlot4,
      skills?.activeSkillSlot5,
    ];
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return DevWell(children: [
      for (var i = 0; i < slots.length; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _busy ? null : () => _pickSkill(i + 1),
          child: _row(
            'Slot ${i + 1}',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(slots[i]?.data.name ?? 'Empty',
                    style: QvType.body.copyWith(
                        color:
                            slots[i] == null ? muted : colorScheme.onSurface)),
                const SizedBox(width: 8),
                QvIcon(QvIcons.chevronRight, size: 12, color: muted),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
    ]);
  }

  // Town Square's slot picker, opened over this sheet.
  Future<void> _pickSkill(int slotNumber) =>
      showSkillSlotSheet(context, slotNumber: slotNumber);

  Widget _row(String label, Widget trailing) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    style: QvType.body.copyWith(
                        color: Theme.of(context).colorScheme.onSurface)),
              ),
              trailing,
            ],
          ),
        ),
      );
}

/// Quick health picks: 1 (or 0, a kill, for an enemy), a quarter, half,
/// full. Health runs into the thousands, so there's no stepper.
class _HealthPicker extends StatelessWidget {
  final int current;
  final int max;
  final bool allowZero;
  final bool enabled;
  final ValueChanged<int> onPick;

  const _HealthPicker({
    required this.current,
    required this.max,
    required this.allowZero,
    required this.enabled,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final picks = <String, int>{
      if (allowZero) 'Kill': 0,
      '1': 1,
      '25%': (max * 0.25).round(),
      '50%': (max * 0.5).round(),
      'Full': max,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Text('$current / $max',
              style: QvType.body
                  .copyWith(color: Theme.of(context).colorScheme.onSurface)),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final pick in picks.entries)
              DevChoiceChip(
                label: pick.key,
                selected: current == pick.value,
                enabled: enabled,
                onTap: () => onPick(pick.value),
              ),
          ],
        ),
      ],
    );
  }
}

/// Builds one status to apply: which, then its stacks, strength, duration
/// and charged or spent, then Apply.
class _StatusComposer extends StatefulWidget {
  final bool player;
  final bool enabled;
  final int Function(DevStatus status) defaultStrength;
  final ValueChanged<DevStatusRequest> onApply;

  const _StatusComposer({
    super.key,
    required this.player,
    required this.enabled,
    required this.defaultStrength,
    required this.onApply,
  });

  @override
  State<_StatusComposer> createState() => _StatusComposerState();
}

class _StatusComposerState extends State<_StatusComposer> {
  late DevStatus _status;
  int _stacks = 3;
  late int _hours;
  late int _strength;
  bool _charged = true;

  @override
  void initState() {
    super.initState();
    _pick(DevStatus.forTarget(player: widget.player).first);
  }

  void _pick(DevStatus status) {
    _status = status;
    _hours = status.defaultDuration.inHours;
    _strength = widget.defaultStrength(status);
  }

  // Weakness steps by 5%, a shield by 5; a tick by 1.
  int get _strengthStep => _status.strength == DevStrength.tick ? 1 : 5;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget row(String label, Widget trailing) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
          child: SizedBox(
            height: 48,
            child: Row(children: [
              Expanded(
                child: Text(label,
                    style: QvType.body.copyWith(color: colorScheme.onSurface)),
              ),
              trailing,
            ]),
          ),
        );
    final step = _strengthStep;
    final strengthLabel = _status.strength == DevStrength.percent
        ? 'Strength'
        : _status.strength == DevStrength.tick
            ? 'Damage per tick'
            : 'Shield';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final status in DevStatus.forTarget(player: widget.player))
              DevChoiceChip(
                label: status.label,
                selected: status == _status,
                onTap: () => setState(() => _pick(status)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        DevWell(children: [
          if (_status.hasStacks)
            row(
                'Stacks',
                DevStepper(
                    value: _stacks,
                    min: 1,
                    max: 15,
                    onChanged: (v) => setState(() => _stacks = v))),
          if (_status.strength != DevStrength.none)
            row(
                strengthLabel,
                DevStepper(
                  value: (_strength / step).round(),
                  min: 1,
                  max: _status.strength == DevStrength.percent ? 20 : 9999,
                  valueWidth: 56,
                  label: (v) => _status.strength == DevStrength.percent
                      ? '${v * step}%'
                      : '${v * step}',
                  onChanged: (v) => setState(() => _strength = v * step),
                )),
          row(
              'Duration',
              DevStepper(
                value: _hours,
                min: 1,
                max: 24,
                valueWidth: 48,
                label: (v) => '${v}h',
                onChanged: (v) => setState(() => _hours = v),
              )),
          if (_status.chargeable)
            row(
                'Reaction',
                Row(mainAxisSize: MainAxisSize.min, children: [
                  DevChoiceChip(
                      label: 'Charged',
                      selected: _charged,
                      onTap: () => setState(() => _charged = true)),
                  const SizedBox(width: 6),
                  DevChoiceChip(
                      label: 'Spent',
                      selected: !_charged,
                      onTap: () => setState(() => _charged = false)),
                ])),
        ]),
        const SizedBox(height: 8),
        QvButton(
          width: double.infinity,
          height: 48,
          buttonColor: ButtonColor.surfaceContainer,
          darkened: !widget.enabled,
          onTap: widget.enabled
              ? () => widget.onApply(DevStatusRequest(
                    status: _status,
                    stacks: _stacks,
                    duration: Duration(hours: _hours),
                    strength: _strength,
                    charged: _charged,
                  ))
              : null,
          child: Center(
            child: Text('Apply ${_status.label}',
                style: QvType.body.copyWith(color: colorScheme.onSurface)),
          ),
        ),
      ],
    );
  }
}
