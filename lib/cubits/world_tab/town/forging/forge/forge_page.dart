import 'package:flutter/material.dart';
import 'package:jk_pixel_ui/jk_pixel_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/cubits/home/player_cubit.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_view.dart';
import 'package:questvale/cubits/world_tab/town/forging/forge/forge_cubit.dart';
import 'package:questvale/data/providers/game_data.dart';
import 'package:sqflite/sqflite.dart';

class ForgePage extends StatelessWidget {
  const ForgePage({super.key});

  @override
  Widget build(BuildContext context) {
    final character = context.read<PlayerCubit>().state.character;
    if (character == null) {
      return const Center(child: QvLoadingIndicator());
    }
    return BlocProvider<ForgeCubit>(
      create: (context) => ForgeCubit(
        characterId: character.id,
        db: context.read<Database>(),
        gameData: context.read<GameData>(),
      ),
      child: const ForgeView(),
    );
  }
}
