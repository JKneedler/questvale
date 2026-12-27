import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/settings/dev/preset_sheet.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/helpers/shared_enums.dart';
import 'package:questvale/services/character_creation_service.dart';
import 'package:questvale/services/dev_preset_service.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

/// The New character page (vault: Character Select): a name, a class
/// (classes not built yet are dimmed "Not ready yet") and one Primary
/// Create button pinned at the bottom. With [isTest] it makes a developer
/// test character instead (vault: Account Page, "Test characters").
class NewCharacterPage extends StatefulWidget {
  final bool isTest;

  const NewCharacterPage({super.key, this.isTest = false});

  @override
  State<NewCharacterPage> createState() => _NewCharacterPageState();
}

class _NewCharacterPageState extends State<NewCharacterPage> {
  String _name = '';
  CharacterClass _class = CharacterClass.playable.first;
  bool _creating = false;
  // Test characters only: the preset they start as (vault: Account Page,
  // "Presets").
  DevPreset _preset = DevPreset.fresh;

  Future<void> _create() async {
    if (_creating) return;
    setState(() => _creating = true);
    final navigator = Navigator.of(context);
    try {
      await context.read<ActiveCharacterCubit>().create(
            name: _name,
            characterClass: _class,
            themeId: context.read<ThemeCubit>().state.theme.id,
            isTest: widget.isTest,
            preset: widget.isTest ? _preset : null,
          );
      // The app's root has already switched to the new character; this
      // page is the only thing left on top of it.
      navigator.pop();
    } on CharacterCreationException catch (e) {
      if (!mounted) return;
      setState(() => _creating = false);
      showMessageToast(context, _blockMessage(e.block));
    }
  }

  String _blockMessage(CharacterCreationBlock block) {
    switch (block) {
      case CharacterCreationBlock.atCap:
        return widget.isTest
            ? '$maxTestCharacters test characters is the most you can have'
            : '$maxCharacters characters is the most you can have';
      case CharacterCreationBlock.emptyName:
        return 'Give your character a name';
      case CharacterCreationBlock.nameTooLong:
        return 'Names are up to $maxCharacterNameLength characters';
      case CharacterCreationBlock.classNotReady:
        return 'That class isn\'t ready yet';
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final tooLong = _name.trim().length > maxCharacterNameLength;
    final canCreate = _name.trim().isNotEmpty && !tooLong && !_creating;
    const style = QvPixelStyle.standard;
    final depth = (style.lip + style.shadow) * style.px;

    Widget label(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Text(text, style: QvType.body.copyWith(color: muted)),
        );

    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: Column(
        children: [
          QvAppBar(
            title: widget.isTest ? 'New test character' : 'New character',
            leading: const SizedBox(
              width: 60,
              child: Align(
                alignment: Alignment.centerLeft,
                child: QvSheetCloseButton(size: 40),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              children: [
                label('Name'),
                QvPixelBox(
                  style: style,
                  colors: theme.surfaceContainerColors,
                  padding: EdgeInsets.fromLTRB(14, 12, 14, 12 + depth),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 24),
                    child: QvTextField(
                      hint:
                          widget.isTest ? 'e.g. Test Mage' : 'e.g. Home, Work',
                      onChanged: (value) => setState(() => _name = value),
                      textInputAction: TextInputAction.done,
                    ),
                  ),
                ),
                if (tooLong)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    child: Text(
                      'Names are up to $maxCharacterNameLength characters',
                      style: QvType.small.copyWith(color: colorScheme.error),
                    ),
                  ),
                label('Class'),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final c in CharacterClass.values) ...[
                      if (c != CharacterClass.values.first)
                        const SizedBox(width: 8),
                      Expanded(
                        child: _ClassCard(
                          characterClass: c,
                          selected: c == _class,
                          onTap: c.isPlayable
                              ? () => setState(() => _class = c)
                              : null,
                        ),
                      ),
                    ],
                  ],
                ),
                if (widget.isTest) ...[
                  label('Start as'),
                  for (final preset in DevPreset.values) ...[
                    PresetOption(
                      preset: preset,
                      selected: preset == _preset,
                      onTap: () => setState(() => _preset = preset),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
                12, 8, 12, 12 + MediaQuery.of(context).padding.bottom),
            child: QvButton(
              width: double.infinity,
              height: 56,
              buttonColor: ButtonColor.primary,
              darkened: !canCreate,
              onTap: canCreate ? _create : null,
              child: Center(
                child: Text('Create',
                    style: QvType.title.copyWith(color: colorScheme.onPrimary)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One class to pick: its weapon art, name, and "Not ready yet" while the
/// class isn't built. The chosen one is in Primary.
class _ClassCard extends StatelessWidget {
  final CharacterClass characterClass;
  final bool selected;
  final VoidCallback? onTap;

  const _ClassCard({
    required this.characterClass,
    required this.selected,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ready = characterClass.isPlayable;
    final textColor = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return Opacity(
      opacity: ready ? 1 : 0.45,
      child: QvButton(
        buttonColor:
            selected ? ButtonColor.primary : ButtonColor.surfaceContainer,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(6, 12, 6, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QvIcon(GameIcons.slotWeaponFor(characterClass),
                size: 32, color: textColor),
            const SizedBox(height: 6),
            Text(characterClass.label,
                style: QvType.body.copyWith(color: textColor, height: 1.1)),
            const SizedBox(height: 6),
            ready
                ? const SizedBox(height: 24)
                : const QvInfoChip(label: 'Not ready yet'),
          ],
        ),
      ),
    );
  }
}
