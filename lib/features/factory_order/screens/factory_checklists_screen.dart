// lib/features/factory_order/screens/factory_checklists_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/user_role.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../../project_manager/presentation/tabs/pm_swh_checklist_tab.dart';
import '../../project_manager/providers/pm_providers.dart';

class _FactoryChecklistSummary {
  final String projectId;
  final String customerName;
  final String? siteAddress;
  final String? orderType;
  final String? itemName;
  final String? itemQty;
  final String? tankType;
  final String? tankNos;
  final int checklistCount;
  final int pendingCount;

  const _FactoryChecklistSummary({
    required this.projectId,
    required this.customerName,
    this.siteAddress,
    this.orderType,
    this.itemName,
    this.itemQty,
    this.tankType,
    this.tankNos,
    this.checklistCount = 0,
    this.pendingCount = 0,
  });
}

final factoryChecklistProjectsProvider =
    FutureProvider.autoDispose<List<_FactoryChecklistSummary>>((ref) async {
  final supabase = ref.watch(supabaseClientProvider);

  // Fetch non-financial project fields + checklist counts in parallel
  final results = await Future.wait([
    supabase
        .from('pm_projects')
        .select(
            'id, site_name, address, order_type, hp_type, hp_qty, tank_type, tank_qty, created_at')
        .order('created_at', ascending: false),
    supabase
        .from('pm_swh_checklist')
        .select('project_id, req_qty, dispatch_qty, dispatch_yes_no'),
  ]);

  final projRows = List<Map<String, dynamic>>.from(results[0] as List);
  final checkRows = List<Map<String, dynamic>>.from(results[1] as List);

  final countMap = <String, int>{};
  final pendingMap = <String, int>{};
  for (final row in checkRows) {
    final pid = row['project_id']?.toString();
    if (pid == null || pid.isEmpty) continue;
    countMap[pid] = (countMap[pid] ?? 0) + 1;
    final req = (row['req_qty'] as num?)?.toDouble() ?? 0;
    final disp = (row['dispatch_qty'] as num?)?.toDouble() ?? 0;
    final isDisp = row['dispatch_yes_no'] == true;
    if (!isDisp && (req - disp) > 0) {
      pendingMap[pid] = (pendingMap[pid] ?? 0) + 1;
    }
  }

  return projRows.map((p) {
    final id = p['id'].toString();
    return _FactoryChecklistSummary(
      projectId: id,
      customerName: (p['site_name']?.toString() ?? '').trim().isNotEmpty
          ? p['site_name'].toString().trim()
          : 'Customer',
      siteAddress: (p['address']?.toString() ?? '').trim().isNotEmpty
          ? p['address'].toString().trim()
          : null,
      orderType: (p['order_type']?.toString() ?? '').trim().isNotEmpty
          ? p['order_type'].toString().trim()
          : null,
      itemName: (p['hp_type']?.toString() ?? '').trim().isNotEmpty
          ? p['hp_type'].toString().trim()
          : null,
      itemQty: p['hp_qty']?.toString(),
      tankType: (p['tank_type']?.toString() ?? '').trim().isNotEmpty
          ? p['tank_type'].toString().trim()
          : null,
      tankNos: p['tank_qty']?.toString(),
      checklistCount: countMap[id] ?? 0,
      pendingCount: pendingMap[id] ?? 0,
    );
  }).toList();
});

class FactoryChecklistsScreen extends ConsumerStatefulWidget {
  const FactoryChecklistsScreen({super.key});

  @override
  ConsumerState<FactoryChecklistsScreen> createState() =>
      _FactoryChecklistsScreenState();
}

class _FactoryChecklistsScreenState
    extends ConsumerState<FactoryChecklistsScreen> {
  String _search = '';
  bool _onlyWithItems = false;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final isFactory = profile != null &&
        (profile.primaryRole == UserRole.factory ||
            profile.roles.contains(UserRole.factory));

    if (!isFactory) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Customer Checklists')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This section is available only for Factory Staff.',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    final projectsAsync = ref.watch(factoryChecklistProjectsProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          // Clean Dark-Navy Hero Header
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF1E1B4B), Color(0xFF312E81)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    if (MediaQuery.sizeOf(context).width < 900)
                      IconButton(
                        tooltip: 'Back',
                        color: Colors.white,
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () {
                          if (context.canPop()) context.pop();
                        },
                      ),
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(LucideIcons.listChecks,
                          color: Colors.white, size: 21),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Customer Checklists',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'Synced live with Finance technical checklists',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      color: Colors.white,
                      icon: const Icon(LucideIcons.refreshCw, size: 19),
                      onPressed: () =>
                          ref.invalidate(factoryChecklistProjectsProvider),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Expanded(
            child: projectsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Could not load checklists.\n$e',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ),
              data: (allProjects) {
                final q = _search.trim().toLowerCase();
                final filtered = allProjects.where((p) {
                  if (_onlyWithItems && p.checklistCount == 0) return false;
                  if (q.isEmpty) return true;
                  return '${p.customerName} ${p.siteAddress ?? ''} ${p.itemName ?? ''} ${p.tankType ?? ''} ${p.orderType ?? ''}'
                      .toLowerCase()
                      .contains(q);
                }).toList();

                final withChecklist =
                    allProjects.where((p) => p.checklistCount > 0).length;
                final withPending =
                    allProjects.where((p) => p.pendingCount > 0).length;

                return RefreshIndicator(
                  onRefresh: () async =>
                      ref.refresh(factoryChecklistProjectsProvider.future),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    children: [
                      // KPI Chips
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _KpiPill(
                            icon: LucideIcons.users,
                            label: '${allProjects.length} Customers',
                            color: AppColors.primary,
                          ),
                          _KpiPill(
                            icon: LucideIcons.listChecks,
                            label: '$withChecklist With Checklist',
                            color: const Color(0xFF2563EB),
                          ),
                          _KpiPill(
                            icon: LucideIcons.clock3,
                            label: '$withPending Pending Dispatch',
                            color: const Color(0xFFD97706),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Search + Filter
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              decoration: InputDecoration(
                                hintText:
                                    'Search customer, item name, tank type, site...',
                                prefixIcon:
                                    const Icon(LucideIcons.search, size: 18),
                                filled: true,
                                fillColor: Colors.white,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide:
                                      const BorderSide(color: AppColors.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide:
                                      const BorderSide(color: AppColors.border),
                                ),
                              ),
                              onChanged: (v) => setState(() => _search = v),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilterChip(
                            label: const Text('Has Items',
                                style: TextStyle(fontSize: 12)),
                            selected: _onlyWithItems,
                            onSelected: (v) =>
                                setState(() => _onlyWithItems = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (filtered.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(36),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Column(
                            children: [
                              Icon(LucideIcons.clipboardList,
                                  size: 38, color: AppColors.textSecondary),
                              SizedBox(height: 10),
                              Text(
                                'No matching customer checklists found.',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        for (final p in filtered)
                          _CustomerChecklistCard(
                            summary: p,
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      _FactoryChecklistDetailScreen(summary: p),
                                ),
                              );
                              ref.invalidate(factoryChecklistProjectsProvider);
                            },
                          ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FactoryChecklistDetailScreen extends ConsumerWidget {
  final _FactoryChecklistSummary summary;
  const _FactoryChecklistDetailScreen({required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          summary.customerName,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh checklist',
            icon: const Icon(LucideIcons.refreshCw, size: 19),
            onPressed: () {
              ref.invalidate(pmChecklistItemsProvider(summary.projectId));
              ref.invalidate(factoryChecklistProjectsProvider);
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Non-financial customer & product summary header
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if ((summary.orderType ?? '').isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            summary.orderType!.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0369A1),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          summary.customerName,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((summary.siteAddress ?? '').isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(LucideIcons.mapPin,
                            size: 13, color: AppColors.textSecondary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            summary.siteAddress!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if ((summary.itemName ?? '').isNotEmpty)
                        _SpecPill('Item Name: ${summary.itemName}'),
                      if ((summary.itemQty ?? '').isNotEmpty)
                        _SpecPill('Qty: ${summary.itemQty}'),
                      if ((summary.tankType ?? '').isNotEmpty)
                        _SpecPill('Tank Type: ${summary.tankType}'),
                      if ((summary.tankNos ?? '').isNotEmpty)
                        _SpecPill('Nos: ${summary.tankNos}'),
                    ],
                  ),
                ],
              ),
            ),

            // Exact same Finance Checklist widget (100% live sync!)
            Expanded(
              child: PmSwhChecklistTab(
                projectId: summary.projectId,
                onRefresh: () {
                  ref.invalidate(pmChecklistItemsProvider(summary.projectId));
                  ref.invalidate(factoryChecklistProjectsProvider);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerChecklistCard extends StatelessWidget {
  final _FactoryChecklistSummary summary;
  final VoidCallback onTap;

  const _CustomerChecklistCard({
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasItems = summary.checklistCount > 0;
    final hasPending = summary.pendingCount > 0;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          summary.customerName,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if ((summary.orderType ?? '').isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F2FE),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              summary.orderType!.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0369A1),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if ((summary.siteAddress ?? '').isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        summary.siteAddress!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if ((summary.itemName ?? '').isNotEmpty)
                          _SpecPill('Item: ${summary.itemName}'),
                        if ((summary.itemQty ?? '').isNotEmpty)
                          _SpecPill('Qty: ${summary.itemQty}'),
                        if ((summary.tankNos ?? '').isNotEmpty)
                          _SpecPill('Nos: ${summary.tankNos}'),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: !hasItems
                                ? Colors.grey.shade100
                                : hasPending
                                    ? const Color(0xFFFEF3C7)
                                    : const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            !hasItems
                                ? 'No checklist items'
                                : hasPending
                                    ? '${summary.checklistCount} items · ${summary.pendingCount} pending'
                                    : '${summary.checklistCount} items · Dispatched',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: !hasItems
                                  ? Colors.grey.shade600
                                  : hasPending
                                      ? const Color(0xFFB45309)
                                      : const Color(0xFF15803D),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(LucideIcons.chevronRight,
                  size: 20, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpecPill extends StatelessWidget {
  final String text;
  const _SpecPill(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Color(0xFF1D4ED8),
        ),
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _KpiPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
