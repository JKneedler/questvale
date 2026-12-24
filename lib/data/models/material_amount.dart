import 'package:equatable/equatable.dart';

/// Some amount of one material, by its catalogue id.
class MaterialAmount extends Equatable {
  final String materialId;
  final int quantity;

  const MaterialAmount({required this.materialId, required this.quantity});

  @override
  List<Object?> get props => [materialId, quantity];

  @override
  String toString() => 'MaterialAmount($materialId x$quantity)';
}

/// Adds up amounts of the same material, keeping first-seen order.
List<MaterialAmount> mergeMaterialAmounts(Iterable<MaterialAmount> amounts) {
  final totals = <String, int>{};
  for (final amount in amounts) {
    totals[amount.materialId] =
        (totals[amount.materialId] ?? 0) + amount.quantity;
  }
  return [
    for (final entry in totals.entries)
      if (entry.value > 0)
        MaterialAmount(materialId: entry.key, quantity: entry.value),
  ];
}
