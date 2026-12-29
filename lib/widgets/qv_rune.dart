import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/shared_enums.dart';

// A rune family's colour (vault: Runes/Overview, "Rune Families"): Power
// red, Vitality green, Focus purple, Fortune orange, Affinity blue.
extension RuneFamilyColor on RuneFamily {
  Color get color {
    switch (this) {
      case RuneFamily.power:
        return const Color(0xFFD9584F);
      case RuneFamily.vitality:
        return const Color(0xFF5DB35A);
      case RuneFamily.focus:
        return const Color(0xFF9B6BD6);
      case RuneFamily.fortune:
        return const Color(0xFFE8963A);
      case RuneFamily.affinity:
        return const Color(0xFF4A8FD9);
    }
  }
}

// The rune icon in its family's colour; faint when [filled] is false (an
// empty socket of that family).
class QvRuneIcon extends StatelessWidget {
  final RuneFamily family;
  final bool filled;
  final double size;

  const QvRuneIcon(
      {super.key, required this.family, this.filled = true, this.size = 12});

  @override
  Widget build(BuildContext context) => QvIcon(
        GameIcons.rune,
        size: size,
        color: filled ? family.color : family.color.withValues(alpha: 0.35),
      );
}

// A rune in a small raised tile, for rows and pickers.
class QvRuneTile extends StatelessWidget {
  final RuneFamily family;
  final bool filled;
  final double size;

  const QvRuneTile(
      {super.key, required this.family, this.filled = true, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    return SizedBox(
      width: size,
      height: size,
      child: QvPixelBox(
        style: QvPixelStyle.standard.withRadius(5),
        // Rune rows sit inside wells, so the tile steps back up to the card
        // colour (Bubble Style depth order).
        colors: theme.surfaceContainerColors,
        compact: true,
        child: Center(
          child: QvRuneIcon(family: family, filled: filled, size: size * 0.5),
        ),
      ),
    );
  }
}

// One socket on an item card: the socketed rune's line in its family's
// colour, or "Empty {Family} socket" faintly.
class QvRuneSocketLine extends StatelessWidget {
  final RuneFamily family;
  final Rune? rune;

  const QvRuneSocketLine({super.key, required this.family, this.rune});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final r = rune;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          QvRuneIcon(family: family, filled: r != null),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              r == null ? 'Empty ${family.displayName} socket' : r.valueString,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: QvType.small.copyWith(
                color: onSurface.withValues(alpha: r == null ? 0.4 : 0.6),
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Rarest first, then by line, so copies of one rune sit together.
List<Rune> sortedRunes(List<Rune> runes) => [...runes]..sort((a, b) {
    final byRarity = b.rarity.index.compareTo(a.rarity.index);
    if (byRarity != 0) return byRarity;
    return a.type.displayName.compareTo(b.type.displayName);
  });

// One rune as a row: its tile, its line, its rarity.
class RuneRow extends StatelessWidget {
  final Rune rune;
  final VoidCallback? onTap;
  final Widget? trailing;

  const RuneRow({super.key, required this.rune, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              QvRuneTile(family: rune.family),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(rune.valueString,
                        style: QvType.body.copyWith(
                            color: colorScheme.onSurface, height: 1.1)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                            width: 6,
                            height: 6,
                            color: rune.rarity.pixelColors.main),
                        const SizedBox(width: 5),
                        Text(
                          '${rarityLabel(rune.rarity)} · ${rune.family.displayName}',
                          style: QvType.small.copyWith(color: muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      ),
    );
  }
}

String rarityLabel(Rarity rarity) =>
    rarity.name[0].toUpperCase() + rarity.name.substring(1);

class RuneRowDivider extends StatelessWidget {
  const RuneRowDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(
        height: 2,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
      );
}
