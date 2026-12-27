import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:questvale/data/repositories/dev_repository.dart';
import 'package:sqflite/sqflite.dart';

// Whether developer mode is on: a device setting, kept across characters
// (vault: Account Page, "Developer mode"). Turned on by tapping the
// Version row [tapsToEnable] times.
class DeveloperModeCubit extends Cubit<bool> {
  static const tapsToEnable = 7;

  final DevRepository repository;
  int _taps = 0;

  DeveloperModeCubit({required Database db})
      : repository = DevRepository(db: db),
        super(false) {
    _load();
  }

  Future<void> _load() async {
    final on = await repository.getDeveloperMode();
    if (!isClosed) emit(on);
  }

  // One tap on the Version row. Returns true on the tap that turns
  // developer mode on.
  Future<bool> tapVersion() async {
    if (state) return false;
    _taps++;
    if (_taps < tapsToEnable) return false;
    _taps = 0;
    await repository.setDeveloperMode(true);
    if (!isClosed) emit(true);
    return true;
  }

  Future<void> turnOff() async {
    _taps = 0;
    await repository.setDeveloperMode(false);
    if (!isClosed) emit(false);
  }
}
