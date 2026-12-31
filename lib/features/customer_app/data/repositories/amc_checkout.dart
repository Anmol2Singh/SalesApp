import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../providers/admin_impersonation_provider.dart';

/// Keep payment receipts separate from coverage. A gateway callback alone
/// cannot activate an AMC, and an insert timeout must not cause another insert.
class AmcCheckout {
  AmcCheckout(this.client, {required this.owner, required this.pipelineId});

  final SupabaseClient client;
  final String owner;
  final String pipelineId;

  String get _key => 'customer_amc_receipts_${owner}_$pipelineId';

  static bool isDemo(String id) =>
      id.startsWith('DEMO_PAYMENT_') || id.startsWith('pay_sim_');

  static bool hasPaymentReference(String id) =>
      id.trim().isNotEmpty &&
      id != 'N/A' &&
      !id.startsWith('WALLET_') &&
      !isDemo(id);

  Future<List<dynamic>> _receipts() async {
    final prefs = await SharedPreferences.getInstance();
    return jsonDecode(prefs.getString(_key) ?? '[]') as List;
  }

  Future<String?> pendingPayment() async {
    final receipts = await _receipts();
    if (receipts.isEmpty) return null;
    final last = receipts.last;
    if (last['reviewed'] == true) return null;
    final payment = last['payment_id'] as String;
    try {
      final confirmed = await client
          .from('amc_contracts')
          .select('status, terms_text')
          .eq('pipeline_id', pipelineId)
          .eq('customer_id', last['customer_id'] as String);
      for (final row in confirmed) {
        if ((row['terms_text'] as String? ?? '')
                .contains('Transaction: $payment.') &&
            ['active', 'expiring_soon', 'expired', 'cancelled']
                .contains(row['status'])) {
          last['reviewed'] = true;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_key, jsonEncode(receipts));
          return null;
        }
      }
    } catch (_) {
      // No connection or no permission to read back the contract. Keep the
      // original reference visible and prevent a second payment.
    }
    return payment;
  }

  Future<String?> record({
    required String payment,
    required String customerId,
    required String catalogProductId,
    required int amount,
    required String plan,
    required String startDate,
    required String endDate,
    required int visits,
    required String terms,
  }) async {
    ImpersonationSession.ensureWritable();
    if (isDemo(payment)) return null;
    final data = {
      'customer_id': customerId,
      'pipeline_id': pipelineId,
      'product_id': catalogProductId,
      'status': 'pending_setup',
      'start_date': startDate,
      'end_date': endDate,
      'contract_amount': amount,
      'number_of_visits_included': visits,
      'terms_text': '$plan. Transaction: $payment. $terms',
      'created_by': owner,
    };
    try {
      final receipts = await _receipts();
      if (receipts.any((entry) => entry['payment_id'] == payment)) return null;
      receipts.add({
        ...data,
        'payment_id': payment,
        'recorded_at': DateTime.now().toUtc().toIso8601String()
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(receipts));
    } catch (_) {
      // An unavailable device store must not prevent the server write.
    }
    if (!hasPaymentReference(payment) || client.auth.currentUser?.id != owner) {
      return null;
    }
    try {
      // Supabase assigns the contract number and timestamps.
      final result = await client
          .from('amc_contracts')
          .insert(data)
          .select('amc_number')
          .single();
      return result['amc_number'] as String?;
    } catch (_) {
      return null;
    }
  }
}
