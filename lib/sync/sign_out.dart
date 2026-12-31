import 'package:questvale/data/repositories/character_repository.dart';
import 'package:questvale/data/repositories/sync_repository.dart';
import 'package:questvale/sync/safety_copy.dart';
import 'package:sqflite/sqflite.dart';

// Signing out clears the device (vault: Accounts and Data Ownership,
// "Signing out clears the device"): every real character goes, since its
// progress lives in the account, and the device returns to an empty local
// profile. Test characters and AppSettings stay. A safety copy of the DB is
// taken first. Returns what each deletion needs cancelled (reminders and
// enemy warnings).
class SignOutCleaner {
  final Database db;

  SignOutCleaner({required this.db});

  Future<List<CharacterDeletion>> run({String? safetyCopyPath}) async {
    if (safetyCopyPath != null) await SafetyCopy.make(db, safetyCopyPath);
    final characters = CharacterRepository(db: db);
    final deletions = <CharacterDeletion>[];
    final rows =
        await db.query('Characters', columns: ['id'], where: 'isTest = 0');
    for (final row in rows) {
      deletions.add(await characters.deleteCharacter(row['id'] as String));
    }
    final sync = SyncRepository(db: db);
    await sync.setAccountUid(null);
    await sync.setPendingCloudDeletes(const []);
    return deletions;
  }
}
