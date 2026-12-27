import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/character_select/active_character_state.dart';
import 'package:questvale/cubits/character_select/new_character_page.dart';
import 'package:questvale/data/models/character_summary.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';

/// The character select page (vault: Character Select): a card per
/// character in the order they were made, then a New character card.
/// Shown on a fresh install and from Account → Switch character.
class CharacterSelectPage extends StatelessWidget {
  const CharacterSelectPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      body: BlocBuilder<ActiveCharacterCubit, ActiveCharacterState>(
        builder: (context, state) => Column(
          children: [
            // No back button: this is the root page while it shows.
            const QvAppBar(title: 'Characters', leading: SizedBox(width: 60)),
            Expanded(
              child: QvFadingScrollable(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                  children: [
                    for (final character in state.characters) ...[
                      CharacterCard(
                        character: character,
                        lastPlayed: character.id == state.characterId,
                        onTap: () => context
                            .read<ActiveCharacterCubit>()
                            .play(character.id),
                      ),
                      const SizedBox(height: 10),
                    ],
                    NewCharacterCard(
                      count: state.realCount,
                      onTap: state.atCap
                          ? null
                          : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => BlocProvider.value(
                                    value: context.read<ActiveCharacterCubit>(),
                                    child: const NewCharacterPage(),
                                  ),
                                ),
                              ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CharacterCard extends StatelessWidget {
  final CharacterSummary character;
  final bool lastPlayed;
  final VoidCallback onTap;

  const CharacterCard({
    super.key,
    required this.character,
    required this.lastPlayed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeCubit>().state.theme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return QvButton(
      buttonColor: ButtonColor.surfaceContainer,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      child: Row(
        children: [
          QvPixelBox(
            style: QvPixelStyle.standard.withRadius(5),
            colors: theme.wellColors,
            kind: QvPixelBoxKind.inset,
            padding: const EdgeInsets.all(8),
            child: QvIcon(GameIcons.slotWeaponFor(character.characterClass),
                size: 32, color: colorScheme.onSurface),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  character.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1.1),
                ),
                Text(
                  '${character.characterClass.label} · Level ${character.level}',
                  style: QvType.small.copyWith(color: muted, height: 1.1),
                ),
                if (lastPlayed || character.inQuest || character.isTest) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (character.isTest) const QvInfoChip(label: 'Test'),
                      if (lastPlayed) const QvInfoChip(label: 'Last played'),
                      if (character.inQuest)
                        const QvInfoChip(label: 'In a quest'),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          QvIcon(QvIcons.chevronRight, color: muted, size: 12),
        ],
      ),
    );
  }
}

/// Opens the New character page; dimmed with the reason at the cap.
class NewCharacterCard extends StatelessWidget {
  final int count;
  final VoidCallback? onTap;

  const NewCharacterCard({super.key, required this.count, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final atCap = onTap == null;
    return Opacity(
      opacity: atCap ? 0.5 : 1,
      child: QvButton(
        buttonColor: ButtonColor.surfaceContainer,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              QvIcon(QvIcons.plus, size: 16, color: colorScheme.onSurface),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('New character',
                        style: QvType.body.copyWith(
                            color: colorScheme.onSurface, height: 1.1)),
                    if (atCap)
                      Text(
                        '$maxCharacters characters is the most you can have',
                        style: QvType.small.copyWith(color: muted, height: 1.1),
                      ),
                  ],
                ),
              ),
              Text('$count / $maxCharacters',
                  style: QvType.small.copyWith(color: muted)),
            ],
          ),
        ),
      ),
    );
  }
}
