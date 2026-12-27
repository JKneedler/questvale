import 'package:equatable/equatable.dart';

// The Rogue's resource (vault: Rogue skill tree, "Shadow — the Rogue's
// resource"): a 0–100 bar that refills over real time while the Rogue
// isn't attacking, and is spent by ambushes. Its own table keyed by
// characterId, like MageMotes and WarriorRage (vault: App Structure, class
// resources get their own table).
//
// There's no background job, so the refill is computed lazily from
// timestamps (ShadowService.settle): [shadow] is the bar as of [asOf], and
// it refills from max(asOf, lurk end) at the fill rate. [lastAttackAt] is
// the latest attacking cast (the lurk delay runs from it). [fullSince] is
// when the bar last reached the cap and has sat there since (null when it
// isn't full) — Deep Shadows (Tier 4) counts the hours from it.
class RogueShadow extends Equatable {
  static const tableName = 'RogueShadow';

  static const characterIdColumnName = 'characterId';
  static const shadowColumnName = 'shadow';
  static const asOfColumnName = 'asOf';
  static const lastAttackAtColumnName = 'lastAttackAt';
  static const fullSinceColumnName = 'fullSince';

  static const createTableSQL = '''
    CREATE TABLE $tableName(
      $characterIdColumnName VARCHAR PRIMARY KEY,
      $shadowColumnName REAL NOT NULL DEFAULT 100,
      $asOfColumnName INTEGER NOT NULL DEFAULT 0,
      $lastAttackAtColumnName INTEGER,
      $fullSinceColumnName INTEGER
    );
  ''';

  // Fixed at every tier (vault: Shadow → Cap). Rare Artifacts may later add
  // at most +20 cap or −1h fill time, never both.
  static const cap = 100;

  final String characterId;
  // Fractional, so frequent settling never loses refill to rounding. The
  // bar shows and spends whole points (value).
  final double shadow;
  final DateTime asOf;
  final DateTime? lastAttackAt;
  final DateTime? fullSince;

  const RogueShadow({
    required this.characterId,
    required this.shadow,
    required this.asOf,
    this.lastAttackAt,
    this.fullSince,
  });

  // A full bar with no lurk running: a new Rogue, and every quest start.
  factory RogueShadow.full(String characterId, DateTime at) => RogueShadow(
      characterId: characterId,
      shadow: cap.toDouble(),
      asOf: at,
      fullSince: at);

  // Whole points, as shown and spent.
  int get value => shadow.floor().clamp(0, cap).toInt();

  bool get isFull => shadow >= cap;

  RogueShadow copyWith({
    double? shadow,
    DateTime? asOf,
    DateTime? lastAttackAt,
    bool clearLastAttack = false,
    DateTime? fullSince,
    bool clearFullSince = false,
  }) =>
      RogueShadow(
        characterId: characterId,
        shadow: shadow ?? this.shadow,
        asOf: asOf ?? this.asOf,
        lastAttackAt:
            clearLastAttack ? null : (lastAttackAt ?? this.lastAttackAt),
        fullSince: clearFullSince ? null : (fullSince ?? this.fullSince),
      );

  Map<String, Object?> toMap() => {
        characterIdColumnName: characterId,
        shadowColumnName: shadow,
        asOfColumnName: asOf.millisecondsSinceEpoch,
        lastAttackAtColumnName: lastAttackAt?.millisecondsSinceEpoch,
        fullSinceColumnName: fullSince?.millisecondsSinceEpoch,
      };

  factory RogueShadow.fromMap(Map<String, Object?> map) {
    DateTime? at(String column) {
      final ms = map[column] as int?;
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    }

    return RogueShadow(
      characterId: map[characterIdColumnName] as String,
      shadow: (map[shadowColumnName] as num?)?.toDouble() ?? cap.toDouble(),
      asOf: at(asOfColumnName) ?? DateTime.fromMillisecondsSinceEpoch(0),
      lastAttackAt: at(lastAttackAtColumnName),
      fullSince: at(fullSinceColumnName),
    );
  }

  @override
  List<Object?> get props =>
      [characterId, shadow, asOf, lastAttackAt, fullSince];

  @override
  String toString() => 'RogueShadow(characterId: $characterId, '
      'shadow: $shadow, asOf: $asOf, lastAttackAt: $lastAttackAt, '
      'fullSince: $fullSince)';
}
