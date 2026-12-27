// Device-wide settings, as key/value rows (vault: Developer Test Kit,
// architecture). Everything else belongs to a character; this is for the
// few switches that don't, such as developer mode.
class AppSetting {
  static const tableName = 'AppSettings';
  static const keyColumnName = 'key';
  static const valueColumnName = 'value';

  static const developerModeKey = 'developerMode';
  // The Training Grounds dummy setup: enemy data ids, comma separated.
  static const trainingSetupKey = 'trainingSetup';

  static const createTableSQL = '''
    CREATE TABLE $tableName(
      $keyColumnName TEXT PRIMARY KEY,
      $valueColumnName TEXT
    );
  ''';
}
