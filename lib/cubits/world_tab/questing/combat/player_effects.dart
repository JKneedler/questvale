import 'package:questvale/data/models/shrine_blessing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/combat_cubit.dart';
import 'package:questvale/cubits/world_tab/questing/combat/enemy_sheet.dart';
import 'package:questvale/cubits/world_tab/town/quest_board/quest_board.dart';
import 'package:questvale/data/models/combat_marker.dart';
import 'package:questvale/data/models/status_effect_instance.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/combat_effect_info.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/shadow_service.dart';
import 'package:questvale/widgets/qv_effect_chips.dart';

// The player's statuses and markers, as the combat screen names them
// (vault: Combat Feedback, "Statuses").

// Statuses enemies put on the player.
bool isEnemyStatusOnPlayer(StatusEffectType type) =>
    type == StatusEffectType.burn ||
    type == StatusEffectType.poison ||
    type == StatusEffectType.slow ||
    type == StatusEffectType.freeze ||
    type == StatusEffectType.exposed ||
    type.isWeakness;

String _pct(double share) => '${(share * 100).round()}%';

// A status on the player, with its strength: "War Cry +40%", "Shadowstep:
// next hit −50%, +25% crit", "Poison 4".
String playerStatusLabel(StatusEffectInstance effect) {
  final type = effect.effectType;
  switch (type) {
    case StatusEffectType.shield:
      return 'Shield ${effect.magnitude.round()}';
    case StatusEffectType.warCry:
    case StatusEffectType.challengersMark:
      return '${type.label} +${_pct(effect.magnitude)}';
    case StatusEffectType.retaliate:
      return 'Retaliate ${_pct(effect.magnitude)}';
    case StatusEffectType.momentum:
      return 'Momentum ×${effect.stacks} +${_pct(effect.magnitude)}';
    case StatusEffectType.frenziedRampage:
      return 'Rage ×2';
    case StatusEffectType.frenzy:
      return 'Frenzied ×${effect.stacks} +${_pct(effect.magnitude)}';
    case StatusEffectType.cadence:
      return 'Cadence ${effect.stacks}/3';
    case StatusEffectType.ascendance:
      return 'Ascendance ${effect.stacks}%';
    case StatusEffectType.whiteout:
      return 'Whiteout';
    case StatusEffectType.aegisRebound:
    case StatusEffectType.unbreakable:
      return '${type.label} +${effect.magnitude.round()}/h';
    case StatusEffectType.miasma:
      return 'Miasma +${effect.magnitude.round()} Poison';
    // Two parts, each used once: say which are left.
    case StatusEffectType.shadowstep:
      final parts = [
        if (effect.stacks >= 2) 'next hit −50%',
        if (effect.magnitude > 0) '+${_pct(effect.magnitude)} crit',
      ];
      return parts.isEmpty ? 'Shadowstep' : 'Shadowstep: ${parts.join(', ')}';
    case StatusEffectType.vanish:
      return effect.stacks >= 2
          ? 'Vanish: next attack misses'
          : 'Vanish: next hit −${_pct(effect.magnitude)}';
    default:
      return effectChipLabel(effect);
  }
}

// A marker on the player: "Payback 120", "Rigged: Tripwire", "Plague".
String playerMarkerLabel(CombatMarker marker) {
  switch (marker.markerType) {
    case CombatMarkerType.blessing:
      final blessing = ShrineBlessing.byName(marker.refId);
      return '${blessing?.label ?? 'Blessed'}: ${blessing?.effect ?? ''}, '
          '${marker.stacks} ${marker.stacks == 1 ? 'fight' : 'fights'} left';
    case CombatMarkerType.payback:
      return 'Payback ${marker.stacks} banked';
    case CombatMarkerType.relentless:
      return 'Relentless +${marker.stacks}%';
    case CombatMarkerType.undyingSpent:
      return 'Undying Rage used';
    default:
      return markerChipLabel(marker);
  }
}

// When a timed player marker ends (Plague), else null.
DateTime? playerMarkerEnd(CombatMarker marker) =>
    marker.markerType == CombatMarkerType.plague && marker.setAt != null
        ? marker.setAt!.add(Duration(hours: marker.stacks))
        : null;

String? _left(DateTime? end, DateTime now) {
  if (end == null) return null;
  final left = end.difference(now);
  return DataFormatters.formatCountdown(left.isNegative ? Duration.zero : left);
}

/// The player sheet's "On you" section in a fight: Yours, Active now and
/// From enemies, each a row of chips that explain themselves on tap.
class PlayerEffectsSection extends StatelessWidget {
  const PlayerEffectsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final combat = context.watch<CombatCubit>().state;
    final player = context.watch<PlayerCubit>().state;
    final character = player.character;
    final stats = player.playerCombatStats;
    if (character == null || stats == null) return const SizedBox.shrink();
    final now = Clock.now();
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);

    EffectChipItem statusItem(StatusEffectInstance effect) => EffectChipItem(
          label: playerStatusLabel(effect),
          time: _left(combat.playerStatusEnds[effect.effectType], now),
          color: statusSwatchColor(effect.effectType),
          glow: effect.isCharged,
          dim: effect.effectType.chargeable && !effect.isCharged,
          title: effect.effectType.label,
          description: playerStatusDescription(effect.effectType),
        );

    final yours = <EffectChipItem>[
      for (final effect in combat.playerStatuses)
        if (!isEnemyStatusOnPlayer(effect.effectType)) statusItem(effect),
      for (final marker in combat.playerMarkers)
        EffectChipItem(
          label: playerMarkerLabel(marker),
          time: _left(playerMarkerEnd(marker), now),
          color: markerSwatchColor(marker.markerType),
          title: marker.markerType.label,
          // A trick on you waits for the first attacker, not "its" attack.
          description: marker.markerType == CombatMarkerType.rigged
              ? playerRiggedDescription(marker)
              : markerDescription(marker.markerType),
        ),
      // Running misc potions (C3), in their zone's colour.
      for (final row in combat.playerPotions)
        EffectChipItem(
          label: '${row.potion!.name}, '
              '${row.fightsLeft} ${row.fightsLeft == 1 ? 'fight' : 'fights'} left',
          color: zoneColors[row.potion!.zoneId],
          title: '${row.potion!.name} · Lv${row.level}',
          description: '${row.potion!.describeAt(row.level)}. It counts down '
              'as each fight is won, and ends with the quest.',
        ),
    ];
    final fromEnemies = [
      for (final effect in combat.playerStatuses)
        if (isEnemyStatusOnPlayer(effect.effectType)) statusItem(effect),
    ];

    final living = combat.enemies.where((e) => e.currentHealth > 0);
    bool anyHas(StatusEffectType type) =>
        living.any((e) => (combat.enemyStatuses[e.id] ?? const [])
            .any((s) => s.effectType == type));
    final active = activePassives(
      stats: stats.statModifierStats,
      currentHealth: character.currentHealth,
      maxHealth: stats.maxHealth,
      rage: player.warriorRage?.rage ?? 0,
      fireMotes: player.mageMotes?.fireMotes ?? 0,
      iceMotes: player.mageMotes?.iceMotes ?? 0,
      shadowFullSince: player.rogueShadow == null
          ? null
          : ShadowService.settle(player.rogueShadow!, now).fullSince,
      shielded: combat.playerStatuses.any(
          (s) => s.effectType == StatusEffectType.shield && s.magnitude > 0),
      burningEnemies: living
          .where((e) => (combat.enemyStatuses[e.id] ?? const [])
              .any((s) => s.effectType == StatusEffectType.burn))
          .length,
      anyEnemyControlled:
          anyHas(StatusEffectType.slow) || anyHas(StatusEffectType.freeze),
      now: now,
    );
    final activeItems = [
      for (final passive in active)
        EffectChipItem(
            label: passive.label,
            color: passive.color,
            title: passive.label,
            description: passive.description),
    ];

    Widget group(String title, List<EffectChipItem> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Text(title, style: QvType.small.copyWith(color: muted)),
            ),
            QvEffectChips(items: items),
          ],
        );

    if (yours.isEmpty && activeItems.isEmpty && fromEnemies.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Text('Nothing on you right now.',
            style: QvType.small.copyWith(color: muted)),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (yours.isNotEmpty) group('Yours', yours),
        if (activeItems.isNotEmpty) group('Active now', activeItems),
        if (fromEnemies.isNotEmpty) group('From enemies', fromEnemies),
      ],
    );
  }
}
