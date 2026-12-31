import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/hold_service.dart';

// The sheets of the Account section's sign-in, backup and sign-out (vault:
// Cloud Sync; Accounts and Data Ownership, "Identity and Sign-in").

Future<void> _show(BuildContext context, Widget sheet) {
  final cubit = context.read<AccountCubit>();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    useRootNavigator: true,
    builder: (_) => BlocProvider.value(value: cubit, child: sheet),
  );
}

// "Back up your progress": Google sign-in for now (vault: Cloud Sync,
// "Sign-in"). As the one-off nudge it asks, and offers "Not now".
Future<void> showSignInSheet(BuildContext context, {bool nudge = false}) =>
    _show(context, _SignInSheet(nudge: nudge));

// The signed-in account: back up now, or sign out.
Future<void> showAccountSheet(BuildContext context) =>
    _show(context, const _AccountSheet());

class _Shell extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Shell({required this.title, required this.children});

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
              QvSheetHeader(title: title),
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                children[i],
              ],
            ],
          ),
        ),
      );
}

Widget _button(BuildContext context, String label, VoidCallback onTap,
    {bool destructive = false}) {
  final colorScheme = Theme.of(context).colorScheme;
  return QvButton(
    height: 48,
    buttonColor: ButtonColor.surface,
    onTap: onTap,
    child: Center(
      child: Text(label,
          style: QvType.body.copyWith(
              color: destructive ? colorScheme.error : colorScheme.onSurface)),
    ),
  );
}

class _SignInSheet extends StatelessWidget {
  final bool nudge;

  const _SignInSheet({required this.nudge});

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
    return _Shell(
      title: nudge ? 'Back up your progress?' : 'Back up your progress',
      children: [
        Text(
          'Sign in to keep your characters safe in your account and play '
          'them on another device. Test characters stay on this device.',
          style: QvType.small.copyWith(color: muted),
        ),
        const SizedBox(height: 4),
        // Google only for now; Apple returns before an App Store release.
        _button(context, 'Sign in with Google', () {
          Navigator.of(context).pop();
          context.read<AccountCubit>().signIn(SignInProvider.google);
        }),
        if (nudge)
          _button(context, 'Not now', () => Navigator.of(context).pop()),
      ],
    );
  }
}

class _AccountSheet extends StatelessWidget {
  const _AccountSheet();

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);
    final account = context.watch<AccountCubit>().state.account;
    return _Shell(
      title: 'Account',
      children: [
        if (account?.email != null)
          Text(account!.email!, style: QvType.small.copyWith(color: muted)),
        const SizedBox(height: 4),
        _button(context, 'Back up now', () {
          Navigator.of(context).pop();
          context.read<AccountCubit>().backupNow();
        }),
        _button(context, 'Sign out', () async {
          final cubit = context.read<AccountCubit>();
          final navigator = Navigator.of(context);
          final check = await cubit.checkSignOut();
          if (!navigator.mounted) return;
          navigator.pop();
          // This sheet is gone now; the modal hangs off the root navigator.
          confirmSignOut(navigator.context, cubit, check);
        }, destructive: true),
        _button(context, 'Delete my account', () {
          final cubit = context.read<AccountCubit>();
          final navigator = Navigator.of(context);
          navigator.pop();
          confirmDeleteAccount(navigator.context, cubit);
        }, destructive: true),
      ],
    );
  }
}

// The sign-out confirmation. When everything is in the account it's a
// plain question; when progress would be lost it's the red warning, with
// its own wording and a "Sign out anyway" button so the two can't be
// mistaken (vault: Accounts and Data Ownership, "Signing out").
void confirmSignOut(
    BuildContext context, AccountCubit cubit, SignOutCheck check) {
  if (check.wouldLoseProgress) {
    QvConfirmationModal.showModal(
      context,
      title: 'Some progress hasn\'t been backed up and will be lost',
      description: 'The latest backup didn\'t reach your account. Signing '
          'out now removes your characters from this device without it. '
          'Cancel, get a connection, and try again to keep everything.',
      confirmLabel: 'Sign out anyway',
      destructive: true,
      onConfirm: cubit.signOut,
    );
    return;
  }
  QvConfirmationModal.showModal(
    context,
    title: 'Sign out?',
    description: 'Everything is backed up. Your characters stay in your '
        'account and leave this device until you sign in again. Test '
        'characters stay here.',
    confirmLabel: 'Sign out',
    onConfirm: cubit.signOut,
  );
}

// "{name} is being played on your other device. Play it here?" (vault:
// Accounts and Data Ownership, "Two devices"; Cloud Sync, "Take-over").
// Reads the account's record first: a red line warns when the other
// device has progress it hasn't backed up, and a character from a newer
// app can't be taken. [onTookOver] opens the character.
Future<void> showTakeOverSheet(BuildContext context,
        {required String characterId,
        required String name,
        required VoidCallback onTookOver}) =>
    _show(
        context,
        _TakeOverSheet(
            characterId: characterId, name: name, onTookOver: onTookOver));

class _TakeOverSheet extends StatefulWidget {
  final String characterId;
  final String name;
  final VoidCallback onTookOver;

  const _TakeOverSheet(
      {required this.characterId,
      required this.name,
      required this.onTookOver});

  @override
  State<_TakeOverSheet> createState() => _TakeOverSheetState();
}

class _TakeOverSheetState extends State<_TakeOverSheet> {
  late final Future<TakeOverInfo> _info =
      context.read<AccountCubit>().takeOverInfo(widget.characterId);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.7);
    return FutureBuilder<TakeOverInfo>(
      future: _info,
      builder: (context, snap) {
        final close =
            _button(context, 'Cancel', () => Navigator.of(context).pop());
        if (snap.connectionState != ConnectionState.done) {
          return _Shell(title: 'Play it here?', children: [
            const SizedBox(
                height: 64, child: Center(child: QvLoadingIndicator())),
            close,
          ]);
        }
        if (snap.hasError) {
          return _Shell(title: 'Can\'t reach your account', children: [
            Text(
              '${widget.name} is being played on your other device. '
              'Connect to the internet to play it here.',
              style: QvType.small.copyWith(color: muted),
            ),
            const SizedBox(height: 4),
            close,
          ]);
        }
        final info = snap.data!;
        if (info.needsUpdate) {
          return _Shell(title: 'Update Questvale', children: [
            Text(
              'Update Questvale to play ${widget.name} on this device.',
              style: QvType.small.copyWith(color: muted),
            ),
            const SizedBox(height: 4),
            close,
          ]);
        }
        final unsaved = info.unsavedSince;
        return _Shell(title: 'Play it here?', children: [
          Text(
            '${widget.name} is being played on your other device. Playing '
            'here brings its latest backup '
            '(${shortTime(info.record.uploadedAt)}) to this device, and '
            'the other device keeps a copy it can\'t play.',
            style: QvType.small.copyWith(color: muted),
          ),
          if (unsaved != null)
            Text(
              'Your other device has progress since ${shortTime(unsaved)} '
              'that hasn\'t been backed up. Playing here will lose it.',
              style: QvType.small.copyWith(color: colorScheme.error),
            ),
          const SizedBox(height: 4),
          _button(context, 'Play here', () async {
            final cubit = context.read<AccountCubit>();
            Navigator.of(context).pop();
            if (await cubit.takeOver(widget.characterId)) widget.onTookOver();
          }, destructive: unsaved != null),
          close,
        ]);
      },
    );
  }
}

// Delete my account (vault: Cloud Sync, "Delete my account"): red, and
// can't be undone. Google then asks the player to confirm who they are.
void confirmDeleteAccount(BuildContext context, AccountCubit cubit) {
  QvConfirmationModal.showModal(
    context,
    title: 'Delete your account?',
    description: 'This deletes your account and every backup in it, and '
        'can\'t be undone. The characters on this device stay here, '
        'without a backup. Your other devices keep their own copies.',
    confirmLabel: 'Delete account',
    destructive: true,
    onConfirm: cubit.deleteAccount,
  );
}
