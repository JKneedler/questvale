import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/ui_style/ui_style_cubit.dart';

/// Opts [child] into the UI style being previewed: the code-drawn pixel
/// boxes (via QvPixelStyleScope) and, for the Soft Bubble style, its
/// rounder cut of the pixel typeface. With Classic selected this changes
/// nothing.
///
/// Bottom sheets are separate routes, so each one needs its own scope —
/// they don't inherit the one around the page that opened them.
class UiStyleScope extends StatelessWidget {
  /// Jersey 15: the same pixel typeface as the rest of the app, in a
  /// rounder, heavier cut.
  static const bubbleFont = 'Pixel2';

  final Widget child;

  const UiStyleScope({super.key, required this.child});

  /// Whether the Soft Bubble layout is in effect at [context].
  static bool isBubble(BuildContext context) =>
      QvPixelStyleScope.of(context)?.bubbleLayout ?? false;

  @override
  Widget build(BuildContext context) {
    final style = context.watch<UiStyleCubit>().state;
    if (!(style?.bubbleLayout ?? false)) {
      return QvPixelStyleScope(style: style, child: child);
    }
    final theme = Theme.of(context);
    // Bubble has its own text colour per theme instead of tinting text
    // with the accent (see AppTheme.bubbleColorScheme).
    final colorScheme =
        context.watch<ThemeCubit>().state.theme.bubbleColorScheme;
    return QvPixelStyleScope(
      style: style,
      child: Theme(
        data: theme.copyWith(
            colorScheme: colorScheme,
            textTheme: theme.textTheme.apply(fontFamily: bubbleFont)),
        // A sheet's Material sits above this scope and has already set the
        // default text style, so the font has to be merged in here too.
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: bubbleFont),
          child: child,
        ),
      ),
    );
  }
}
