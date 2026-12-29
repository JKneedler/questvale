import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/helpers/game_icons.dart';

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
