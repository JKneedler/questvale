// This device's sync bookkeeping for one character (vault: Cloud Sync).
// Device only: it never goes into a snapshot, because whether this device
// holds a character, and what it last uploaded, is about this device.
// No row means the character has never been backed up from here.
class CharacterSync {
  static const tableName = 'CharacterSync';

  static const characterIdColumnName = 'characterId';
  // 1 while this device holds the character (vault: Accounts and Data
  // Ownership, "Two devices"). A signed-out device holds every character.
  static const heldColumnName = 'held';
  // The hash of the last snapshot that reached the account; a different
  // hash now means "changed since last backup".
  static const lastUploadedHashColumnName = 'lastUploadedHash';
  static const lastUploadedAtColumnName = 'lastUploadedAt';

  static const createTableSQL = '''
    CREATE TABLE IF NOT EXISTS $tableName(
      $characterIdColumnName VARCHAR PRIMARY KEY,
      $heldColumnName INTEGER NOT NULL DEFAULT 1,
      $lastUploadedHashColumnName TEXT,
      $lastUploadedAtColumnName INTEGER
    )
  ''';

  final String characterId;
  final bool held;
  final String? lastUploadedHash;
  final DateTime? lastUploadedAt;

  const CharacterSync({
    required this.characterId,
    this.held = true,
    this.lastUploadedHash,
    this.lastUploadedAt,
  });

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        heldColumnName: held ? 1 : 0,
        lastUploadedHashColumnName: lastUploadedHash,
        lastUploadedAtColumnName: lastUploadedAt?.millisecondsSinceEpoch,
      };

  factory CharacterSync.fromMap(Map<String, Object?> map) => CharacterSync(
        characterId: map[characterIdColumnName] as String,
        held: (map[heldColumnName] as int? ?? 1) == 1,
        lastUploadedHash: map[lastUploadedHashColumnName] as String?,
        lastUploadedAt: map[lastUploadedAtColumnName] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                map[lastUploadedAtColumnName] as int),
      );
}
