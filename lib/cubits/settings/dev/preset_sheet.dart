import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/settings/dev/dev_widgets.dart';
import 'package:questvale/cubits/settings/settings_cubit.dart';
import 'package:questvale/services/dev_preset_service.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

/// Developer → Apply preset (vault: Account Page, "Presets"): one tap sets
/// this test character's level, skills, gear and free casting. Its old
/// skills and gear are replaced.
class PresetSheet extends StatefulWidget {
  const PresetSheet({super.key});

  @override
  State<PresetSheet> createState() => _PresetSheetState();
}

class _PresetSheetState extends State<PresetSheet> {
  bool _busy = false;

  Future<void> _apply(DevPreset preset) async {
    if (_busy) return;
    setState(() => _busy = true);
    final done = await context.read<SettingsCubit>().applyPreset(preset);
    if (!mounted) return;
    Navigator.of(context).pop();
    showMessageToast(context,
        done ? '${preset.label} preset applied' : 'Only on a test character');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return DevSheetShell(
      title: 'Apply preset',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Replaces this character\'s level, skills and gear.',
            style: QvType.small.copyWith(color: muted, height: 1.1),
          ),
        ),
        for (final preset in DevPreset.values) ...[
          PresetOption(
            preset: preset,
            enabled: !_busy,
            onTap: () => _apply(preset),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// One preset as a raised card: its name, then what it sets up.
class PresetOption extends StatelessWidget {
  final DevPreset preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const PresetOption({
    super.key,
    required this.preset,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final text = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return QvButton(
      width: double.infinity,
      buttonColor:
          selected ? ButtonColor.primary : ButtonColor.surfaceContainer,
      darkened: !enabled,
      onTap: enabled ? onTap : null,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(preset.label, style: QvType.body.copyWith(color: text)),
          Text(preset.description,
              style: QvType.small
                  .copyWith(color: text.withValues(alpha: 0.7), height: 1.1)),
        ],
      ),
    );
  }
}
