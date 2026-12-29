import 'package:questvale/widgets/qv_pixel_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board.dart'
    show zoneColors;
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/models/potion.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:questvale/data/repositories/material_repository.dart';
import 'package:questvale/data/repositories/potion_repository.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/services/lab_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:sqflite/sqflite.dart';

enum LabAction { brew, flask }

/// The Lab (vault: Potions/Overview; Bubble Style, "Screens"; C3), opening
/// at level 20. One sheet like the Runesmith: a Brew | Flask segmented
/// control, the gold chip top right, then the list for the chosen service.
/// Brew lists all 12 potions (every recipe is known from the start) with
/// the Brewing Rank above; Flask shows the Health Flask's next tier. Then
/// the outcome, the cost as chips, and the one Primary button, or a
/// recessed line saying why it can't be done.
class LabPage extends StatefulWidget {
  const LabPage({super.key});

  @override
  State<LabPage> createState() => _LabPageState();
}

class _LabPageState extends State<LabPage> {
  LabAction _action = LabAction.brew;
  final Map<String, int> _levels = {};
  final Map<String, int> _held = {};
  int _flaskTier = 1;
  String? _potionId;
  bool _loaded = false;
  bool _busy = false;

  late final LabService _service = LabService(db: context.read<Database>());

  String get _characterId => context.read<PlayerCubit>().state.character!.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<Database>();
    final characterId = _characterId;
    final repository = PotionRepository(db: db);
    final potions = await repository.getPotions(characterId);
    final tier = await repository.getFlaskTier(characterId);
    final held = await MaterialRepository(db: db).getMaterials(characterId);
    if (!mounted) return;
    setState(() {
      _levels
        ..clear()
        ..addEntries(potions.map((p) => MapEntry(p.potionId, p.level)));
      _held
        ..clear()
        ..addEntries(held.map((m) => MapEntry(m.materialId, m.quantity)));
      _flaskTier = tier;
      _loaded = true;
    });
  }

  int get _totalLevels => _levels.values.fold(0, (a, b) => a + b);

  Potion? get _potion => _potionId == null ? null : Potion.byId(_potionId!);

  LabCost? _cost() {
    final zones = context.read<GameData>().questZones;
    switch (_action) {
      case LabAction.brew:
        final potion = _potion;
        if (potion == null) return null;
        return LabService.brewCost(potion, (_levels[potion.id] ?? 0) + 1,
            zones: zones);
      case LabAction.flask:
        return LabService.flaskUpgradeCost(_flaskTier + 1, zones: zones);
    }
  }

  // Why the chosen action can't be done; '' when nothing is chosen yet.
  String? _blocked(int gold) {
    final gameData = context.read<GameData>();
    switch (_action) {
      case LabAction.brew:
        final potion = _potion;
        if (potion == null) return '';
        if ((_levels[potion.id] ?? 0) >= Potion.maxLevel) {
          return 'Lv${Potion.maxLevel}, the highest level';
        }
        break;
      case LabAction.flask:
        if (_flaskTier >= HealthFlask.maxTier) return 'Highest tier';
        break;
    }
    final cost = _cost();
    if (cost == null) return '';
    for (final m in cost.materials) {
      final have = _held[m.materialId] ?? 0;
      if (have < m.quantity) {
        final name = gameData.materialById(m.materialId)?.name ?? m.materialId;
        return 'Needs ${m.quantity} $name — you have $have';
      }
    }
    if (gold < cost.gold) return 'Not enough gold';
    return null;
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    final playerCubit = context.read<PlayerCubit>();
    final zones = context.read<GameData>().questZones;
    String? message;
    switch (_action) {
      case LabAction.brew:
        final potion = _potion;
        if (potion != null) {
          final level = await _service.brew(_characterId, potion, zones: zones);
          if (level != null) message = 'Brewed: ${potion.name} Lv$level';
        }
        break;
      case LabAction.flask:
        final tier = await _service.upgradeFlask(_characterId, zones: zones);
        if (tier != null) {
          message =
              'Health Flask: now Tier ${HealthFlask.ofTier(tier).tierNumeral}';
        }
        break;
    }
    await playerCubit.loadCharacter();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null) showMessageToast(context, message);
  }

  static String _explainer(LabAction action) {
    switch (action) {
      case LabAction.brew:
        return 'Brewing a potion unlocks it at Lv1; brewing it again raises '
            'its level, up to Lv5. Each zone\'s potion is brewed from its herb '
            'and enemy parts.';
      case LabAction.flask:
        return 'Each tier gives the Health Flask more charges or a bigger '
            'sip. It costs the herbs of that tier\'s two zones.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final gameData = context.read<GameData>();
    final gold = context.watch<PlayerCubit>().state.character?.gold ?? 0;
    final cost = _cost();
    final blocked = _loaded ? _blocked(gold) : '';

    Widget well(Widget child) => QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          child: child,
        );
    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );
    Widget tick(bool on) => on
        ? QvIcon(QvIcons.tick, size: 16, color: colorScheme.primary)
        : const SizedBox(width: 16);
    Widget divider() => Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        color: colorScheme.onSurface.withValues(alpha: 0.08));

    final List<Widget> list;
    String? outcome;
    String? outcomeDetail;
    switch (_action) {
      case LabAction.brew:
        final total = _totalLevels;
        final rank = BrewingRank.rankFor(total);
        final next = BrewingRank.nextThreshold(total);
        list = [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
                rank == 0
                    ? 'Brewing Rank: none yet. Brew a potion to start.'
                    : 'Brewing Rank ${BrewingRank.numeral(rank)} · '
                        '${BrewingRank.titles[rank - 1]}',
                style: QvType.body.copyWith(color: colorScheme.onSurface)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
            child: Text(
                next == null
                    ? '$total potion levels, the most there is.'
                    : '$total potion levels. Rank '
                        '${BrewingRank.numeral(rank + 1)} at $next'
                        '${rank + 1 == 2 ? ': a 2nd potion slot.' : rank + 1 == 3 ? ': a 3rd potion slot.' : '.'}',
                style: QvType.small.copyWith(color: muted, height: 1.2)),
          ),
          label('Potions'),
          well(Column(children: [
            for (final potion in Potion.all) ...[
              if (potion != Potion.all.first) divider(),
              _PotionRow(
                potion: potion,
                level: _levels[potion.id] ?? 0,
                zoneName: gameData.zoneById(potion.zoneId)?.name ?? '',
                trailing: tick(_potionId == potion.id),
                onTap: () => setState(() => _potionId = potion.id),
              ),
            ],
          ])),
        ];
        final potion = _potion;
        if (potion != null) {
          final level = _levels[potion.id] ?? 0;
          if (level == 0) {
            outcome = 'Brew ${potion.name}, Lv1';
            outcomeDetail = potion.describeAt(1);
          } else if (level < Potion.maxLevel) {
            outcome = '${potion.name}: Lv$level → Lv${level + 1}';
            outcomeDetail = 'Now: ${potion.describeAt(level)}\n'
                'Next: ${potion.describeAt(level + 1)}';
          } else {
            outcomeDetail = potion.describeAt(level);
          }
        }
        break;
      case LabAction.flask:
        final flask = HealthFlask.ofTier(_flaskTier);
        list = [
          label('Your flask'),
          well(Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              QvPixelArt.item(flask.artPath,
                  orElse: (_) => Center(
                      child: QvIcon(GameIcons.potion,
                          size: 32, color: colorScheme.error))),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Health Flask · Tier ${flask.tierNumeral}',
                          style: QvType.body.copyWith(
                              color: colorScheme.onSurface, height: 1.1)),
                      Text(
                          '${flask.charges} charges of ${flask.healLabel} '
                          '(${(flask.heal * flask.charges * 100).round()}% a quest)',
                          style:
                              QvType.small.copyWith(color: muted, height: 1.1)),
                    ]),
              ),
            ]),
          )),
        ];
        if (_flaskTier < HealthFlask.maxTier) {
          final to = HealthFlask.ofTier(_flaskTier + 1);
          outcome = 'Tier ${flask.tierNumeral} → Tier ${to.tierNumeral}';
          outcomeDetail = '${flask.charges} charges of ${flask.healLabel} → '
              '${to.charges} charges of ${to.healLabel}';
        }
        break;
    }

    Widget costChip(Widget icon, String text, int have, bool short) =>
        QvPixelBox(
          style: style.withRadius(5),
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          compact: true,
          padding: const EdgeInsets.fromLTRB(10, 6, 11, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            icon,
            const SizedBox(width: 6),
            Text(text,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1)),
            const SizedBox(width: 6),
            Text('have $have',
                style: QvType.small.copyWith(
                    color: short ? colorScheme.error : muted, height: 1)),
          ]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            QvPixelBox(
              style: style.withRadius(5),
              colors: theme.wellColors,
              kind: QvPixelBoxKind.inset,
              compact: true,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                QvIcon(GameIcons.goldCoin,
                    size: 12, color: goldIconColor(context)),
                const SizedBox(width: 6),
                Text('$gold gold',
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1)),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 12),
        QvSegmentedControl<LabAction>(
          insetType: QvInsetBackgroundType.surface,
          itemSize: 44,
          highlightWidthFraction: 0.94,
          items: const [
            QvSegmentedControlItem(value: LabAction.brew, label: 'Brew'),
            QvSegmentedControlItem(value: LabAction.flask, label: 'Flask'),
          ],
          selectedValue: _action,
          onChanged: (a) => setState(() => _action = a),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(_explainer(_action),
              style: QvType.small.copyWith(color: muted, height: 1.2)),
        ),
        Expanded(
          child: QvFadingScrollable(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: list,
            ),
          ),
        ),
        if (outcome != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(outcome,
                style: QvType.body
                    .copyWith(color: colorScheme.onSurface, height: 1.2)),
          ),
        ],
        if (outcomeDetail != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
            child: Text(outcomeDetail,
                style: QvType.small.copyWith(color: muted, height: 1.2)),
          ),
        if (cost != null &&
            blocked != '' &&
            !(blocked?.startsWith('Lv') ?? false) &&
            blocked != 'Highest tier') ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            costChip(
                QvIcon(GameIcons.goldCoin,
                    size: 12, color: goldIconColor(context)),
                '${cost.gold} gold',
                gold,
                gold < cost.gold),
            for (final m in cost.materials)
              costChip(
                  QvPixelArt.material(
                      gameData.materialById(m.materialId)?.image ?? ''),
                  '${m.quantity} ${gameData.materialById(m.materialId)?.name ?? m.materialId}',
                  _held[m.materialId] ?? 0,
                  (_held[m.materialId] ?? 0) < m.quantity),
          ]),
        ],
        const SizedBox(height: 8),
        if (blocked != null)
          QvPixelBox(
            style: style.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
            child: Center(
              child: Text(blocked == '' ? 'Choose a potion' : blocked,
                  textAlign: TextAlign.center,
                  style: QvType.body.copyWith(color: muted)),
            ),
          )
        else
          QvButton(
            width: double.infinity,
            height: 56,
            buttonColor: ButtonColor.primary,
            darkened: _busy,
            onTap: _busy ? null : _run,
            child: Center(
              child: Text(
                  '${_action == LabAction.brew ? 'Brew' : 'Upgrade'}'
                  '  ·  ${cost?.gold ?? 0} gold',
                  style: QvType.title.copyWith(color: colorScheme.onPrimary)),
            ),
          ),
      ],
    );
  }
}

/// One potion in the Lab's list: a tile in its zone's colour, its name,
/// then its level (or "Not brewed") and home zone.
class _PotionRow extends StatelessWidget {
  final Potion potion;
  final int level;
  final String zoneName;
  final Widget trailing;
  final VoidCallback onTap;

  const _PotionRow({
    required this.potion,
    required this.level,
    required this.zoneName,
    required this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          PotionTile(potion: potion, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(potion.name,
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1.1)),
                Text('${level == 0 ? 'Not brewed' : 'Lv$level'} · $zoneName',
                    style: QvType.small.copyWith(color: muted, height: 1.1)),
              ],
            ),
          ),
          trailing,
        ]),
      ),
    );
  }
}

/// A potion's art at 48pt (QUES-15); until it's drawn, its icon on a small
/// raised tile [size] points square in its home zone's colour.
class PotionTile extends StatelessWidget {
  final Potion potion;
  final double size;

  const PotionTile({super.key, required this.potion, this.size = 36});

  @override
  Widget build(BuildContext context) {
    const style = QvPixelStyle.standard;
    final main = zoneColors[potion.zoneId] ?? const Color(0xFF9A9A9A);
    return QvPixelArt.item(potion.artPath,
        orElse: (context) => SizedBox(
              width: size,
              height: size,
              child: QvPixelBox(
                style: style.withRadius(4),
                colors: QvPixelColors(
                  main: main,
                  light: Color.lerp(main, Colors.white, 0.35)!,
                  dark: Color.lerp(main, Colors.black, 0.35)!,
                ),
                child: Center(
                  child: QvIcon(GameIcons.potion,
                      size: size * 0.6, color: const Color(0xFF1B1B1E)),
                ),
              ),
            ));
  }
}
