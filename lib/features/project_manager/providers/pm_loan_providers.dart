// lib/features/project_manager/providers/pm_loan_providers.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/providers/supabase_provider.dart';
import '../data/models/pm_loan_account.dart';
import 'pm_company_provider.dart';

class PmLoanRepository {
  final SupabaseClient _supabase;
  const PmLoanRepository(this._supabase);

  Future<List<PmLoanAccount>> getLoanAccounts(String companyId) async {
    final accRes = await _supabase
        .from('pm_loan_accounts')
        .select('*')
        .eq('company_id', companyId)
        .order('created_at', ascending: false);

    final rawAccounts = (accRes as List<dynamic>)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (rawAccounts.isEmpty) return const [];

    final ids = rawAccounts.map((e) => e['id'].toString()).toList();
    final txByAccount = <String, List<PmLoanTransaction>>{};

    final txRes = await _supabase
        .from('pm_loan_transactions')
        .select('*')
        .inFilter('loan_account_id', ids)
        .order('date', ascending: true)
        .order('created_at', ascending: true);

    for (final row in (txRes as List<dynamic>)) {
      final tx = PmLoanTransaction.fromJson(
          Map<String, dynamic>.from(row as Map));
      txByAccount.putIfAbsent(tx.loanAccountId, () => []).add(tx);
    }

    return rawAccounts
        .map((a) => PmLoanAccount.fromJson(
              a,
              transactions: txByAccount[a['id'].toString()] ?? const [],
            ))
        .toList();
  }

  Future<PmLoanAccount> createAccount(Map<String, dynamic> data) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid != null) data['created_by'] = uid;
    final res = await _supabase
        .from('pm_loan_accounts')
        .insert(data)
        .select()
        .single();
    return PmLoanAccount.fromJson(Map<String, dynamic>.from(res));
  }

  Future<PmLoanAccount> updateAccount(
      String id, Map<String, dynamic> data) async {
    data['updated_at'] = DateTime.now().toUtc().toIso8601String();
    final res = await _supabase
        .from('pm_loan_accounts')
        .update(data)
        .eq('id', id)
        .select()
        .single();
    return PmLoanAccount.fromJson(Map<String, dynamic>.from(res));
  }

  Future<void> deleteAccount(String id) async {
    await _supabase.from('pm_loan_accounts').delete().eq('id', id);
  }

  Future<PmLoanTransaction> addTransaction(Map<String, dynamic> data) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid != null) data['created_by'] = uid;
    final res = await _supabase
        .from('pm_loan_transactions')
        .insert(data)
        .select()
        .single();
    return PmLoanTransaction.fromJson(Map<String, dynamic>.from(res));
  }

  Future<PmLoanTransaction> updateTransaction(
      String id, Map<String, dynamic> data) async {
    data['updated_at'] = DateTime.now().toUtc().toIso8601String();
    final res = await _supabase
        .from('pm_loan_transactions')
        .update(data)
        .eq('id', id)
        .select()
        .single();
    return PmLoanTransaction.fromJson(Map<String, dynamic>.from(res));
  }

  Future<void> deleteTransaction(String id) async {
    await _supabase.from('pm_loan_transactions').delete().eq('id', id);
  }
}

final pmLoanRepositoryProvider = Provider<PmLoanRepository>((ref) {
  return PmLoanRepository(ref.watch(supabaseClientProvider));
});

final pmLoanAccountsListProvider =
    FutureProvider.autoDispose<List<PmLoanAccount>>((ref) async {
  final repo = ref.watch(pmLoanRepositoryProvider);
  final company = ref.watch(pmActiveCompanyProvider);
  return repo.getLoanAccounts(company.id);
});
