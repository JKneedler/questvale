import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';

/// One status, marker or passive as a chip (vault: Combat Feedback,
/// "Statuses"): tapping it explains it.
class EffectChipItem {
  final String label;
  // Time left ("11h 20m"), shown after the label.
  final String? time;
  final Color? color;
  // Charged: the chip lights up. Spent: dimmed.
  final bool glow;
  final bool dim;
  // The name over the explanation ("Burn") and what it does.
  final String title;
  final String description;

  const EffectChipItem({
    required this.label,
    this.time,
    this.color,
    this.glow = false,
    this.dim = false,
    required this.title,
    required this.description,
  });
}

/// A wrap of effect chips. Tapping one opens its explanation in a well
/// under the chips; tapping it again (or another) closes or swaps it. One
/// open at a time.
class QvEffectChips extends StatefulWidget {
  final List<EffectChipItem> items;

  const QvEffectChips({super.key, required this.items});

  @override
  State<QvEffectChips> createState() => _QvEffectChipsState();
}

class _QvEffectChipsState extends State<QvEffectChips> {
  String? _open;

  String _keyOf(EffectChipItem item) => '${item.title}|${item.label}';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final open = widget.items.firstWhereOrNull((item) => _keyOf(item) == _open);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in widget.items)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(
                    () => _open = _open == _keyOf(item) ? null : _keyOf(item)),
                child: Padding(
                  // Taller tap target than the drawn chip.
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: QvInfoChip(
                    label: item.time == null
                        ? item.label
                        : '${item.label} · ${item.time}',
                    color: item.color,
                    glow: item.glow,
                    dim: item.dim && !item.glow,
                    raised: _open == _keyOf(item) && !item.glow,
                  ),
                ),
              ),
          ],
        ),
        if (open != null) ...[
          const SizedBox(height: 4),
          QvPixelBox(
            style: QvPixelStyle.standard.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(open.title,
                    style: QvType.body
                        .copyWith(color: colorScheme.onSurface, height: 1.1)),
                const SizedBox(height: 2),
                Text(open.description,
                    style: QvType.small.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                        height: 1.1)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
