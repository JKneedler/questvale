import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/character_select/active_character_state.dart';
import 'package:questvale/cubits/character_select/new_character_page.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/cubits/settings/account/account_sheets.dart';
import 'package:questvale/data/models/character_summary.dart';
import 'package:questvale/helpers/constants.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/widgets/qv_enemy_info_modal.dart';
import 'package:questvale/widgets/qv_message_toast.dart';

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
      // The sign-in result ("Added 2 characters from your account").
      body: BlocListener<AccountCubit, AccountState>(
        listenWhen: (a, b) => b.message != null && a.message != b.message,
        listener: (context, state) {
          showMessageToast(context, state.message!);
          context.read<AccountCubit>().clearMessage();
        },
        child: BlocBuilder<ActiveCharacterCubit, ActiveCharacterState>(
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
                          onTap: () => _open(context, character),
                        ),
                        const SizedBox(height: 10),
                      ],
                      // From a newer app: shown, locked (vault: Cloud
                      // Sync, "DB versions").
                      for (final locked in context
                          .watch<AccountCubit>()
                          .state
                          .needsUpdate) ...[
                        _NeedsUpdateCard(name: locked.name),
                        const SizedBox(height: 10),
                      ],
                      NewCharacterCard(
                        count: state.realCount,
                        onTap: state.atCap
                            ? null
                            : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => BlocProvider.value(
                                      value:
                                          context.read<ActiveCharacterCubit>(),
                                      child: const NewCharacterPage(),
                                    ),
                                  ),
                                ),
                      ),
                      // With no account, the way back to characters kept in
                      // one (after sign-out, or on a new device), without
                      // making a character first.
                      const _SignInCard(),
                    ],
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

/// A character another device holds asks to be taken over first (vault:
/// Accounts and Data Ownership, "Two devices").
void _open(BuildContext context, CharacterSummary character) {
  final active = context.read<ActiveCharacterCubit>();
  if (!character.heldElsewhere) {
    active.play(character.id);
    return;
  }
  showTakeOverSheet(context,
      characterId: character.id,
      name: character.name,
      onTookOver: () => active.play(character.id));
}

/// An account character this version of the app can't open.
class _NeedsUpdateCard extends StatelessWidget {
  final String name;

  const _NeedsUpdateCard({required this.name});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    return Opacity(
      opacity: 0.5,
      child: QvButton(
        buttonColor: ButtonColor.surfaceContainer,
        onTap: () => showMessageToast(
            context, 'Update Questvale to play $name on this device'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: QvType.body
                      .copyWith(color: colorScheme.onSurface, height: 1.1)),
              Text('Update Questvale to play on this device',
                  style: QvType.small.copyWith(color: muted, height: 1.1)),
            ],
          ),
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
                if (lastPlayed ||
                    character.inQuest ||
                    character.isTest ||
                    character.heldElsewhere) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (character.isTest) const QvInfoChip(label: 'Test'),
                      if (character.heldElsewhere)
                        const QvInfoChip(label: 'On your other device'),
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

/// "Sign in to restore your characters": on the select page while signed
/// out (vault: Cloud Sync, "Build calls"). Hidden without Firebase or once
/// signed in.
class _SignInCard extends StatelessWidget {
  const _SignInCard();

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AccountCubit>().state;
    if (!account.available || account.signedIn) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.6);
    final busy = account.status != AccountStatus.idle;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: QvButton(
        buttonColor: ButtonColor.surfaceContainer,
        onTap: busy ? null : () => showSignInSheet(context),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              QvIcon(GameIcons.navPerson,
                  size: 16, color: colorScheme.onSurface),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(busy ? 'Signing in\u2026' : 'Sign in',
                        style: QvType.body.copyWith(
                            color: colorScheme.onSurface, height: 1.1)),
                    Text('Restore the characters in your account',
                        style:
                            QvType.small.copyWith(color: muted, height: 1.1)),
                  ],
                ),
              ),
              if (busy)
                const QvLoadingIndicator()
              else
                QvIcon(QvIcons.chevronRight, color: muted, size: 12),
            ],
          ),
        ),
      ),
    );
  }
}
