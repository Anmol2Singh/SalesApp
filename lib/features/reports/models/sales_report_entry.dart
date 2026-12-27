// lib/features/reports/models/sales_report_entry.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/profile.dart';
import '../../../core/models/user_role.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../screens/user_activity_report_screen.dart';

/// Returns true for users allowed to view all staff's sales reports
/// (Admin, Super Admin, Manager). Sales Staff & Sales Head only see their own.
bool isSalesReportPrivileged(Profile? p) {
  if (p == null) return false;
  final allRoles = <UserRole>{p.primaryRole, ...p.roles};
  return allRoles.contains(UserRole.admin) ||
      allRoles.contains(UserRole.superAdmin) ||
      allRoles.contains(UserRole.manager);
}

enum SalesReportRoleFilter {
  all('All'),
  salesStaff('Sales Staff'),
  salesHead('Sales Head'),
  crmStaff('CRM Staff'),
  admins('Admins');

  final String label;
  const SalesReportRoleFilter(this.label);

  bool matchesProfile(Profile p) {
    final allRoles = <UserRole>{p.primaryRole, ...p.roles};
    switch (this) {
      case SalesReportRoleFilter.all:
        return true;
      case SalesReportRoleFilter.salesStaff:
        return allRoles.contains(UserRole.sales);
      case SalesReportRoleFilter.salesHead:
        return allRoles.contains(UserRole.salesHead);
      case SalesReportRoleFilter.crmStaff:
        return allRoles.contains(UserRole.crmStaff) ||
            allRoles.contains(UserRole.manager);
      case SalesReportRoleFilter.admins:
        return allRoles.contains(UserRole.admin) ||
            allRoles.contains(UserRole.superAdmin);
    }
  }
}

enum SalesReportDateRange {
  today('Today'),
  thisWeek('This Week'),
  thisMonth('This Month'),
  thisYear('This Year'),
  custom('Custom Range');

  final String label;
  const SalesReportDateRange(this.label);
}

enum SalesReportColumn {
  sno('S. No.'),
  quoteNumber('Quotation No.'),
  sentAt('Sent Date & Time'),
  customerName('Customer'),
  productName('Product Name'),
  salesPerson('Sales Person'),
  totalAmount('Quote Value (₹)'),
  status('Status'),
  approvedBy('Approved By'),
  prospectLastComm('Prospect Last Comm'),
  prospectLastCommAt('Prospect Comm Date & Time'),
  leadLastComm('Lead Last Comm'),
  leadLastCommAt('Lead Comm Date & Time');

  final String label;
  const SalesReportColumn(this.label);
}

class SalesReportFilter {
  final SalesReportRoleFilter roleFilter;
  final String? selectedUserId; // null = All matching role
  final SalesReportDateRange dateRange;
  final DateTime? customStart;
  final DateTime? customEnd;

  const SalesReportFilter({
    this.roleFilter = SalesReportRoleFilter.all,
    this.selectedUserId,
    this.dateRange = SalesReportDateRange.thisMonth,
    this.customStart,
    this.customEnd,
  });

  (DateTime, DateTime) resolveBounds() {
    final now = DateTime.now();
    switch (dateRange) {
      case SalesReportDateRange.today:
        return (
          DateTime(now.year, now.month, now.day),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case SalesReportDateRange.thisWeek:
        final start = DateTime(now.year, now.month, now.day - (now.weekday - 1));
        return (start, DateTime(now.year, now.month, now.day, 23, 59, 59));
      case SalesReportDateRange.thisMonth:
        return (
          DateTime(now.year, now.month, 1),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case SalesReportDateRange.thisYear:
        return (
          DateTime(now.year, 1, 1),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case SalesReportDateRange.custom:
        final s = customStart ?? DateTime(now.year, now.month, 1);
        final e = customEnd ?? now;
        return (
          DateTime(s.year, s.month, s.day),
          DateTime(e.year, e.month, e.day, 23, 59, 59),
        );
    }
  }

  SalesReportFilter copyWith({
    SalesReportRoleFilter? roleFilter,
    String? selectedUserId,
    bool clearSelectedUser = false,
    SalesReportDateRange? dateRange,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    return SalesReportFilter(
      roleFilter: roleFilter ?? this.roleFilter,
      selectedUserId:
          clearSelectedUser ? null : (selectedUserId ?? this.selectedUserId),
      dateRange: dateRange ?? this.dateRange,
      customStart: customStart ?? this.customStart,
      customEnd: customEnd ?? this.customEnd,
    );
  }
}

class SalesReportEntry {
  final String quotationId;
  final String quoteNumber;
  final String status;
  final DateTime sentAt;
  final double totalAmount;
  final String customerName;
  final String? customerPhone;
  final String? dealId;
  final String productName;
  final String? salesPersonId;
  final String salesPersonName;
  final String? approvedByName;
  final DateTime? approvedAt;
  final String? prospectLastCommSummary;
  final DateTime? prospectLastCommAt;
  final String? leadLastCommSummary;
  final DateTime? leadLastCommAt;

  const SalesReportEntry({
    required this.quotationId,
    required this.quoteNumber,
    required this.status,
    required this.sentAt,
    required this.totalAmount,
    required this.customerName,
    this.customerPhone,
    this.dealId,
    required this.productName,
    this.salesPersonId,
    required this.salesPersonName,
    this.approvedByName,
    this.approvedAt,
    this.prospectLastCommSummary,
    this.prospectLastCommAt,
    this.leadLastCommSummary,
    this.leadLastCommAt,
  });

  bool get isApproved =>
      status.toLowerCase() == 'confirmed' ||
      status.toLowerCase() == 'approved' ||
      approvedByName != null;
}

final salesReportFilterProvider =
    StateProvider.autoDispose<SalesReportFilter>(
  (ref) => const SalesReportFilter(),
);

String _cleanPhone(String? raw) {
  if (raw == null) return '';
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

final salesReportEntriesProvider =
    FutureProvider.autoDispose<List<SalesReportEntry>>((ref) async {
  final filter = ref.watch(salesReportFilterProvider);
  final supabase = ref.watch(supabaseClientProvider);
  final currentProfile = ref.watch(currentProfileProvider);
  final canViewAll = isSalesReportPrivileged(currentProfile);
  final profiles = await ref.watch(allUsersProvider.future);

  final profileById = <String, Profile>{for (final p in profiles) p.id: p};
  final (start, end) = filter.resolveBounds();

  // Fetch quotations + pipelines + leads + prospects + communications in parallel
  final results = await Future.wait([
    supabase
        .from('quotations')
        .select(
            'id, pipeline_id, quotation_number, status, grand_total, line_items, customer_name, customer_phone, party_contact_person, shipping_name, salesman, confirmed_by, confirmed_at, approved_by, approved_at, created_at, updated_at, products(name), sales_pipelines(id, deal_id, customer_id, created_by, customers(customer_name, company_name, phone), products(name))')
        .isFilter('deleted_at', null)
        .gte('created_at', start.toUtc().toIso8601String())
        .lte('created_at', end.toUtc().toIso8601String())
        .order('created_at', ascending: false),
    supabase.from('crm_leads').select(
        'id, prospect_id, prospect_name, product_name, assigned_to, created_by, converted_to_customer_id'),
    supabase
        .from('crm_prospects')
        .select('id, name, phone, company, created_at, converted_to_lead_id'),
    supabase
        .from('crm_communications')
        .select('id, lead_id, type, summary, created_at')
        .order('created_at', ascending: false)
        .limit(2000),
  ]);

  final quotes = List<Map<String, dynamic>>.from(results[0] as List);
  final leads = List<Map<String, dynamic>>.from(results[1] as List);
  final prospects = List<Map<String, dynamic>>.from(results[2] as List);
  final comms = List<Map<String, dynamic>>.from(results[3] as List);

  // Latest communication per lead_id
  final latestCommByLead = <String, Map<String, dynamic>>{};
  for (final c in comms) {
    final lid = c['lead_id']?.toString();
    if (lid == null || lid.isEmpty) continue;
    latestCommByLead.putIfAbsent(lid, () => c);
  }

  // Index leads by id & converted_to_customer_id
  final leadById = <String, Map<String, dynamic>>{};
  final leadByCustomerId = <String, Map<String, dynamic>>{};
  for (final l in leads) {
    final lid = l['id']?.toString();
    if (lid != null && lid.isNotEmpty) leadById[lid] = l;
    final cid = l['converted_to_customer_id']?.toString();
    if (cid != null && cid.isNotEmpty) {
      leadByCustomerId.putIfAbsent(cid, () => l);
    }
  }

  // Index prospects by id, converted_to_lead_id, and phone
  final prospectById = <String, Map<String, dynamic>>{};
  final prospectByLeadId = <String, Map<String, dynamic>>{};
  final prospectByPhone = <String, Map<String, dynamic>>{};
  for (final pr in prospects) {
    final pid = pr['id']?.toString();
    if (pid != null && pid.isNotEmpty) prospectById[pid] = pr;
    final lid = pr['converted_to_lead_id']?.toString();
    if (lid != null && lid.isNotEmpty) prospectByLeadId[lid] = pr;
    final ph = _cleanPhone(pr['phone']?.toString());
    if (ph.isNotEmpty) prospectByPhone.putIfAbsent(ph, () => pr);
  }

  // Keep ONLY the final/latest revision per base quotation number
  final revRegex = RegExp(r'-R(\d+)$', caseSensitive: false);
  String baseQuoteNo(String raw) => raw.replaceFirst(revRegex, '').trim().toUpperCase();
  int revisionNum(String raw) {
    final m = revRegex.firstMatch(raw.trim());
    return m == null ? 0 : (int.tryParse(m.group(1)!) ?? 0);
  }

  final finalQuoteByBase = <String, Map<String, dynamic>>{};
  for (final q in quotes) {
    final qNo = (q['quotation_number']?.toString() ?? '').trim();
    if (qNo.isEmpty) continue;
    final key = baseQuoteNo(qNo);
    final existing = finalQuoteByBase[key];
    if (existing == null) {
      finalQuoteByBase[key] = q;
      continue;
    }
    final curRev = revisionNum(qNo);
    final exNo = (existing['quotation_number']?.toString() ?? '').trim();
    final exRev = revisionNum(exNo);
    if (curRev > exRev) {
      finalQuoteByBase[key] = q;
    } else if (curRev == exRev) {
      final curAt = DateTime.tryParse(q['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final exAt = DateTime.tryParse(existing['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      if (curAt.isAfter(exAt)) {
        finalQuoteByBase[key] = q;
      }
    }
  }

  String firstLineItemName(dynamic rawLineItems) {
    if (rawLineItems is List && rawLineItems.isNotEmpty) {
      final first = rawLineItems.first;
      if (first is Map) {
        for (final k in const ['description', 'item_name', 'name', 'title']) {
          final v = first[k]?.toString().trim() ?? '';
          if (v.isNotEmpty) return v;
        }
      }
    }
    return '';
  }

  final entries = <SalesReportEntry>[];
  for (final q in finalQuoteByBase.values) {
    final pipe = q['sales_pipelines'] is Map
        ? Map<String, dynamic>.from(q['sales_pipelines'] as Map)
        : null;
    final customer = pipe?['customers'] is Map
        ? Map<String, dynamic>.from(pipe!['customers'] as Map)
        : null;
    final pipeProduct = pipe?['products'] is Map
        ? Map<String, dynamic>.from(pipe!['products'] as Map)
        : null;
    final quoteProduct = q['products'] is Map
        ? Map<String, dynamic>.from(q['products'] as Map)
        : null;

    final salesPersonId = pipe?['created_by']?.toString();
    final salesProfile =
        salesPersonId != null ? profileById[salesPersonId] : null;
    final creatorName = salesProfile?.fullName.trim() ?? '';
    final assignedSalesman = (q['salesman']?.toString() ?? '').trim();

    // Combine creator & assigned salesman: show once if same, both if different
    final String displaySalesPerson;
    if (creatorName.isNotEmpty && assignedSalesman.isNotEmpty) {
      if (creatorName.toLowerCase() == assignedSalesman.toLowerCase()) {
        displaySalesPerson = creatorName;
      } else {
        displaySalesPerson = 'Created: $creatorName | Assigned: $assignedSalesman';
      }
    } else if (creatorName.isNotEmpty) {
      displaySalesPerson = creatorName;
    } else if (assignedSalesman.isNotEmpty) {
      displaySalesPerson = assignedSalesman;
    } else {
      displaySalesPerson = 'Unassigned';
    }

    // Strict self-only scoping for Sales Staff & Sales Head (non-admins)
    if (!canViewAll) {
      final myId = currentProfile?.id;
      final myName = currentProfile?.fullName.trim().toLowerCase() ?? '';
      final isCreator = myId != null && salesPersonId == myId;
      final isAssigned = myName.isNotEmpty &&
          assignedSalesman.toLowerCase() == myName;
      if (!isCreator && !isAssigned) {
        continue;
      }
    } else {
      // Apply role filter (admins / managers only)
      if (filter.roleFilter != SalesReportRoleFilter.all) {
        if (salesProfile == null ||
            !filter.roleFilter.matchesProfile(salesProfile)) {
          continue;
        }
      }
      // Apply specific user filter (admins / managers only)
      if (filter.selectedUserId != null &&
          filter.selectedUserId!.isNotEmpty &&
          salesPersonId != filter.selectedUserId) {
        continue;
      }
    }

    final approvedById =
        (q['approved_by'] ?? q['confirmed_by'])?.toString();
    final approvedProfile =
        approvedById != null ? profileById[approvedById] : null;

    final custId = pipe?['customer_id']?.toString();
    final custPhone = (q['customer_phone']?.toString() ?? '').trim().isNotEmpty
        ? q['customer_phone'].toString().trim()
        : customer?['phone']?.toString();
    final custPhoneClean = _cleanPhone(custPhone);

    final prospectByCustomerPhone =
        custPhoneClean.isNotEmpty ? prospectByPhone[custPhoneClean] : null;
    final lead = (custId != null ? leadByCustomerId[custId] : null) ??
        (prospectByCustomerPhone?['converted_to_lead_id'] != null
            ? leadById[prospectByCustomerPhone!['converted_to_lead_id'].toString()]
            : null);
    final leadId = lead?['id']?.toString();
    final leadComm = leadId != null ? latestCommByLead[leadId] : null;

    final prospectIdFromLead = lead?['prospect_id']?.toString();
    final prospect = (prospectIdFromLead != null
            ? prospectById[prospectIdFromLead]
            : null) ??
        (leadId != null ? prospectByLeadId[leadId] : null) ??
        prospectByCustomerPhone;

    // Resolve actual customer name from quotation, pipeline customer, shipping, contact, lead, or prospect
    final custNameCandidates = <String?>[
      q['customer_name']?.toString(),
      customer?['company_name']?.toString(),
      customer?['customer_name']?.toString(),
      q['shipping_name']?.toString(),
      q['party_contact_person']?.toString(),
      lead?['prospect_name']?.toString(),
      prospect?['name']?.toString(),
    ];
    final custName = custNameCandidates
            .map((e) => e?.trim() ?? '')
            .firstWhere((e) => e.isNotEmpty, orElse: () => 'Unassigned');

    final prospectCommAt = prospect != null
        ? DateTime.tryParse(prospect['created_at']?.toString() ?? '')
        : null;
    final prospectSummary = prospect != null
        ? 'Prospect created${(prospect['company']?.toString() ?? '').isNotEmpty ? ' · ${prospect['company']}' : ''}'
        : null;

    final leadCommAt = leadComm != null
        ? DateTime.tryParse(leadComm['created_at']?.toString() ?? '')
        : null;
    final leadCommSummary = leadComm != null
        ? '${leadComm['type'] ?? 'Update'}: ${leadComm['summary'] ?? ''}'.trim()
        : null;

    final sentAt =
        DateTime.tryParse(q['created_at']?.toString() ?? '') ?? DateTime.now();
    final approvedAt =
        DateTime.tryParse((q['approved_at'] ?? q['confirmed_at'])?.toString() ?? '');

    entries.add(
      SalesReportEntry(
        quotationId: q['id'].toString(),
        quoteNumber: (q['quotation_number']?.toString() ?? '').trim().isNotEmpty
            ? q['quotation_number'].toString().trim()
            : 'Q-${q['id'].toString().substring(0, 6).toUpperCase()}',
        status: q['status']?.toString() ?? 'sent',
        sentAt: sentAt,
        totalAmount: (q['grand_total'] as num?)?.toDouble() ?? 0,
        customerName: custName,
        customerPhone: custPhone,
        dealId: pipe?['deal_id']?.toString(),
        productName: () {
          final baseProd = (quoteProduct?['name']?.toString() ?? '').trim().isNotEmpty
              ? quoteProduct!['name'].toString().trim()
              : ((pipeProduct?['name']?.toString() ?? '').trim().isNotEmpty
                  ? pipeProduct!['name'].toString().trim()
                  : ((lead?['product_name']?.toString() ?? '').trim()));
          final firstItem = firstLineItemName(q['line_items']);
          if (baseProd.isNotEmpty && firstItem.isNotEmpty) {
            if (firstItem.toLowerCase().contains(baseProd.toLowerCase())) {
              return firstItem;
            }
            return '$baseProd - $firstItem';
          }
          if (firstItem.isNotEmpty) return firstItem;
          if (baseProd.isNotEmpty) return baseProd;
          return '-';
        }(),
        salesPersonId: salesPersonId,
        salesPersonName: displaySalesPerson,
        approvedByName: approvedProfile?.fullName,
        approvedAt: approvedAt,
        prospectLastCommSummary: prospectSummary,
        prospectLastCommAt: prospectCommAt,
        leadLastCommSummary: leadCommSummary,
        leadLastCommAt: leadCommAt,
      ),
    );
  }

  return entries;
});
