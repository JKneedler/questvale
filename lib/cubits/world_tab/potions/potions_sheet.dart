import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/data/models/health_flask.dart';
import 'package:questvale/data/providers/game_data_models/quest_zone.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/reconcile_queue.dart';
import 'package:questvale/services/flask_service.dart';
import 'package:sqflite/sqflite.dart';

/// The Potions sheet (vault: Potions/Overview; C3): the Health Flask, drunk
/// here by hand for no AP in any room of a quest. Opened from the quest's
/// top bar ([questZone] set, for the zone's heal modifier) and from Town
/// Square (no quest: it only shows the flask). [beforeDrink] lets a fight
/// settle anything due first; [afterDrink] reloads what shows health.
Future<void> showPotionsSheet(
  BuildContext context, {
  QuestZone? questZone,
  Future<void> Function()? beforeDrink,
  Future<void> Function()? afterDrink,
}) =>
    showNavAwareModalSheet<void>(
      context,
      builder: (context) => _PotionsSheet(
          questZone: questZone,
          beforeDrink: beforeDrink,
          afterDrink: afterDrink),
    );

class _PotionsSheet extends StatefulWidget {
  final QuestZone? questZone;
  final Future<void> Function()? beforeDrink;
  final Future<void> Function()? afterDrink;

  const _PotionsSheet({this.questZone, this.beforeDrink, this.afterDrink});

  @override
  State<_PotionsSheet> createState() => _PotionsSheetState();
}

class _PotionsSheetState extends State<_PotionsSheet> {
  late final FlaskService _flaskService;
  FlaskStatus? _status;
  String? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _flaskService =
        FlaskService(db: context.read<Database>(), questZone: widget.questZone);
    _load();
  }

  Future<void> _load() async {
    final characterId = context.read<PlayerCubit>().state.character?.id;
    if (characterId == null) return;
    final status = await _flaskService.statusOf(characterId);
    if (mounted) setState(() => _status = status);
  }

  Future<void> _drink() async {
    final player = context.read<PlayerCubit>();
    final characterId = player.state.character?.id;
    final stats = player.state.playerCombatStats;
    if (characterId == null || stats == null || _busy) return;
    setState(() => _busy = true);
    await widget.beforeDrink?.call();
    final result = await ReconcileQueue.run(() => _flaskService.drink(
        characterId,
        maxHealth: stats.maxHealth,
        potency: stats.additionalFlaskPotencyPercentage));
    await player.loadCharacter();
    await widget.afterDrink?.call();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result.drank ? '+${result.healed} health' : null;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    final player = context.watch<PlayerCubit>().state;
    final character = player.character;
    final stats = player.playerCombatStats;
    final status = _status;

    Widget content;
    if (status == null || character == null || stats == null) {
      content = const SizedBox(height: 120);
    } else {
      final flask = status.flask;
      final sip = flask.sipFor(stats.maxHealth,
          potency: stats.additionalFlaskPotencyPercentage);
      final blocked = flaskBlockReason(status,
          currentHealth: character.currentHealth, maxHealth: stats.maxHealth);
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          QvPixelBox(
            style: style,
            colors: theme.surfaceContainerColors,
            kind: QvPixelBoxKind.raised,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: QvPixelBox(
                    style: style.withRadius(5),
                    colors: theme.wellColors,
                    kind: QvPixelBoxKind.inset,
                    child: Center(
                      child: QvIcon(GameIcons.potion,
                          size: 32, color: HEALTH_COLOR),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Health Flask',
                          style: QvType.body.copyWith(
                              color: colorScheme.onSurface, height: 1.1)),
                      Text(
                          'Tier ${flask.tierNumeral} · heals ${flask.healLabel} '
                          'of your health ($sip)',
                          style:
                              QvType.small.copyWith(color: muted, height: 1.1)),
                    ],
                  ),
                ),
                FlaskCharges(left: status.chargesLeft, of: flask.charges),
              ],
            ),
          ),
          if (_result != null) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('✓ $_result',
                  style: QvType.body.copyWith(color: colorScheme.onSurface)),
            ),
          ],
          const SizedBox(height: 12),
          if (blocked != null)
            QvPixelBox(
              style: style.withRadius(5),
              colors: theme.wellColors,
              kind: QvPixelBoxKind.inset,
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
              child: Center(
                child: Text(blocked,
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
              onTap: _busy ? null : _drink,
              child: Center(
                child: Text('Drink  ·  +$sip health',
                    style: QvType.title.copyWith(color: colorScheme.onPrimary)),
              ),
            ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
                'Drinking costs no AP. The flask is full at the start of '
                'every quest and refills at a Campfire.',
                style: QvType.small.copyWith(color: muted, height: 1.2)),
          ),
        ],
      );
    }

    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            QvSheetHeader(
              title: 'Potions',
              leading: QvIcon(GameIcons.potion,
                  size: 32, color: colorScheme.onSurface),
            ),
            const SizedBox(height: 8),
            content,
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

/// Why the flask can't be drunk right now, or null when it can.
String? flaskBlockReason(FlaskStatus status,
    {required int currentHealth, required int maxHealth}) {
  if (!status.inQuest) return 'Drink it during a quest';
  if (status.chargesLeft <= 0) {
    return 'Empty until a Campfire or your next quest';
  }
  if (currentHealth <= 0) return 'You were defeated';
  if (currentHealth >= maxHealth) return 'You\'re at full health';
  return null;
}

final _healthColors = QvPixelColors(
  main: HEALTH_COLOR,
  light: Color.lerp(HEALTH_COLOR, Colors.white, 0.4)!,
  dark: Color.lerp(HEALTH_COLOR, Colors.black, 0.35)!,
);

/// One pip per charge: full ones in health red, used ones a faint well.
class FlaskCharges extends StatelessWidget {
  final int left;
  final int of;

  const FlaskCharges({super.key, required this.left, required this.of});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (var i = 0; i < of; i++)
          SizedBox(
            width: 12,
            height: 20,
            child: QvPixelBox(
              style: style.withRadius(2),
              colors: i < left ? _healthColors : theme.wellColors,
              kind: i < left ? QvPixelBoxKind.raised : QvPixelBoxKind.inset,
            ),
          ),
      ],
    );
  }
}

/// The flask's tier and charges as one line, for Town Square.
String flaskSummary(HealthFlask flask) =>
    'Tier ${flask.tierNumeral} · ${flask.charges} charges of ${flask.healLabel}';
