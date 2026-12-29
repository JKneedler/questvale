import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/home/nav_aware_modal_sheet.dart';
import 'package:questvale/data/models/equipment.dart';
import 'package:questvale/data/models/rune.dart';
import 'package:questvale/services/rune_service.dart';
import 'package:questvale/widgets/qv_rune.dart';
import 'package:sqflite/sqflite.dart';

// One socket of an item (vault: Runes/Overview, "Socketing" and
// "Unsocketing"): pick a rune of the socket's family from the bag, swap
// the one there, or take it out. All free, at any level. Resolves to true
// when something changed.
Future<bool> showRuneSocketSheet(
  BuildContext context, {
  required Equipment equipment,
  required int socketIndex,
}) async {
  final db = context.read<Database>();
  final changed = await showNavAwareModalSheet<bool>(
    context,
    builder: (context) => _RuneSocketSheet(
      service: RuneService(db: db),
      equipment: equipment,
      socketIndex: socketIndex,
    ),
  );
  return changed ?? false;
}

class _RuneSocketSheet extends StatefulWidget {
  final RuneService service;
  final Equipment equipment;
  final int socketIndex;

  const _RuneSocketSheet({
    required this.service,
    required this.equipment,
    required this.socketIndex,
  });

  @override
  State<_RuneSocketSheet> createState() => _RuneSocketSheetState();
}

class _RuneSocketSheetState extends State<_RuneSocketSheet> {
  List<Rune>? _bag;

  RuneFamily get _family =>
      RuneSockets.of(widget.equipment)[widget.socketIndex];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final runes = await widget.service.bagRunes(widget.equipment.characterId);
    if (!mounted) return;
    setState(() => _bag = sortedRunes([
          for (final rune in runes)
            if (rune.family == _family) rune,
        ]));
  }

  Future<void> _socket(Rune rune) async {
    await widget.service.socket(rune, widget.equipment, widget.socketIndex);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _takeOut(Rune rune) async {
    await widget.service.unsocket(rune);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final current = widget.equipment.runeIn(widget.socketIndex);
    final bag = _bag;
    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );
    return QvBackground(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QvSheetHeader(
                title: '${_family.displayName} socket',
                leading: QvRuneIcon(family: _family, size: 28),
              ),
              if (current != null) ...[
                label('In this socket'),
                QvPixelBox(
                  style: QvPixelStyle.standard.withRadius(5),
                  colors: theme.wellColors,
                  kind: QvPixelBoxKind.inset,
                  child: RuneRow(
                    rune: current,
                    // Inside a well a button takes the card colour.
                    trailing: QvButton(
                      height: 40,
                      buttonColor: ButtonColor.surfaceContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      onTap: () => _takeOut(current),
                      child: Center(
                        child: Text('Take out',
                            style: QvType.body
                                .copyWith(color: colorScheme.onSurface)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              label(current == null ? 'Socket a rune' : 'Swap for'),
              if (bag == null)
                const SizedBox(height: 48)
              else if (bag.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text(
                    'No ${_family.displayName} runes in your bag.',
                    style: QvType.body.copyWith(color: colorScheme.onSurface),
                  ),
                )
              else
                Flexible(
                  child: QvPixelBox(
                    style: QvPixelStyle.standard.withRadius(5),
                    colors: theme.wellColors,
                    kind: QvPixelBoxKind.inset,
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: bag.length,
                      separatorBuilder: (_, __) => const RuneRowDivider(),
                      itemBuilder: (context, i) => RuneRow(
                        rune: bag[i],
                        onTap: () => _socket(bag[i]),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
