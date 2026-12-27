import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/settings/developer_mode_cubit.dart';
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

  runApp(MyApp(
    questvaleDB: dbConn,
  ));
}

class MyApp extends StatelessWidget {
  final Database questvaleDB;

  const MyApp({super.key, required this.questvaleDB});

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
