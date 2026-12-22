/// A server contract belongs to one installation. A legacy contract without
/// a pipeline can only be matched to a unique customer/product combination.
class AmcCoverage {
  final Map<String, dynamic> contract;
  final String status;
  final DateTime? expiry;

  AmcCoverage._(this.contract, this.status, this.expiry);

  static Map<String, AmcCoverage> byPipeline(
    Iterable<Map<String, dynamic>> purchases,
    Iterable<Map<String, dynamic>> contracts, {
    required DateTime now,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final byId = {for (final p in purchases) p['id'] as String: p};
    final candidates = <(String, String), List<String>>{};
    for (final p in byId.values) {
      final customer = p['customer_id'];
      final product = p['product_id'];
      if (customer is String && product is String) {
        (candidates[(customer, product)] ??= []).add(p['id'] as String);
      }
    }
    final result = <String, AmcCoverage>{};
    const priority = {'active': 3, 'pending': 2, 'expired': 1};
    for (final row in contracts) {
      final customer = row['customer_id'];
      final product = row['product_id'];
      if (customer is! String || product is! String) continue;
      var id = row['pipeline_id'] as String?;
      if (id == null) {
        final matches = candidates[(customer, product)];
        if (matches == null || matches.length != 1) continue;
        id = matches.single;
      }
      final purchase = byId[id];
      if (purchase == null ||
          purchase['customer_id'] != customer ||
          (purchase['product_id'] != null &&
              purchase['product_id'] != product)) {
        continue;
      }

      final end = DateTime.tryParse(row['end_date'] ?? '');
      final start = DateTime.tryParse(row['start_date'] ?? '');
      final status = switch (row['status']) {
        'expired' => 'expired',
        'pending_setup' => 'pending',
        'active' ||
        'expiring_soon' when end != null && end.isBefore(today) =>
          'expired',
        'active' ||
        'expiring_soon' when start != null && start.isAfter(today) =>
          'pending',
        'active' || 'expiring_soon' => 'active',
        _ => null,
      };
      if (status == null) continue;
      final previous = result[id];
      if (previous != null) {
        final rank = priority[status]!.compareTo(priority[previous.status]!);
        if (rank < 0 ||
            (rank == 0 &&
                previous.expiry != null &&
                (end == null || !end.isAfter(previous.expiry!)))) {
          continue;
        }
      }
      result[id] = AmcCoverage._(row, status, end);
    }
    return result;
  }
}
