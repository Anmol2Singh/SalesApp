import 'package:supabase_flutter/supabase_flutter.dart';

/// Compare a number with or without the country prefix and display punctuation.
String customerPhoneKey(String? phone) {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

Future<Map<String, dynamic>?> findExistingCustomer(
  SupabaseClient client, {
  required String phone,
  required String email,
}) async {
  const fields = 'id, customer_name, company_name, phone, email, address';
  final key = customerPhoneKey(phone);
  if (key.isNotEmpty) {
    final rows = await client
        .from('customers')
        .select(fields)
        .isFilter('parent_customer_id', null)
        .isFilter('deleted_at', null)
        .ilike('phone', '%${key.split('').join('%')}%');
    for (final row in rows) {
      if (customerPhoneKey(row['phone'] as String?) == key) return row;
    }
  }
  if (email.isNotEmpty) {
    final rows = await client
        .from('customers')
        .select(fields)
        .isFilter('parent_customer_id', null)
        .isFilter('deleted_at', null)
        .ilike('email', email.replaceAll('_', r'\_').replaceAll('%', r'\%'))
        .limit(1);
    if (rows.isNotEmpty) return rows.first;
  }
  return null;
}
