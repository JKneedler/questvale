import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/settings/account/account_cubit.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
import 'package:questvale/sync/account/account_service.dart';
import 'package:questvale/sync/auto_backup.dart';
import 'package:questvale/sync/cloud/cloud_backend.dart';
import 'package:questvale/sync/cloud/firebase_cloud_backend.dart';
import 'package:provider/provider.dart';
import 'package:questvale/helpers/game_icons.dart';
import 'package:questvale/cubits/character_select/active_character_cubit.dart';
import 'package:questvale/cubits/character_select/active_character_state.dart';
import 'package:questvale/cubits/character_select/character_select_page.dart';
import 'package:questvale/cubits/home/home_page.dart';
import 'package:questvale/cubits/theme/character_theme_persistence.dart';
import 'package:questvale/data/questvale_db.dart';
import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/services/notification_service.dart';
import 'package:sqflite/sqflite.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final Database dbConn = await QuestvaleDB.initializeDB();
  await NotificationService().init();
  // Sign-in and backup only when this build has its Firebase config
  // (vault: Cloud Sync); otherwise the app is device only, as before.
  final firebaseReady = await initFirebase();

  runApp(MyApp(
    questvaleDB: dbConn,
    accountService: FirebaseAccountService(available: firebaseReady),
    cloudBackend: firebaseReady ? FirebaseCloudBackend() : null,
  ));
}

class MyApp extends StatelessWidget {
  final Database questvaleDB;
  final AccountService accountService;
  final CloudBackend? cloudBackend;

  const MyApp({
    super.key,
    required this.questvaleDB,
    required this.accountService,
    required this.cloudBackend,
  });

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    // Decoded up front, so an icon never appears a frame after its button.
    for (final icon in [...QvIcons.all, ...GameIcons.all]) {
      precacheImage(icon.image, context);
    }
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => ActiveCharacterCubit(db: questvaleDB),
        ),
        BlocProvider(
          create: (_) => DeveloperModeCubit(db: questvaleDB),
        ),
        BlocProvider(
          create: (context) => _startAutoBackup(AccountCubit(
            db: questvaleDB,
            accountService: accountService,
            backend: cloudBackend,
            onCharactersChanged: () =>
                _charactersArrived(context.read<ActiveCharacterCubit>()),
            onSignedOut: (deletions) =>
                context.read<ActiveCharacterCubit>().afterSignOut(deletions),
            onHoldsChanged: (refresh) =>
                context.read<ActiveCharacterCubit>().afterHoldRefresh(refresh),
            onHeldArrived: (ids) =>
                context.read<ActiveCharacterCubit>().scheduleArrived(ids),
          )),
        ),
        BlocProvider(
          create: (_) => ThemeCubit(
            persistence: CharacterThemePersistence(
              characterRepository: CharacterRepository(db: questvaleDB),
            ),
          ),
        ),
      ],
      child: Provider(
        create: (_) => questvaleDB,
        // Each character keeps its own theme: switching loads the new
        // character's (vault: Character Select).
        child: BlocListener<ActiveCharacterCubit, ActiveCharacterState>(
          listenWhen: (before, after) =>
              before.characterId != after.characterId && after.themeId != null,
          listener: (context, state) =>
              context.read<ThemeCubit>().setTheme(state.themeId!),
          child: BlocBuilder<ThemeCubit, ThemeState>(
            builder: (context, themeState) => MaterialApp(
              title: 'Flutter Demo',
              theme: ThemeData(
                colorScheme: themeState.theme.colorScheme,
                useMaterial3: true,
                splashColor: Colors.transparent,
                fontFamily: 'Pixel2',
              ),
              home: const _Root(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Backups run as the app goes to the background, when it comes back
/// (after catching up with the account's holds), and every 15 minutes
/// while open (vault: Cloud Sync, "Backups"); only when this build has
/// Firebase and the player is signed in.
AccountCubit _startAutoBackup(AccountCubit cubit) {
  if (cubit.backend != null) {
    AutoBackup(
      backup: cubit.backupNow,
      sync: cubit.syncNow,
      stamp: cubit.stampUnsaved,
    ).start();
  }
  return cubit;
}

/// Characters came down from the account: refresh the list without
/// changing what's on screen. Downloaded characters may have been played
/// more recently, so the one being played is marked played again first.
Future<void> _charactersArrived(ActiveCharacterCubit active) async {
  final id = active.state.characterId;
  if (active.state.status == ActiveCharacterStatus.playing && id != null) {
    await active.play(id);
  } else {
    await active.showSelect();
  }
}

/// The character select page or the game, for the active character. The
/// game is keyed by the character's id, so switching rebuilds every cubit
/// from scratch (vault: App Structure, "Multiple characters").
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ActiveCharacterCubit, ActiveCharacterState>(
      buildWhen: (before, after) =>
          before.status != after.status ||
          before.characterId != after.characterId,
      builder: (context, state) {
        switch (state.status) {
          case ActiveCharacterStatus.loading:
            return Scaffold(
                backgroundColor: Theme.of(context).colorScheme.surface);
          case ActiveCharacterStatus.selecting:
            return const CharacterSelectPage();
          case ActiveCharacterStatus.playing:
            return HomePage(key: ValueKey(state.characterId));
        }
      },
    );
  }
}
