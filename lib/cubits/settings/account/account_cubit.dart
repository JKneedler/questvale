import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/first_sign_in.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:questvale/sync/snapshot_restore.dart';
import 'package:sqflite/sqflite.dart';

enum AccountStatus { idle, signingIn }

class AccountState extends Equatable {
  // False when this build has no Firebase config.
  final bool available;
  final SignedInAccount? account;
  final AccountStatus status;
  // A one-off message for a toast (what the sign-in did, or what failed).
  final String? message;

  const AccountState({
    this.available = false,
    this.account,
    this.status = AccountStatus.idle,
    this.message,
  });

  bool get signedIn => account != null;

  AccountState copyWith({
    SignedInAccount? Function()? account,
    AccountStatus? status,
    String? Function()? message,
  }) =>
      AccountState(
        available: available,
        account: account == null ? this.account : account(),
        status: status ?? this.status,
        message: message == null ? this.message : message(),
      );

  @override
  List<Object?> get props =>
      [available, account?.uid, account?.email, status, message];
}

// The Account section's sign-in (vault: Cloud Sync; Accounts and Data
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
  // Where the safety copy goes before characters are written; null skips
  // it (tests).
  final Future<String?> Function() safetyCopyPath;

  AccountCubit({
    required this.db,
    required this.accountService,
    required this.backend,
    required this.onCharactersChanged,
    this.restorer,
    Future<String?> Function()? safetyCopyPath,
  })  : safetyCopyPath = safetyCopyPath ?? SafetyCopy.defaultPath,
        super(AccountState(available: accountService.available)) {
    _resume();
  }

  SyncRepository get _repo => SyncRepository(db: db);

  Future<void> _resume() async {
    final account = accountService.current;
    if (account == null) return;
    emit(state.copyWith(account: () => account));
    if (await _repo.getAccountUid() != account.uid) {
      await _merge(account);
    }
  }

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
