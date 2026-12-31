import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/backup_service.dart';
import 'package:questvale/sync/sign_out.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

enum AccountStatus { idle, signingIn, backingUp, signingOut }

class AccountState extends Equatable {
  // False when this build has no Firebase config.
  final bool available;
  final SignedInAccount? account;
  final AccountStatus status;
  // A one-off message for a toast (what the sign-in did, or what failed).
  final String? message;
  // When each character's latest backup reached the account.
  final Map<String, DateTime> backedUpAt;
  // The last backup pass couldn't upload something (offline, say).
  final bool lastBackupFailed;
  // Set once to show the one-off "Back up your progress?" nudge.
  final bool showNudge;

  const AccountState({
    this.available = false,
    this.account,
    this.status = AccountStatus.idle,
    this.message,
    this.backedUpAt = const {},
    this.lastBackupFailed = false,
    this.showNudge = false,
  });

  bool get signedIn => account != null;

  AccountState copyWith({
    SignedInAccount? Function()? account,
    AccountStatus? status,
    String? Function()? message,
    Map<String, DateTime>? backedUpAt,
    bool? lastBackupFailed,
    bool? showNudge,
  }) =>
      AccountState(
        available: available,
        account: account == null ? this.account : account(),
        status: status ?? this.status,
        message: message == null ? this.message : message(),
        backedUpAt: backedUpAt ?? this.backedUpAt,
        lastBackupFailed: lastBackupFailed ?? this.lastBackupFailed,
        showNudge: showNudge ?? this.showNudge,
      );

  @override
  List<Object?> get props => [
        available,
        account?.uid,
        account?.email,
        status,
        message,
        backedUpAt,
        lastBackupFailed,
        showNudge,
      ];
}

// "Backed up 3 min ago": when [at] reached the account, from [now].
String backedUpLabel(DateTime at, {DateTime? now}) {
  final ago = (now ?? DateTime.now()).difference(at);
  if (ago.inMinutes < 1) return 'Backed up just now';
  if (ago.inHours < 1) return 'Backed up ${ago.inMinutes} min ago';
  if (ago.inDays < 1) return 'Backed up ${ago.inHours} h ago';
  if (ago.inDays == 1) return 'Backed up yesterday';
  return 'Backed up ${ago.inDays} days ago';
}

// What a sign-out would lose, checked after a last backup attempt.
class SignOutCheck {
  // Held real characters whose latest progress isn't in the account, plus
  // deleted characters the account still has.
  final bool wouldLoseProgress;

  const SignOutCheck({required this.wouldLoseProgress});
}

// The Account section's sign-in, backups and sign-out (vault: Cloud Sync; Accounts and Data
// Ownership, "Sign-in is optional", "First sign-in"). Signing in runs the
// first sign-in merge; if the app stopped part-way through one, it runs
// again on the next launch, which is safe: characters already in the
// account with the same data are left alone.
class AccountCubit extends Cubit<AccountState> {
  final Database db;
  final AccountService accountService;
  final CloudBackend? backend;
  final SnapshotRestorer? restorer;
  // Called after characters arrived from the account, so the character
  // list reloads.
  final Future<void> Function() onCharactersChanged;
  // Called after sign-out removed the account's characters, with what each
  // removal needs cancelled.
  final Future<void> Function(List<CharacterDeletion>) onSignedOut;
  // Where the safety copy goes before characters are written; null skips
  // it (tests).
  final Future<String?> Function() safetyCopyPath;

  AccountCubit({
    required this.db,
    required this.accountService,
    required this.backend,
    required this.onCharactersChanged,
    Future<void> Function(List<CharacterDeletion>)? onSignedOut,
    this.restorer,
    Future<String?> Function()? safetyCopyPath,
  })  : safetyCopyPath = safetyCopyPath ?? SafetyCopy.defaultPath,
        onSignedOut = onSignedOut ?? ((_) async {}),
        super(AccountState(available: accountService.available)) {
    _resume();
  }

  SyncRepository get _repo => SyncRepository(db: db);
  BackupService? get _backups =>
      backend == null ? null : BackupService(db: db, backend: backend!);

  Future<void> _resume() async {
    final account = accountService.current;
    if (account == null) return;
    emit(state.copyWith(account: () => account));
    if (await _repo.getAccountUid() != account.uid) {
      await _merge(account);
    } else {
      await _refreshBackedUpAt();
    }
  }

  Future<void> _refreshBackedUpAt() async {
    final all = await _repo.getAllCharacterSync();
    if (isClosed) return;
    emit(state.copyWith(backedUpAt: {
      for (final e in all.entries)
        if (e.value.lastUploadedAt != null) e.key: e.value.lastUploadedAt!,
    }));
  }

  Future<void>? _running;

  // Uploads every held real character that changed (vault: Cloud Sync,
  // "Backups"). Runs one pass at a time; a call while one runs waits for
  // it. Signed out, or mid sign-in or sign-out, it does nothing.
  Future<void> backupNow() {
    final running = _running;
    if (running != null) return running;
    final pass = _backupPass();
    _running = pass;
    return pass.whenComplete(() => _running = null);
  }

  Future<void> _backupPass() async {
    final backups = _backups;
    if (backups == null || !state.signedIn) return;
    if (state.status != AccountStatus.idle) return;
    emit(state.copyWith(status: AccountStatus.backingUp));
    BackupResult result;
    try {
      result = await backups.backupChanged();
    } catch (_) {
      result = const BackupResult(failed: ['?']);
    }
    await _refreshBackedUpAt();
    if (isClosed) return;
    emit(state.copyWith(
        status: AccountStatus.idle, lastBackupFailed: !result.ok));
  }

  // A real character was deleted: take it out of the account too.
  Future<void> characterDeleted(String characterId) async {
    if (!state.signedIn) return;
    await _backups?.deleteFromAccount(characterId);
  }

  // Before sign-out: one last backup, then whether anything would be lost.
  Future<SignOutCheck> checkSignOut() async {
    await backupNow();
    final backups = _backups;
    if (backups == null) return const SignOutCheck(wouldLoseProgress: false);
    final unbacked = await backups.unbackedCharacters();
    final pending = await _repo.getPendingCloudDeletes();
    debugPrint('Sign-out check: unbacked $unbacked, pending deletes '
        '$pending, last backup failed ${state.lastBackupFailed}');
    return SignOutCheck(
        wouldLoseProgress: unbacked.isNotEmpty || pending.isNotEmpty);
  }

  // Signs out and clears the account's characters from the device (vault:
  // Accounts and Data Ownership, "Signing out clears the device").
  Future<void> signOut() async {
    if (!state.signedIn) return;
    await _running;
    emit(state.copyWith(status: AccountStatus.signingOut));
    final deletions = await SignOutCleaner(db: db)
        .run(safetyCopyPath: await safetyCopyPath());
    try {
      await accountService.signOut();
    } catch (_) {
      // The device is already cleared and unlinked; a stale Auth session
      // only means the next launch re-runs the first sign-in merge.
    }
    await onSignedOut(deletions);
    if (isClosed) return;
    emit(state.copyWith(
        account: () => null,
        status: AccountStatus.idle,
        backedUpAt: const {},
        lastBackupFailed: false,
        message: () => 'Signed out'));
  }

  // A real character cleared a quest: the moment with something to lose,
  // for the one-off nudge (vault: Cloud Sync, "Build calls").
  Future<void> questCleared({required bool isTest}) async {
    if (isTest || !state.available || state.signedIn) return;
    if (await _repo.getBackupNudgeShown()) return;
    await _repo.setBackupNudgeShown();
    if (isClosed) return;
    emit(state.copyWith(showNudge: true));
  }

  void nudgeShown() => emit(state.copyWith(showNudge: false));

  Future<void> signIn(SignInProvider provider) async {
    if (!state.available || state.status != AccountStatus.idle) return;
    emit(state.copyWith(status: AccountStatus.signingIn, message: () => null));
    try {
      final account = await accountService.signIn(provider);
      emit(state.copyWith(account: () => account));
      await _merge(account);
    } on SignInCancelled {
      emit(state.copyWith(status: AccountStatus.idle));
    } catch (e) {
      emit(state.copyWith(
          status: AccountStatus.idle,
          message: () => 'Sign-in failed. Check your connection and try '
              'again.'));
    }
  }

  Future<void> _merge(SignedInAccount account) async {
    emit(state.copyWith(status: AccountStatus.signingIn));
    try {
      final result = await FirstSignIn(
        db: db,
        backend: backend!,
        restorer: restorer,
        safetyCopyPath: await safetyCopyPath(),
      ).run(account.uid);
      if (result.downloaded.isNotEmpty) await onCharactersChanged();
      await _refreshBackedUpAt();
      emit(state.copyWith(
          status: AccountStatus.idle, message: () => summarise(result)));
    } catch (e) {
      emit(state.copyWith(
          status: AccountStatus.idle,
          message: () => 'Signed in, but the first backup didn\'t finish. '
              'It will try again next time you open the app.'));
    }
  }

  void clearMessage() => emit(state.copyWith(message: () => null));

  static String summarise(FirstSignInResult r) {
    String count(int n) => n == 1 ? '1 character' : '$n characters';
    final parts = <String>[
      if (r.uploaded.isNotEmpty) 'Backed up ${count(r.uploaded.length)}',
      if (r.downloaded.isNotEmpty)
        'Added ${count(r.downloaded.length)} from your account',
      if (r.needsUpdate.isNotEmpty)
        '${count(r.needsUpdate.length)} need${r.needsUpdate.length == 1 ? 's' : ''} '
            'an app update',
    ];
    return parts.isEmpty
        ? 'Signed in. Everything is backed up'
        : parts.join('. ');
  }
}
