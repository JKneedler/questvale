import 'package:questvale/data/models/character_material.dart';
import 'package:questvale/data/models/material_amount.dart';
import 'package:sqflite/sqflite.dart';

/// The materials inventory (CharacterMaterials).
class MaterialRepository {
  final DatabaseExecutor db;

  MaterialRepository({required this.db});

  Future<List<MaterialAmount>> getMaterials(String characterId) async {
    final rows = await db.query(CharacterMaterial.tableName,
        where: '${CharacterMaterial.characterIdColumnName} = ?',
        whereArgs: [characterId],
        orderBy: CharacterMaterial.materialIdColumnName);
    return [
      for (final row in rows)
        MaterialAmount(
          materialId: row[CharacterMaterial.materialIdColumnName] as String,
          quantity: row[CharacterMaterial.quantityColumnName] as int,
        ),
    ];
  }

  Future<int> getQuantity(String characterId, String materialId) async {
    final rows = await db.query(CharacterMaterial.tableName,
        columns: [CharacterMaterial.quantityColumnName],
        where:
            '${CharacterMaterial.characterIdColumnName} = ? AND ${CharacterMaterial.materialIdColumnName} = ?',
        whereArgs: [characterId, materialId]);
    return rows.isEmpty
        ? 0
        : rows.first[CharacterMaterial.quantityColumnName] as int;
  }

  // Adds to each material's stack, creating the row the first time.
  Future<void> addMaterials(
      String characterId, List<MaterialAmount> amounts) async {
    for (final amount in mergeMaterialAmounts(amounts)) {
      await db.rawInsert('''
        INSERT INTO ${CharacterMaterial.tableName}
          (${CharacterMaterial.characterIdColumnName}, ${CharacterMaterial.materialIdColumnName}, ${CharacterMaterial.quantityColumnName})
        VALUES (?, ?, ?)
        ON CONFLICT(${CharacterMaterial.characterIdColumnName}, ${CharacterMaterial.materialIdColumnName})
        DO UPDATE SET ${CharacterMaterial.quantityColumnName} = ${CharacterMaterial.quantityColumnName} + excluded.${CharacterMaterial.quantityColumnName}
      ''', [characterId, amount.materialId, amount.quantity]);
    }
  }

  Future<void> deleteMaterialsForCharacter(String characterId) async {
    await db.delete(CharacterMaterial.tableName,
        where: '${CharacterMaterial.characterIdColumnName} = ?',
        whereArgs: [characterId]);
  }
}
