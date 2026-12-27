import 'package:questvale/data/models/app_setting.dart';
import 'package:questvale/data/models/character.dart';
import 'package:sqflite/sqflite.dart';

// What the developer test kit keeps on a character (vault: Account Page,
// "Developer Test Kit"). Real characters always read as the defaults.
class TestCharacterFlags {
  final bool isTest;
  final bool freeCasting;
  final bool noCooldowns;
  final Duration clockOffset;

  const TestCharacterFlags({
    this.isTest = false,
    this.freeCasting = false,
    this.noCooldowns = false,
    this.clockOffset = Duration.zero,
  });

  static const real = TestCharacterFlags();
}

// Device settings and the test-character columns on Characters. These
// columns aren't on the Character model, so only this repository writes
// them and no ordinary character update can flip them.
class DevRepository {
  final DatabaseExecutor db;

  DevRepository({required this.db});

  Future<bool> getDeveloperMode() async =>
      await _getSetting(AppSetting.developerModeKey) == '1';

  Future<void> setDeveloperMode(bool on) =>
      _setSetting(AppSetting.developerModeKey, on ? '1' : '0');

  // The last Training Grounds setup (vault: Account Page, "Training
  // Grounds"): one dummy id per slot. Empty if never set.
  Future<List<String>> getTrainingSetup() async {
    final value = await _getSetting(AppSetting.trainingSetupKey);
    if (value == null || value.isEmpty) return const [];
    return value.split(',');
  }

  Future<void> setTrainingSetup(List<String> enemyDataIds) =>
      _setSetting(AppSetting.trainingSetupKey, enemyDataIds.join(','));

  Future<String?> _getSetting(String key) async {
    final rows = await db.query(AppSetting.tableName,
        where: '${AppSetting.keyColumnName} = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty
        ? null
        : rows.first[AppSetting.valueColumnName] as String?;
  }

  Future<void> _setSetting(String key, String value) => db.insert(
        AppSetting.tableName,
        {AppSetting.keyColumnName: key, AppSetting.valueColumnName: value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<TestCharacterFlags> getFlags(String characterId) async {
    final rows = await db.query(Character.characterTableName,
        columns: [
          Character.isTestColumnName,
          Character.freeCastingColumnName,
          Character.noCooldownsColumnName,
          Character.clockOffsetMsColumnName,
        ],
        where: '${Character.idColumnName} = ?',
        whereArgs: [characterId],
        limit: 1);
    if (rows.isEmpty) return TestCharacterFlags.real;
    final row = rows.first;
    final isTest = (row[Character.isTestColumnName] as int? ?? 0) == 1;
    // A real character never runs on a shifted clock or casts for free,
    // whatever the columns say.
    if (!isTest) return TestCharacterFlags.real;
    return TestCharacterFlags(
      isTest: true,
      freeCasting: (row[Character.freeCastingColumnName] as int? ?? 0) == 1,
      noCooldowns: (row[Character.noCooldownsColumnName] as int? ?? 0) == 1,
      clockOffset: Duration(
          milliseconds: row[Character.clockOffsetMsColumnName] as int? ?? 0),
    );
  }

  Future<void> setFreeCasting(String characterId, bool on) =>
      _updateTestCharacter(
          characterId, {Character.freeCastingColumnName: on ? 1 : 0});

  Future<void> setNoCooldowns(String characterId, bool on) =>
      _updateTestCharacter(
          characterId, {Character.noCooldownsColumnName: on ? 1 : 0});

  Future<void> setClockOffset(String characterId, Duration offset) =>
      _updateTestCharacter(characterId,
          {Character.clockOffsetMsColumnName: offset.inMilliseconds});

  // Writes only to a test character, so a slip can never shift a real
  // character's clock.
  Future<void> _updateTestCharacter(String id, Map<String, Object?> values) =>
      db.update(Character.characterTableName, values,
          where:
              '${Character.idColumnName} = ? AND ${Character.isTestColumnName} = 1',
          whereArgs: [id]);
}
