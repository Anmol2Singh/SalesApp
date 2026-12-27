// lib/features/warehouse/screens/warehouse_item_timeline_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme/app_theme.dart';
import '../models/warehouse_models.dart';
import '../providers/warehouse_providers.dart';

class WarehouseItemTimelineScreen extends ConsumerWidget {
  final String warehouseId;
  final String warehouseItemId;
  final WarehouseItem? initialItem;
  final Warehouse? initialWarehouse;

  const WarehouseItemTimelineScreen({
    super.key,
    required this.warehouseId,
    required this.warehouseItemId,
    this.initialItem,
    this.initialWarehouse,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timelineAsync =
        ref.watch(warehouseItemTimelineProvider(warehouseItemId));
    final itemsAsync = ref.watch(warehouseItemsProvider(warehouseId));
    final warehouseAsync = ref.watch(warehouseDetailProvider(warehouseId));

    final item = itemsAsync.asData?.value
            .where((i) => i.id == warehouseItemId)
            .firstOrNull ??
        initialItem;
    final warehouse = warehouseAsync.asData?.value ?? initialWarehouse;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Item Stock Timeline'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () =>
                ref.invalidate(warehouseItemTimelineProvider(warehouseItemId)),
            icon: const Icon(LucideIcons.refreshCw, size: 19),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(warehouseItemTimelineProvider(warehouseItemId));
          ref.invalidate(warehouseItemsProvider(warehouseId));
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Hero summary card
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1E293B), Color(0xFF334155)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (warehouse != null)
                            Row(
                              children: [
                                const Icon(LucideIcons.warehouse,
                                    size: 14, color: Colors.white70),
                                const SizedBox(width: 6),
                                Text(
                                  '${warehouse.name} · ${warehouse.location}',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: 8),
                          Text(
                            item?.itemName ?? 'Item',
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Available Qty',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${item?.formattedQty ?? '0'} ${item?.uom ?? 'NOS'}',
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if ((item?.hsnSac ?? '').trim().isNotEmpty) ...[
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'HSN / SAC',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.white70,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item!.hsnSac!,
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    const Text(
                      'Transaction History',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),

                    timelineAsync.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (e, _) => Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Error loading timeline: $e'),
                      ),
                      data: (txs) {
                        if (txs.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(28),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: const Column(
                              children: [
                                Icon(LucideIcons.history,
                                    size: 36, color: AppColors.textSecondary),
                                SizedBox(height: 10),
                                Text(
                                  'No stock transactions yet.',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            children: [
                              for (final (idx, tx) in txs.indexed)
                                _TimelineRow(
                                  tx: tx,
                                  uom: item?.uom ?? 'NOS',
                                  isFirst: idx == 0,
                                  isLast: idx == txs.length - 1,
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final WarehouseStockTransaction tx;
  final String uom;
  final bool isFirst;
  final bool isLast;

  const _TimelineRow({
    required this.tx,
    required this.uom,
    required this.isFirst,
    required this.isLast,
  });

  @override
  Widget build(BuildContext context) {
    final isPositive = tx.changeQty > 0;
    final isNegative = tx.changeQty < 0;
    final isAdded = tx.transactionType == 'added';
    final isDeal = tx.transactionType == 'deal_deduction';

    final Color accent;
    final IconData icon;
    if (isDeal || isNegative) {
      accent = const Color(0xFFDC2626);
      icon = isDeal ? LucideIcons.arrowUpRight : LucideIcons.trendingDown;
    } else if (isPositive) {
      accent = const Color(0xFF16A34A);
      icon = LucideIcons.arrowDownLeft;
    } else if (isAdded) {
      accent = AppColors.primary;
      icon = LucideIcons.packagePlus;
    } else {
      accent = const Color(0xFF2563EB);
      icon = LucideIcons.slidersHorizontal;
    }

    final deltaStr = isPositive
        ? '+${WarehouseStockTransaction.fmtQty(tx.changeQty)}'
        : isNegative
            ? WarehouseStockTransaction.fmtQty(tx.changeQty)
            : '0';

    final dateStr =
        DateFormat('dd MMM yyyy · h:mm a').format(tx.createdAt.toLocal());

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Vertical UPI-style spine + icon node
          SizedBox(
            width: 38,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: 2,
                    color: isFirst ? Colors.transparent : AppColors.border,
                  ),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 16, color: accent),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: isLast ? Colors.transparent : AppColors.border,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Details card content
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                border: isLast
                    ? null
                    : const Border(
                        bottom: BorderSide(color: AppColors.border, width: 0.8),
                      ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tx.title,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dateStr,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        if ((tx.referenceLabel ?? '').isNotEmpty ||
                            (tx.notes ?? '').isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if ((tx.referenceLabel ?? '').isNotEmpty)
                                tx.referenceLabel!,
                              if ((tx.notes ?? '').isNotEmpty) tx.notes!,
                            ].join(' · '),
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        if ((tx.createdByName ?? '').isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            'By ${tx.createdByName}',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$deltaStr $uom',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${WarehouseStockTransaction.fmtQty(tx.previousQty)} → ${WarehouseStockTransaction.fmtQty(tx.newQty)}',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
