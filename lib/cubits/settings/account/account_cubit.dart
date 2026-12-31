import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/backup_service.dart';
import 'package:questvale/sync/sign_out.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/delete_account.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/hold_service.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

enum AccountStatus {
  idle,
  signingIn,
  backingUp,
  signingOut,
  takingOver,
  deletingAccount
}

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
  // Account characters from a newer app version, shown locked on the
  // select page (vault: Cloud Sync, "DB versions").
  final List<CloudCharacter> needsUpdate;

  const AccountState({
    this.available = false,
    this.account,
    this.status = AccountStatus.idle,
    this.message,
    this.backedUpAt = const {},
    this.lastBackupFailed = false,
    this.showNudge = false,
    this.needsUpdate = const [],
  });

  bool get signedIn => account != null;

  AccountState copyWith({
    SignedInAccount? Function()? account,
    AccountStatus? status,
    String? Function()? message,
    Map<String, DateTime>? backedUpAt,
    bool? lastBackupFailed,
    bool? showNudge,
    List<CloudCharacter>? needsUpdate,
  }) =>
      AccountState(
        available: available,
        account: account == null ? this.account : account(),
        status: status ?? this.status,
        message: message == null ? this.message : message(),
        backedUpAt: backedUpAt ?? this.backedUpAt,
        lastBackupFailed: lastBackupFailed ?? this.lastBackupFailed,
        showNudge: showNudge ?? this.showNudge,
        needsUpdate: needsUpdate ?? this.needsUpdate,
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
        [for (final c in needsUpdate) c.id],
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

// "2:05 PM" today, "Dec 30, 2:05 PM" before.
String shortTime(DateTime at, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final sameDay =
      at.year == today.year && at.month == today.month && at.day == today.day;
  return sameDay
      ? DateFormat.jm().format(at)
      : DateFormat('MMM d,').add_jm().format(at);
}

// What the old device says when another one took a character over
// (vault: Cloud Sync, "Take-over").
String lostHoldMessage(LostHold lost, {DateTime? now}) {
  if (!lost.hadUnsavedProgress) {
    return '${lost.name} is being played on your other device';
  }
  final at = lost.lastBackupAt;
  return at == null
      ? 'Progress on ${lost.name} was replaced by your other device'
      : 'Progress on ${lost.name} since ${shortTime(at, now: now)} was '
          'replaced by your other device';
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
  // Called after a hold refresh changed this device's characters: some
  // taken over elsewhere, deleted by their holder, or newly arrived.
  final Future<void> Function(HoldRefresh) onHoldsChanged;
  // Called with characters this device now holds that came from the
  // account, so their upcoming reminders are scheduled here.
  final Future<void> Function(List<String>) onHeldArrived;
  // Where the safety copy goes before characters are written; null skips
  // it (tests).
  final Future<String?> Function() safetyCopyPath;

  AccountCubit({
    required this.db,
    required this.accountService,
    required this.backend,
    required this.onCharactersChanged,
    Future<void> Function(List<CharacterDeletion>)? onSignedOut,
    Future<void> Function(HoldRefresh)? onHoldsChanged,
    Future<void> Function(List<String>)? onHeldArrived,
    this.restorer,
    Future<String?> Function()? safetyCopyPath,
  })  : safetyCopyPath = safetyCopyPath ?? SafetyCopy.defaultPath,
        onSignedOut = onSignedOut ?? ((_) async {}),
        onHoldsChanged = onHoldsChanged ?? ((_) async {}),
        onHeldArrived = onHeldArrived ?? ((_) async {}),
        super(AccountState(available: accountService.available)) {
    _resume();
  }

  SyncRepository get _repo => SyncRepository(db: db);
  BackupService? get _backups =>
      backend == null ? null : BackupService(db: db, backend: backend!);

  Future<HoldService> _holds() async => HoldService(
        db: db,
        backend: backend!,
        restorer: restorer,
        safetyCopyPath: await safetyCopyPath(),
      );

  // Characters stamped "unsaved since" in the account, until uploaded.
  final _stamped = <String>{};

  Future<void> _resume() async {
    final account = await accountService.settled();
    if (account == null) {
      // Linked, but no sign-in: the account was deleted (on another
      // device) or its session is gone.
      if (accountService.available && await _repo.getAccountUid() != null) {
        await _accountGone();
      }
      return;
    }
    emit(state.copyWith(account: () => account));
    if (await _repo.getAccountUid() != account.uid) {
      await _merge(account);
    } else {
      await _refreshBackedUpAt();
      await syncNow();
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
  Future<void> backupNow() => _single(() => _backupPass(refresh: false));

  // Coming back to the app: first catch up with the account (characters
  // taken over, made or deleted on another device), then back up.
  Future<void> syncNow() => _single(() => _backupPass(refresh: true));

  // The account this device was linked to is gone: its characters become
  // this device's own again, unlocked and not backed up (vault: Cloud
  // Sync, "Delete my account").
  Future<void> _accountGone() async {
    final unlocked = await AccountDeleter.forgetAccount(db);
    await onCharactersChanged();
    if (unlocked.isNotEmpty) await onHeldArrived(unlocked);
    if (isClosed) return;
    emit(state.copyWith(
        account: () => null,
        status: AccountStatus.idle,
        backedUpAt: const {},
        lastBackupFailed: false,
        needsUpdate: const [],
        message: () => 'Your account is no longer signed in. Your '
            'characters stay on this device'));
  }

  // Delete my account (vault: Cloud Sync, "Delete my account"): Google
  // confirms who the player is, every backup and the sign-in are deleted,
  // and this device keeps its characters, unlocked. If it fails part-way
  // the player stays signed in and can try again.
  Future<void> deleteAccount() async {
    final account = state.account;
    if (backend == null || account == null) return;
    await _running;
    if (state.status != AccountStatus.idle) return;
    emit(state.copyWith(
        status: AccountStatus.deletingAccount, message: () => null));
    try {
      await accountService.reauthenticate();
    } on SignInCancelled {
      emit(state.copyWith(status: AccountStatus.idle));
      return;
    } catch (e) {
      debugPrint('Re-authentication failed: $e');
      emit(state.copyWith(
          status: AccountStatus.idle,
          message: () => 'Couldn\'t confirm it\'s you. Check your '
              'connection and try again.'));
      return;
    }
    List<String> unlocked;
    try {
      unlocked = await AccountDeleter(
        db: db,
        backend: backend!,
        restorer: restorer,
        safetyCopyPath: await safetyCopyPath(),
      ).deleteCloud(account.uid);
      await accountService.deleteAccount();
    } catch (e) {
      debugPrint('Account deletion failed: $e');
      await onCharactersChanged();
      if (isClosed) return;
      emit(state.copyWith(
          status: AccountStatus.idle,
          message: () => 'Couldn\'t delete your account. Check your '
              'connection and try again.'));
      return;
    }
    final forgotten = await AccountDeleter.forgetAccount(db);
    _stamped.clear();
    await onCharactersChanged();
    final arrived = {...unlocked, ...forgotten}.toList();
    if (arrived.isNotEmpty) await onHeldArrived(arrived);
    if (isClosed) return;
    emit(state.copyWith(
        account: () => null,
        status: AccountStatus.idle,
        backedUpAt: const {},
        lastBackupFailed: false,
        needsUpdate: const [],
        message: () => 'Your account is deleted. Your characters stay on '
            'this device'));
  }

  Future<void> _single(Future<void> Function() run) {
    final running = _running;
    if (running != null) return running;
    final pass = run();
    _running = pass;
    return pass.whenComplete(() => _running = null);
  }

  Future<void> _backupPass({required bool refresh}) async {
    final backups = _backups;
    if (backups == null || !state.signedIn) return;
    if (state.status != AccountStatus.idle) return;
    if (refresh && accountService.current == null) {
      await _accountGone();
      return;
    }
    emit(state.copyWith(status: AccountStatus.backingUp));
    BackupResult result;
    try {
      if (refresh) await _refreshHolds();
      result = await backups.backupChanged();
      _stamped.removeAll(result.uploaded);
      // Another device took one over since the last refresh.
      if (result.holdLost.isNotEmpty) await _refreshHolds();
    } catch (_) {
      result = const BackupResult(failed: ['?']);
    }
    await _refreshBackedUpAt();
    if (isClosed) return;
    emit(state.copyWith(
        status: AccountStatus.idle, lastBackupFailed: !result.ok));
  }

  // Brings this device in line with the account's holds. Offline it does
  // nothing; the next pass tries again.
  Future<void> _refreshHolds() async {
    HoldRefresh refresh;
    try {
      refresh = await (await _holds()).refresh();
    } catch (e) {
      debugPrint('Hold refresh failed: $e');
      return;
    }
    if (isClosed) return;
    emit(state.copyWith(needsUpdate: refresh.needsUpdate));
    if (refresh.lost.isNotEmpty) {
      emit(state.copyWith(
          message: () =>
              refresh.lost.map((l) => lostHoldMessage(l)).join('. ')));
    }
    if (refresh.changedCharacters) await onHoldsChanged(refresh);
    final held = <String>[];
    for (final id in refresh.added) {
      if ((await _repo.getCharacterSync(id)).held) held.add(id);
    }
    if (held.isNotEmpty) await onHeldArrived(held);
  }

  // Every minute while the app is open: stamps characters with progress
  // the account doesn't have yet, so a take-over elsewhere warns first
  // (vault: Cloud Sync, "Take-over").
  Future<void> stampUnsaved() async {
    if (backend == null || !state.signedIn) return;
    if (state.status != AccountStatus.idle) return;
    try {
      final lost = await (await _holds()).stampUnsaved(_stamped);
      if (lost.isNotEmpty) await syncNow();
    } catch (e) {
      debugPrint('Unsaved stamp failed: $e');
    }
  }

  // The take-over sheet's details. Throws when the account can't be
  // reached.
  Future<TakeOverInfo> takeOverInfo(String characterId) async =>
      (await _holds()).takeOverInfo(characterId);

  // Plays a character held elsewhere on this device (vault: Accounts and
  // Data Ownership, "Two devices"). True when it worked; the caller then
  // opens the character.
  Future<bool> takeOver(String characterId) async {
    if (backend == null || !state.signedIn) return false;
    await _running;
    emit(state.copyWith(status: AccountStatus.takingOver, message: () => null));
    try {
      await (await _holds()).takeOver(characterId);
      _stamped.remove(characterId);
      await onHeldArrived([characterId]);
      await _refreshBackedUpAt();
      if (isClosed) return true;
      emit(state.copyWith(status: AccountStatus.idle));
      return true;
    } catch (e) {
      debugPrint('Take-over failed: $e');
      if (isClosed) return false;
      emit(state.copyWith(
          status: AccountStatus.idle,
          message: () => e is SnapshotTooNewException
              ? 'Update Questvale to play this character on this device'
              : 'Couldn\'t reach your account. Check your connection and '
                  'try again.'));
      return false;
    }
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
        needsUpdate: const [],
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
      final held = <String>[];
      for (final id in result.downloaded) {
        if ((await _repo.getCharacterSync(id)).held) held.add(id);
      }
      if (held.isNotEmpty) await onHeldArrived(held);
      await _refreshBackedUpAt();
      emit(state.copyWith(
          status: AccountStatus.idle, message: () => summarise(result)));
      // Claims what nobody holds and lists what needs an app update.
      await syncNow();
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
