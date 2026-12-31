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

  // Sync bookkeeping (vault: Cloud Sync). The profile is the hidden local
  // profile every character belongs to; the device id names this device in
  // the account's hold records. Both are random UUIDs made on first read.
  static const profileIdKey = 'syncProfileId';
  static const deviceIdKey = 'syncDeviceId';
  // The signed-in account's Firebase uid; missing while signed out.
  static const accountUidKey = 'syncAccountUid';
  // '1' once the "Back up your progress?" nudge was shown (it never repeats).
  static const backupNudgeShownKey = 'backupNudgeShown';
  // Characters deleted while signed in whose cloud copy still has to go
  // (the delete was offline); comma separated, retried with each backup.
  static const pendingCloudDeletesKey = 'syncPendingCloudDeletes';

  static const createTableSQL = '''
    CREATE TABLE $tableName(
      $keyColumnName TEXT PRIMARY KEY,
      $valueColumnName TEXT
    );
  ''';
}
