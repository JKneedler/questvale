import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

/// Shows a developer sheet, content-sized, over the whole app.
Future<void> showDevSheet(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => sheet,
    );

/// A developer sheet: the standard header, then [children]; scrolls when
/// taller than ~85% of the screen.
class DevSheetShell extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const DevSheetShell({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      child: QvBackground(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvSheetHeader(title: title),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A muted label above a group in a developer sheet.
class DevLabel extends StatelessWidget {
  final String text;

  const DevLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
        child: Text(text,
            style: QvType.body.copyWith(
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.6))),
      );
}

/// A small − value + control. Buttons outside [min]–[max] are dimmed.
/// [step] is how far one tap moves (clamped to the range).
/// Tap targets are 44pt even though the drawn buttons are smaller.
class DevStepper extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final String Function(int value)? label;
  final double valueWidth;
  final int step;

  const DevStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.label,
    this.valueWidth = 36,
    this.step = 1,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget button(String glyph, int target) {
      final to = target.clamp(min, max).toInt();
      final enabled = to != value && to >= min && to <= max;
      return SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: QvButton(
            width: 34,
            height: 34,
            padding: EdgeInsets.zero,
            buttonColor: ButtonColor.surface,
            darkened: !enabled,
            onTap: enabled ? () => onChanged(to) : null,
            child: Center(
              child: Text(glyph,
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1)),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button('-', value - step),
        SizedBox(
          width: valueWidth,
          child: Text(
            label?.call(value) ?? '$value',
            textAlign: TextAlign.center,
            style: QvType.body.copyWith(color: colorScheme.onSurface),
          ),
        ),
        button('+', value + step),
      ],
    );
  }
}

/// A raised well of rows split by thin lines, inside a developer sheet.
class DevWell extends StatelessWidget {
  final List<Widget> children;

  const DevWell({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeCubit>().state.theme;
    final line =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08);
    return QvPixelBox(
      style: QvPixelStyle.standard,
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  color: line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One choice in a developer sheet: Primary when chosen, dimmed when it
/// can't be picked.
class DevChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool enabled;
  final Color? swatch;
  final VoidCallback onTap;

  const DevChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    this.swatch,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textColor = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return Opacity(
      opacity: enabled || selected ? 1 : 0.4,
      child: QvButton(
        buttonColor:
            selected ? ButtonColor.primary : ButtonColor.surfaceContainer,
        onTap: enabled || selected ? onTap : null,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (swatch != null) ...[
              Container(width: 10, height: 10, color: swatch),
              const SizedBox(width: 6),
            ],
            Text(label, style: QvType.small.copyWith(color: textColor)),
          ],
        ),
      ),
    );
  }
}
