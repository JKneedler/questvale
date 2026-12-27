import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/helpers/clock.dart';
import 'package:questvale/helpers/data_formatters.dart';
import 'package:questvale/services/time_skip_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';
import 'package:sqflite/sqflite.dart';

Future<void> showTimeSkipSheet(BuildContext context, String characterId) =>
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      useRootNavigator: true,
      builder: (_) => TimeSkipSheet(
        characterId: characterId,
        service: TimeSkipService(db: context.read<Database>()),
      ),
    );

/// Developer → Time skip (vault: Account Page, "Time skip"): moves a test
/// character's clock forward by a preset, or to the next thing due. Stays
/// open so skips can be repeated.
class TimeSkipSheet extends StatelessWidget {
  final String characterId;
  final TimeSkipService service;

  const TimeSkipSheet(
      {super.key, required this.characterId, required this.service});

  @override
  Widget build(BuildContext context) => QvBackground(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const QvSheetHeader(title: 'Time skip'),
              TimeSkipPanel(characterId: characterId, service: service),
            ],
          ),
        ),
      );
}

/// The time skip controls without a sheet around them, so the combat
/// editor's Time segment can show the same thing.
class TimeSkipPanel extends StatefulWidget {
  final String characterId;
  final TimeSkipService service;

  const TimeSkipPanel(
      {super.key, required this.characterId, required this.service});

  @override
  State<TimeSkipPanel> createState() => _TimeSkipPanelState();
}

class _TimeSkipPanelState extends State<TimeSkipPanel> {
  Duration? _nextEvent;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadNextEvent();
  }

  Future<void> _loadNextEvent() async {
    final next = await widget.service.nextEventFor(widget.characterId);
    if (mounted) setState(() => _nextEvent = next);
  }

  Future<void> _skip(Duration by) async {
    if (_busy) return;
    setState(() => _busy = true);
    final offset = await widget.service.skip(widget.characterId, by);
    if (!mounted) return;
    showMessageToast(
        context,
        offset == null
            ? 'Only a test character can skip time'
            : 'Skipped ${DataFormatters.formatSpan(by)}');
    // The pages reconcile on the skip; give them a moment before asking
    // what's next.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _loadNextEvent();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final next = _nextEvent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QvPixelBox(
          style: QvPixelStyle.standard,
          colors: theme.wellColors,
          kind: QvPixelBoxKind.inset,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Text(
            Clock.offset == Duration.zero
                ? 'This character is on the real clock.'
                : 'This character\'s clock is '
                    '${DataFormatters.formatSpan(Clock.offset)} ahead. '
                    'Skips only go forward.',
            style: QvType.small.copyWith(color: muted, height: 1.1),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in TimeSkipService.presets)
              QvButton(
                buttonColor: ButtonColor.surfaceContainer,
                darkened: _busy,
                onTap: _busy ? null : () => _skip(preset),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Text('+${DataFormatters.formatSpan(preset)}',
                    style: QvType.body.copyWith(color: colorScheme.onSurface)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        QvButton(
          width: double.infinity,
          height: 56,
          buttonColor: ButtonColor.primary,
          darkened: _busy || next == null,
          onTap: _busy || next == null ? null : () => _skip(next),
          child: Center(
            child: Text(
              next == null
                  ? 'Nothing scheduled'
                  : 'Next event · ${DataFormatters.formatSpan(next)}',
              style: QvType.body.copyWith(color: colorScheme.onPrimary),
            ),
          ),
        ),
      ],
    );
  }
}
