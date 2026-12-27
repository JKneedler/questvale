import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/combat_events/away_recap.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/helpers/data_formatters.dart';

/// The "While you were away" sheet (vault: Combat Feedback, "While You
/// Were Away"): totals first, then the changes. One tap anywhere closes
/// it. [onSeeLog] adds a "See full log" link (the combat log).
Future<void> showAwayRecapSheet(BuildContext context, AwayRecap recap,
        {VoidCallback? onSeeLog}) =>
    showQvPickerSheetModal(
      context,
      title: 'While you were away',
      body: AwayRecapBody(recap: recap, onSeeLog: onSeeLog),
    );

class AwayRecapBody extends StatelessWidget {
  final AwayRecap recap;
  final VoidCallback? onSeeLog;

  const AwayRecapBody({super.key, required this.recap, this.onSeeLog});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final span = recap.to.difference(recap.from);

    Widget section(String title, String? total, List<String> lines) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: QvType.body.copyWith(color: muted, height: 1)),
                  ),
                  if (total != null)
                    Text(total,
                        style: QvType.body
                            .copyWith(color: colorScheme.onSurface, height: 1)),
                ],
              ),
            ),
            if (lines.isNotEmpty) _LineWell(lines: lines),
          ],
        );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: QvFadingScrollable(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                  span.inMinutes < 1
                      ? 'Just now'
                      : 'Over ${DataFormatters.formatCountdown(span)}',
                  style: QvType.small.copyWith(color: muted, height: 1.1)),
            ),
            if (recap.took > 0 || recap.tookLines.isNotEmpty)
              section('You took', '${recap.took}', recap.tookLines),
            if (recap.dealt > 0 || recap.dealtLines.isNotEmpty)
              section('You dealt', '${recap.dealt}', recap.dealtLines),
            if (recap.changes.isNotEmpty)
              section('Changes', null, recap.changes),
            if (onSeeLog != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: GestureDetector(
                  onTap: () {
                    Navigator.of(context).pop();
                    onSeeLog!();
                  },
                  child: Center(
                    child: Text('See full log',
                        style: QvType.body
                            .copyWith(color: colorScheme.primary, height: 1)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LineWell extends StatelessWidget {
  final List<String> lines;

  const _LineWell({required this.lines});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    const style = QvPixelStyle.standard;
    return QvPixelBox(
      style: style.withRadius(5),
      colors: theme.wellColors,
      kind: QvPixelBoxKind.inset,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(line,
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1.1)),
            ),
        ],
      ),
    );
  }
}
