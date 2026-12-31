import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/config/app_config.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/user_role.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/services/notification_backend_helper.dart';
import '../../auth/providers/auth_provider.dart';

// Paginated customer list
class CustomersNotifier extends StateNotifier<AsyncValue<List<Customer>>> {
  final SupabaseClient _supabase;
  final String? _userId;
  final bool _isAdmin;

  int _page = 0;
  static const int _pageSize = 50;
  int _totalCount = 0;
  bool _hasMore = true;
  String _sortBy = 'recent'; // 'recent', 'alphabetical'
  String _filterBy = ''; // '', 'active_deal', 'active_amc'
  String _productFilter = ''; // Filter by product name
  String _searchQuery = '';
  Timer? _debounceTimer;
  List<Customer> _allCustomersCache = [];

  int get totalCount => _totalCount;
  String get productFilter => _productFilter;

  bool _isLoading = false;
  int _requestVersion = 0;

  CustomersNotifier(this._supabase, this._userId, this._isAdmin)
      : super(const AsyncValue.loading()) {
    load();
  }

  Future<void> load({bool refresh = false, bool isSearch = false}) async {
    if (!mounted || (!refresh && (_isLoading || !_hasMore))) return;
    final version = ++_requestVersion;
    bool isCurrent() => mounted && version == _requestVersion;
    final search = _searchQuery.toLowerCase();
    final filter = _filterBy;
    final product = _productFilter;
    final alphabetical = _sortBy == 'alphabetical';
    final page = refresh ? 0 : _page;
    if (refresh && !isSearch && (state.valueOrNull?.isEmpty ?? true)) {
      state = const AsyncValue.loading();
    }

    const supabaseUrl = AppConfig.supabaseUrl;
    if (supabaseUrl.contains('your-project-ref')) {
      final mock = _getMockCustomers();
      _totalCount = mock.length;
      state = AsyncValue.data(mock);
      _hasMore = false;
      return;
    }

    _isLoading = true;
    try {
      final pipelines = filter == 'active_deal' || product.isNotEmpty
          ? 'sales_pipelines!inner'
          : 'sales_pipelines';
      final products = product.isEmpty ? 'products' : 'products!inner';
      final relations =
          '$pipelines(id, product_id, current_step, status, created_at, $products(name))'
          "${filter == 'active_amc' ? ', amc_contracts!inner(id, status, amc_number)' : ''}";

      // Apply filters before pagination so matches on later pages aren't lost.
      Future<PostgrestResponse<List<Map<String, dynamic>>>> fetch(
        String columns,
        int from,
        int size,
      ) {
        var query = _supabase
            .from('customers')
            .select(columns)
            .isFilter('parent_customer_id', null);
        query = filter == 'archived'
            ? query.not('deleted_at', 'is', null)
            : query.isFilter('deleted_at', null);
        if (filter == 'active_deal') {
          query = query.eq('sales_pipelines.status', 'in_progress');
        } else if (filter == 'active_amc') {
          query = query.eq('amc_contracts.status', 'active');
        }
        if (product.isNotEmpty) {
          query = query.eq('sales_pipelines.products.name', product);
        }
        if (!_isAdmin && _userId != null) {
          query = query.or('created_by.eq.$_userId,assigned_to.eq.$_userId');
        }
        return query
            .order(alphabetical ? 'customer_name' : 'created_at',
                ascending: alphabetical)
            .order('id', ascending: true)
            .range(from, from + size - 1)
            .count(CountOption.exact);
      }

      final rows = <Map<String, dynamic>>[];
      final size = search.isEmpty ? _pageSize : 250;
      var offset = search.isEmpty ? page * _pageSize : 0;
      var columns =
          '*, profiles!customers_created_by_fkey(full_name), $relations';
      var total = 0;
      do {
        PostgrestResponse<List<Map<String, dynamic>>> response;
        try {
          response = await fetch(columns, offset, size);
        } on PostgrestException catch (e) {
          // Older schemas can lack the profile join. Keep the active filters.
          if (e.code != 'PGRST200' && e.code != 'PGRST201') rethrow;
          columns = '*, $relations';
          try {
            response = await fetch(columns, offset, size);
          } on PostgrestException {
            if (product.isNotEmpty ||
                filter == 'active_deal' ||
                filter == 'active_amc') rethrow;
            columns = '*';
            response = await fetch(columns, offset, size);
          }
        }
        if (!isCurrent()) return;
        total = response.count;
        rows.addAll(response.data);
        if (response.data.isEmpty) break;
        offset += response.data.length;
      } while (search.isNotEmpty && offset < total);
      var customers = rows.map(Customer.fromJson).toList();

      if (search.isNotEmpty) {
        final q = search;

        // Also match child/firm profiles so searching a profile surfaces its parent customer
        final Set<String> matchedParentIds = {};
        try {
          const batchSize = 250;
          for (var start = 0;; start += batchSize) {
            final subRes = await _supabase
                .from('customers')
                .select(
                    'parent_customer_id, customer_name, company_name, contact_person, phone, email, address')
                .not('parent_customer_id', 'is', null)
                .isFilter('deleted_at', null)
                .order('id', ascending: true)
                .range(start, start + batchSize - 1);
            if (!isCurrent()) return;
            for (final map in subRes) {
              final pid = map['parent_customer_id']?.toString();
              if (pid == null || pid.isEmpty) continue;
              final name =
                  (map['company_name']?.toString() ?? '').toLowerCase();
              final contact =
                  (map['contact_person']?.toString() ?? '').toLowerCase();
              final phone = (map['phone']?.toString() ?? '').toLowerCase();
              final email = (map['email']?.toString() ?? '').toLowerCase();
              final addr = (map['address']?.toString() ?? '').toLowerCase();
              if ((map['customer_name']?.toString().toLowerCase().contains(q) ??
                      false) ||
                  name.contains(q) ||
                  contact.contains(q) ||
                  phone.contains(q) ||
                  email.contains(q) ||
                  addr.contains(q)) {
                matchedParentIds.add(pid);
              }
            }
            if (subRes.length < batchSize) break;
          }
        } catch (_) {}

        customers = customers.where((c) {
          final matchName = c.companyName.toLowerCase().contains(q) ||
              (c.contactPerson?.toLowerCase().contains(q) ?? false);
          final matchPhone = c.phone?.toLowerCase().contains(q) ?? false;
          final matchEmail = c.email?.toLowerCase().contains(q) ?? false;
          final matchAddress = c.address?.toLowerCase().contains(q) ?? false;
          final matchSalesman =
              c.salesmanName?.toLowerCase().contains(q) ?? false;
          final matchProduct = c.pipelines
                  ?.any((p) => p.productName.toLowerCase().contains(q)) ??
              false;
          final matchProfile = matchedParentIds.contains(c.id);
          return matchName ||
              matchPhone ||
              matchEmail ||
              matchAddress ||
              matchSalesman ||
              matchProduct ||
              matchProfile;
        }).toList();

        total = customers.length;
      }

      if (!isCurrent()) return;
      _totalCount = total;
      _page = page + 1;
      _hasMore = search.isEmpty && rows.isNotEmpty && offset < total;
      final combined = <String, Customer>{
        if (page > 0)
          for (final c in state.valueOrNull ?? <Customer>[]) c.id: c,
        for (final c in customers) c.id: c,
      }.values.toList();
      if (search.isEmpty) _allCustomersCache = combined;
      state = AsyncValue.data(combined);
    } catch (e, st) {
      if (isCurrent()) state = AsyncValue.error(e, st);
    } finally {
      if (isCurrent()) _isLoading = false;
    }
  }

  void search(String query) {
    _debounceTimer?.cancel();
    final cleanQuery = query.trim();
    _requestVersion++;
    _isLoading = false;
    _hasMore = false;

    if (cleanQuery.isEmpty) {
      _searchQuery = '';
      if (_allCustomersCache.isNotEmpty) {
        state = AsyncValue.data(_allCustomersCache);
      }
      load(refresh: true, isSearch: true);
      return;
    }

    _searchQuery = cleanQuery;
    final q = cleanQuery.toLowerCase();

    // 1. Instant 0ms local in-memory filter (NO SPINNERS!)
    final source = _allCustomersCache.isNotEmpty
        ? _allCustomersCache
        : (state.valueOrNull ?? []);

    if (source.isNotEmpty) {
      final localMatches = source.where((c) {
        final name = c.companyName.toLowerCase();
        final contact = (c.contactPerson ?? '').toLowerCase();
        final phone = (c.phone ?? '').toLowerCase();
        final email = (c.email ?? '').toLowerCase();
        final addr = (c.address ?? '').toLowerCase();
        return name.contains(q) ||
            contact.contains(q) ||
            phone.contains(q) ||
            email.contains(q) ||
            addr.contains(q);
      }).toList();

      _totalCount = localMatches.length;
      state = AsyncValue.data(localMatches);
    }

    // 2. Debounce background server query by 300ms
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      load(refresh: true, isSearch: true);
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  Future<void> setFilterAndSort(
      {required String filter,
      required String sort,
      String product = ''}) async {
    _debounceTimer?.cancel();
    _allCustomersCache = [];
    _filterBy = filter;
    _sortBy = sort;
    _productFilter = product;
    await load(refresh: true);
  }

  Future<void> refresh() => load(refresh: true);

  Future<void> assignCustomer({
    required String customerId,
    required String salesUserId,
    required String salesUserName,
    String transferDealsMode = 'all', // 'all', 'active_only', 'none'
  }) async {
    try {
      await _supabase.from('customers').update({
        'assigned_to': salesUserId,
        'assigned_to_name': salesUserName,
        'reassignment_requested': false,
        'reassignment_reason': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);
    } catch (_) {
      await _supabase.from('customers').update({
        'assigned_to': salesUserId,
        'assigned_to_name': salesUserName,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);
    }

    // Transfer deals according to chosen mode
    if (transferDealsMode == 'all') {
      try {
        await _supabase.from('sales_pipelines').update({
          'created_by': salesUserId,
          'assigned_to': salesUserId,
        }).eq('customer_id', customerId);
      } catch (_) {
        try {
          await _supabase.from('sales_pipelines').update({
            'created_by': salesUserId,
          }).eq('customer_id', customerId);
        } catch (_) {}
      }
    } else if (transferDealsMode == 'active_only') {
      try {
        await _supabase.from('sales_pipelines').update({
          'created_by': salesUserId,
          'assigned_to': salesUserId,
        }).eq('customer_id', customerId).eq('status', 'in_progress');
      } catch (_) {
        try {
          await _supabase.from('sales_pipelines').update({
            'created_by': salesUserId,
          }).eq('customer_id', customerId).eq('status', 'in_progress');
        } catch (_) {}
      }
    }

    try {
      String assignerName = 'Admin/Sales Head';
      if (_userId != null) {
        final p = await _supabase.from('profiles').select('full_name').eq('id', _userId).maybeSingle();
        if (p != null && p['full_name'] != null) assignerName = p['full_name'] as String;
      }

      NotificationBackendHelper.notifyUser(
        supabase: _supabase,
        userId: salesUserId,
        title: 'New Customer Assigned',
        body: 'New prospect/lead/customer is assigned to you by $assignerName.',
        type: 'assigned',
      );
    } catch (_) {}

    await refresh();
  }

  Future<void> unassignCustomer({
    required String customerId,
  }) async {
    try {
      await _supabase.from('customers').update({
        'assigned_to': null,
        'assigned_to_name': null,
        'reassignment_requested': false,
        'reassignment_reason': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);
    } catch (_) {
      await _supabase.from('customers').update({
        'assigned_to': null,
        'assigned_to_name': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);
    }
    await refresh();
  }

  Future<void> requestCustomerTransfer({
    required String customerId,
    required String customerName,
    required String reason,
  }) async {
    // 1. Update customer record
    try {
      await _supabase.from('customers').update({
        'reassignment_requested': true,
        'reassignment_reason': reason,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);
    } catch (_) {
      try {
        final current = await _supabase.from('customers').select('notes').eq('id', customerId).maybeSingle();
        final existingNotes = current?['notes'] as String? ?? '';
        final newNotes = '$existingNotes\n[REASSIGNMENT_REQUEST: $reason]'.trim();
        await _supabase.from('customers').update({'notes': newNotes}).eq('id', customerId);
      } catch (_) {}
    }

    // 2. Notify Admins
    try {
      final staffResponse = await _supabase.from('profiles').select('id, role, roles');
      final adminIds = <String>{};
      for (final s in (staffResponse as List? ?? [])) {
        final role = (s['role'] as String? ?? '').toLowerCase();
        final rolesList = (s['roles'] is List) ? (s['roles'] as List).map((e) => e.toString().toLowerCase()).toList() : [];
        if (role == 'admin' || role == 'manager' || role == 'sales_head' ||
            rolesList.contains('admin') || rolesList.contains('manager') || rolesList.contains('sales_head')) {
          if (s['id'] != null) adminIds.add(s['id'] as String);
        }
      }

      for (final aid in adminIds) {
        await _supabase.from('notifications').insert({
          'user_id': aid,
          'title': 'Customer Reassignment Requested ⚠️',
          'body': 'Sales rep requested reassignment for customer "$customerName". Reason: $reason',
          'type': 'reassignment_request',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    } catch (_) {}

    await refresh();
  }

  Future<void> deactivateCustomer(String customerId) async {
    try {
      final custData = await _supabase
          .from('customers')
          .select('phone, email, customer_name, company_name')
          .eq('id', customerId)
          .maybeSingle();

      await _supabase.from('customers').update({
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', customerId);

      // Synchronously remove or deactivate from customer_profiles
      try { await _supabase.from('customer_profiles').delete().eq('id', customerId); } catch (_) {}
      if (custData != null) {
        final phone = custData['phone']?.toString();
        final email = custData['email']?.toString();
        if (phone != null && phone.isNotEmpty) {
          final cleanDigits = phone.replaceAll(RegExp(r'\D'), '');
          try { await _supabase.from('customer_profiles').delete().eq('phone', phone); } catch (_) {}
          if (cleanDigits.isNotEmpty) {
            try { await _supabase.from('customer_profiles').delete().eq('phone', cleanDigits); } catch (_) {}
          }
        }
        if (email != null && email.isNotEmpty) {
          try { await _supabase.from('customer_profiles').delete().eq('email', email); } catch (_) {}
        }
      }
    } catch (_) {}
    await refresh();
  }

  Future<void> restoreCustomer(String customerId) async {
    try {
      await _supabase.rpc('restore_customer', params: {'p_customer_id': customerId});
    } catch (_) {
      try {
        await _supabase.from('customers').update({
          'deleted_at': null,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', customerId);
      } catch (e) {
        print('Error updating deleted_at in restoreCustomer: $e');
      }
    }
    await refresh();
  }

  Future<void> permanentlyDeleteCustomer(String customerId) async {
    final linkedProfile = await _supabase.from('customers')
        .select('id')
        .eq('parent_customer_id', customerId)
        .limit(1)
        .maybeSingle();
    if (linkedProfile != null) {
      throw StateError('This customer has linked profiles. Archive the customer to preserve them.');
    }
    // 1. Fetch customer details for comprehensive cleanup
    String customerPhone = '';
    String customerEmail = '';
    String customerName = '';
    try {
      final custData = await _supabase
          .from('customers')
          .select('phone, email, company_name, customer_name, contact_person')
          .eq('id', customerId)
          .maybeSingle();
      if (custData != null) {
        customerPhone = custData['phone']?.toString() ?? '';
        customerEmail = custData['email']?.toString() ?? '';
        customerName = custData['company_name']?.toString() ??
            custData['customer_name']?.toString() ??
            custData['contact_person']?.toString() ??
            '';
      }
    } catch (_) {}

    // 2. Fetch pipelines for this customer
    List<String> pipelineIds = [];
    try {
      final pipeRes = await _supabase
          .from('sales_pipelines')
          .select('id')
          .eq('customer_id', customerId);
      pipelineIds = (pipeRes as List).map((e) => e['id'].toString()).toList();
    } catch (_) {}

    // 3. Fetch any CRM leads converted to this customer
    List<String> leadIds = [];
    try {
      final leadsRes = await _supabase
          .from('crm_leads')
          .select('id')
          .eq('converted_to_customer_id', customerId);
      leadIds = (leadsRes as List).map((e) => e['id'].toString()).toList();
    } catch (_) {}

    // 4. Fetch AMC contracts for this customer or its pipelines
    List<String> amcIds = [];
    try {
      final amcRes = await _supabase
          .from('amc_contracts')
          .select('id')
          .eq('customer_id', customerId);
      amcIds.addAll((amcRes as List).map((e) => e['id'].toString()));
    } catch (_) {}
    if (pipelineIds.isNotEmpty) {
      for (final pid in pipelineIds) {
        try {
          final amcPipeRes = await _supabase
              .from('amc_contracts')
              .select('id')
              .eq('pipeline_id', pid);
          amcIds.addAll((amcPipeRes as List).map((e) => e['id'].toString()));
        } catch (_) {}
      }
    }
    amcIds = amcIds.toSet().toList();

    // 5. Clean up AMC service visits and AMC audit logs
    for (final aid in amcIds) {
      try { await _supabase.from('amc_service_visits').delete().eq('amc_contract_id', aid); } catch (_) {}
      try { await _supabase.from('step_audit_log').delete().eq('amc_contract_id', aid); } catch (_) {}
    }
    try { await _supabase.from('service_visits').delete().eq('customer_id', customerId); } catch (_) {}

    // 6. Delete all quotations linked by pipeline, customer_id, lead_id, or contact info
    try { await _supabase.from('quotations').delete().eq('customer_id', customerId); } catch (_) {}
    for (final pid in pipelineIds) {
      try { await _supabase.from('quotations').delete().eq('pipeline_id', pid); } catch (_) {}
    }
    for (final lid in leadIds) {
      try { await _supabase.from('quotations').delete().eq('lead_id', lid); } catch (_) {}
    }
    if (customerPhone.isNotEmpty) {
      final cleanDigits = customerPhone.replaceAll(RegExp(r'\D'), '');
      try { await _supabase.from('quotations').delete().eq('customer_phone', customerPhone); } catch (_) {}
      if (cleanDigits.isNotEmpty && cleanDigits != customerPhone) {
        try { await _supabase.from('quotations').delete().eq('customer_phone', cleanDigits); } catch (_) {}
      }
    }
    if (customerName.isNotEmpty) {
      try { await _supabase.from('quotations').delete().eq('customer_name', customerName); } catch (_) {}
    }

    // 7. Delete child records for all pipelines
    if (pipelineIds.isNotEmpty) {
      for (final pid in pipelineIds) {
        try { await _supabase.from('step_audit_log').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('deal_audit_log').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('stage_signatures').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('proforma_invoices').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('tax_invoices').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('factory_orders').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('purchase_orders').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('sales_orders').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('boqs').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('warranty_cards').delete().eq('pipeline_id', pid); } catch (_) {}
        try { await _supabase.from('amc_contracts').delete().eq('pipeline_id', pid); } catch (_) {}
      }
    }

    // 8. Delete customer-level child records
    try { await _supabase.from('bookings').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('complaint_part_orders').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('complaints').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('amc_contracts').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('warranty_cards').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('product_inquiries').delete().eq('customer_id', customerId); } catch (_) {}
    try { await _supabase.from('crm_leads').delete().eq('converted_to_customer_id', customerId); } catch (_) {}
    for (final lid in leadIds) {
      try { await _supabase.from('crm_leads').delete().eq('id', lid); } catch (_) {}
    }

    // 9. Synchronize delete with customer_profiles
    try { await _supabase.from('customer_profiles').delete().eq('id', customerId); } catch (_) {}
    if (customerPhone.isNotEmpty) {
      final cleanDigits = customerPhone.replaceAll(RegExp(r'\D'), '');
      try { await _supabase.from('customer_profiles').delete().eq('phone', customerPhone); } catch (_) {}
      if (cleanDigits.isNotEmpty && cleanDigits != customerPhone) {
        try { await _supabase.from('customer_profiles').delete().eq('phone', cleanDigits); } catch (_) {}
        try { await _supabase.from('customer_profiles').delete().ilike('phone', '%$cleanDigits%'); } catch (_) {}
      }
    }
    if (customerEmail.isNotEmpty) {
      try { await _supabase.from('customer_profiles').delete().eq('email', customerEmail); } catch (_) {}
    }
    if (customerName.isNotEmpty) {
      try { await _supabase.from('customer_profiles').delete().eq('full_name', customerName); } catch (_) {}
    }

    // 10. Delete pipelines
    if (pipelineIds.isNotEmpty) {
      try {
        await _supabase.from('sales_pipelines').delete().eq('customer_id', customerId);
      } catch (_) {
        for (final pid in pipelineIds) {
          try { await _supabase.from('sales_pipelines').delete().eq('id', pid); } catch (_) {}
        }
      }
    }

    // 11. Delete or soft-delete customer record
    try {
      await _supabase.from('customers').delete().eq('id', customerId);
    } catch (_) {
      // In case any lingering database constraint still prevents hard delete, soft-delete immediately
      try {
        await _supabase.from('customers').update({
          'deleted_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }).eq('id', customerId);
      } catch (_) {}
    }

    await refresh();
  }

  bool get hasMore => _hasMore;
  String get filterBy => _filterBy;
  String get sortBy => _sortBy;
  String get searchQuery => _searchQuery;
}

final customersNotifierProvider =
    StateNotifierProvider<CustomersNotifier, AsyncValue<List<Customer>>>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  final profile = ref.watch(currentProfileProvider);
  final allRoles = profile?.roles ?? [];

  // Elevated management roles always view all customers
  final isElevated =
      (profile?.roles.any((r) => r.isAdminEquivalent) ?? false) ||
          (profile?.roles.contains(UserRole.manager) ?? false) ||
          (profile?.roles.contains(UserRole.salesHead) ?? false) ||
          (profile?.primaryRole.isAdminEquivalent == true) ||
          profile?.primaryRole == UserRole.manager ||
          profile?.primaryRole == UserRole.salesHead;

  // Pure service/installation/technician staff
  final isServiceOrTech = allRoles.contains(UserRole.serviceHead) ||
      allRoles.contains(UserRole.installation) ||
      allRoles.contains(UserRole.technician) ||
      profile?.primaryRole == UserRole.serviceHead ||
      profile?.primaryRole == UserRole.installation ||
      profile?.primaryRole == UserRole.technician;

  // Has sales executive role
  final hasSalesRole = allRoles.contains(UserRole.sales) ||
      profile?.primaryRole == UserRole.sales;

  // In customer list: show all customers only if elevated, OR if technician/service/installation staff without sales role.
  // If they have been allotted sales role along with, prevent showing all in customer list.
  final canViewAll = isElevated || (isServiceOrTech && !hasSalesRole);

  return CustomersNotifier(
    supabase,
    profile?.id,
    canViewAll,
  );
});

// Dedicated provider for Complaints & Installations workflows:
// Complaint / Installation staff & Technicians can ALWAYS view all customers here,
// even if they also hold an allotted sales executive role.
final serviceCustomersNotifierProvider =
    StateNotifierProvider<CustomersNotifier, AsyncValue<List<Customer>>>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  final profile = ref.watch(currentProfileProvider);
  final allRoles = profile?.roles ?? [];

  final isElevated =
      (profile?.roles.any((r) => r.isAdminEquivalent) ?? false) ||
          (profile?.roles.contains(UserRole.manager) ?? false) ||
          (profile?.roles.contains(UserRole.salesHead) ?? false) ||
          (profile?.primaryRole.isAdminEquivalent == true) ||
          profile?.primaryRole == UserRole.manager ||
          profile?.primaryRole == UserRole.salesHead;

  final isServiceOrTech = allRoles.contains(UserRole.serviceHead) ||
      allRoles.contains(UserRole.installation) ||
      allRoles.contains(UserRole.technician) ||
      profile?.primaryRole == UserRole.serviceHead ||
      profile?.primaryRole == UserRole.installation ||
      profile?.primaryRole == UserRole.technician;

  final canViewAll = isElevated || isServiceOrTech;

  return CustomersNotifier(
    supabase,
    profile?.id,
    canViewAll,
  );
});

// Fuzzy customer search (for dedupe check before creating new)
final customerSearchProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>(
        (ref, query) async {
  if (query.isEmpty) return [];

  final supabase = ref.watch(supabaseClientProvider);
  const supabaseUrl = AppConfig.supabaseUrl;
  if (supabaseUrl.contains('your-project-ref')) {
    return [];
  }

  final response = await supabase.rpc(
    'search_customers',
    params: {
      'search_term': query,
      'requesting_user_id': supabase.auth.currentUser?.id ?? '',
    },
  );

  return List<Map<String, dynamic>>.from(response as List);
});

// Returns matching duplicate candidate rows for a customer
final customerDuplicateMatchesProvider =
    FutureProvider.family<List<Map<String, dynamic>>, Customer>(
        (ref, customer) async {
  final name = customer.companyName;
  if (name.length < 3) return const [];
  try {
    final list = await ref.read(customerSearchProvider(name).future);
    String cleanPhone(String? raw) {
      if (raw == null) return '';
      final d = raw.replaceAll(RegExp(r'\D'), '');
      return d.length > 10 ? d.substring(d.length - 10) : d;
    }

    final myPhone = cleanPhone(customer.phone);
    return list.where((item) {
      if (item['id'] == customer.id) return false;
      final score = (item['similarity_score'] as num? ?? 0.0).toDouble();
      final otherPhone = cleanPhone(item['phone']?.toString());
      final samePhone = myPhone.length >= 7 && otherPhone == myPhone;
      return samePhone || score >= 0.75;
    }).toList();
  } catch (_) {
    return const [];
  }
});

// Checks if a customer has a duplicate candidate in the DB
final customerDuplicateCandidateProvider =
    FutureProvider.family<bool, Customer>((ref, customer) async {
  final matches =
      await ref.watch(customerDuplicateMatchesProvider(customer).future);
  return matches.isNotEmpty;
});

// Single customer detail with all pipelines
final customerDetailProvider =
    FutureProvider.family<Customer, String>((ref, customerId) async {
  final supabase = ref.watch(supabaseClientProvider);

  const supabaseUrl = AppConfig.supabaseUrl;
  if (supabaseUrl.contains('your-project-ref')) {
    final mockList = _getMockCustomers();
    return mockList.firstWhere(
      (c) => c.id == customerId,
      orElse: () => mockList.first,
    );
  }

  dynamic response;
  try {
    response = await supabase.from('customers').select('''
          *,
          sales_pipelines(
            id, product_id, current_step, status, created_at, created_by,
            products(id, name, category),
            quotations(pdf_url),
            boqs(pdf_url),
            factory_orders(pdf_url),
            purchase_orders(pdf_url)
          )
        ''').eq('id', customerId).maybeSingle();
  } catch (_) {
    response = null;
  }

  // Fallback 1: Query without deep nested relation fields in case schema differs
  if (response == null) {
    try {
      response = await supabase.from('customers').select('''
            *,
            sales_pipelines(
              id, product_id, current_step, status, created_at, created_by,
              products(id, name, category)
            )
          ''').eq('id', customerId).maybeSingle();
    } catch (_) {
      response = null;
    }
  }

  // Fallback 2: Simple select
  if (response == null) {
    try {
      response = await supabase.from('customers').select('*').eq('id', customerId).maybeSingle();
    } catch (_) {
      response = null;
    }
  }

  // Fallback 3: In-memory cache from customers list provider
  if (response == null) {
    final cached = ref
        .read(customersNotifierProvider)
        .valueOrNull
        ?.where((c) => c.id == customerId)
        .firstOrNull;
    if (cached != null) return cached;

    throw Exception('Customer not found or access restricted.');
  }

  return Customer.fromJson(response as Map<String, dynamic>);
});

final customerFirmProfilesProvider =
    FutureProvider.autoDispose.family<List<Customer>, String>((ref, customerId) async {
  if (AppConfig.supabaseUrl.contains('your-project-ref')) return [];
  final rows = await ref.watch(supabaseClientProvider)
      .from('customers')
      .select()
      .eq('parent_customer_id', customerId)
      .isFilter('deleted_at', null)
      .order('customer_name');
  return rows.map(Customer.fromJson).toList();
});

// Create customer
final createCustomerProvider =
    FutureProvider.family<Customer, Map<String, dynamic>>((ref, data) async {
  final supabase = ref.watch(supabaseClientProvider);
  final userId = supabase.auth.currentUser!.id;

  final response = await supabase
      .from('customers')
      .insert({
        ...data,
        'created_by': userId,
      })
      .select()
      .single();

  return Customer.fromJson(response);
});

List<Customer> _getMockCustomers() {
  final now = DateTime.now();
  return [
    Customer(
      id: 'c1',
      companyName: 'Apex Industries',
      contactPerson: 'Rahul Sharma',
      phone: '+91 98765 43210',
      email: 'rahul@apex.com',
      address: 'Industrial Area Phase 1, New Delhi',
      gstNumber: '07AAAAA1111A1Z1',
      createdBy: 'u1',
      createdAt: now,
      updatedAt: now,
      pipelines: const [],
    ),
    Customer(
      id: 'c2',
      companyName: 'Vertex Solutions',
      contactPerson: 'Priya Patel',
      phone: '+91 87654 32109',
      email: 'priya@vertex.com',
      address: 'GIDC Industrial Estate, Vadodara',
      gstNumber: '24BBBBB2222B2Z2',
      createdBy: 'u1',
      createdAt: now,
      updatedAt: now,
      pipelines: const [],
    ),
  ];
}
