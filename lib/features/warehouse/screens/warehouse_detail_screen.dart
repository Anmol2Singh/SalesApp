// lib/features/warehouse/screens/warehouse_detail_screen.dart

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/models/inventory_item.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/export_preview_dialog.dart';
import '../../admin/providers/inventory_provider.dart';
import '../models/warehouse_models.dart';
import '../providers/warehouse_providers.dart';

class WarehouseDetailScreen extends ConsumerStatefulWidget {
  final String warehouseId;
  final Warehouse? initialWarehouse;

  const WarehouseDetailScreen({
    super.key,
    required this.warehouseId,
    this.initialWarehouse,
  });

  @override
  ConsumerState<WarehouseDetailScreen> createState() =>
      _WarehouseDetailScreenState();
}

class _WarehouseDetailScreenState extends ConsumerState<WarehouseDetailScreen> {
  String _search = '';
  bool _isEditQtyMode = false;
  bool _saving = false;
  bool _working = false;

  final Map<String, TextEditingController> _qtyControllers = {};
  final Map<String, double> _editedQty = {};

  @override
  void dispose() {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _enterEditQtyMode(List<WarehouseItem> items) {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    _qtyControllers.clear();
    _editedQty.clear();
    for (final item in items) {
      final intVal = item.quantity.round();
      _editedQty[item.id] = intVal.toDouble();
      _qtyControllers[item.id] = TextEditingController(text: intVal.toString());
    }
    setState(() => _isEditQtyMode = true);
  }

  void _cancelEditQtyMode() {
    setState(() => _isEditQtyMode = false);
  }

  void _stepQty(String itemId, int delta) {
    final current = (_editedQty[itemId] ?? 0).round();
    final next = (current + delta).clamp(0, 9999999);
    _editedQty[itemId] = next.toDouble();
    final text = next.toString();
    _qtyControllers[itemId]?.text = text;
    _qtyControllers[itemId]?.selection =
        TextSelection.fromPosition(TextPosition(offset: text.length));
    setState(() {});
  }

  Future<void> _saveEditedQty(List<WarehouseItem> items) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final changed =
          await ref.read(warehouseRepositoryProvider).saveEditedQuantities(
                warehouseId: widget.warehouseId,
                currentItems: items,
                updatedQtyMap: _editedQty,
              );
      ref.invalidate(warehouseItemsProvider(widget.warehouseId));
      ref.invalidate(warehouseDetailProvider(widget.warehouseId));
      ref.invalidate(warehousesProvider);
      if (mounted) {
        setState(() => _isEditQtyMode = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.success,
            content: Text(
              changed == 0
                  ? 'No quantity changes to save.'
                  : 'Updated quantities for $changed item${changed == 1 ? '' : 's'}.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error saving quantities: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openAddItemsDialog(List<WarehouseItem> existingItems) async {
    final existingNames = {
      for (final e in existingItems) e.itemName.trim().toLowerCase(),
    };
    final invAsync = ref.read(inventoryProvider);
    List<InventoryItem> allInventory;
    if (invAsync.hasValue) {
      allInventory = invAsync.requireValue;
    } else {
      setState(() => _working = true);
      try {
        allInventory = await ref.read(inventoryProvider.future);
      } finally {
        if (mounted) setState(() => _working = false);
      }
    }
    if (!mounted) return;

    final selected = await showDialog<List<InventoryItem>>(
      context: context,
      builder: (_) => _InventoryMultiSelectDialog(
        inventoryItems: allInventory,
        existingNames: existingNames,
      ),
    );
    if (selected == null || selected.isEmpty || !mounted) return;

    setState(() => _working = true);
    try {
      final added = await ref
          .read(warehouseRepositoryProvider)
          .addInventoryItems(warehouseId: widget.warehouseId, items: selected);
      ref.invalidate(warehouseItemsProvider(widget.warehouseId));
      ref.invalidate(warehouseDetailProvider(widget.warehouseId));
      ref.invalidate(warehousesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.success,
            content: Text(
                'Added $added item${added == 1 ? '' : 's'} from inventory.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error adding items: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _addAllFromInventory(List<WarehouseItem> existingItems) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Add All Inventory Items?'),
        content: const Text(
          'This will add all items from Inventory (Items only — excluding Supplementary items and Products). Existing items in this store will be skipped.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add All'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _working = true);
    try {
      final allInventory = await ref.read(inventoryProvider.future);
      final added = await ref
          .read(warehouseRepositoryProvider)
          .addInventoryItems(
              warehouseId: widget.warehouseId, items: allInventory);
      ref.invalidate(warehouseItemsProvider(widget.warehouseId));
      ref.invalidate(warehouseDetailProvider(widget.warehouseId));
      ref.invalidate(warehousesProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppColors.success,
            content: Text(
              added == 0
                  ? 'All inventory items are already in this store.'
                  : 'Added $added new item${added == 1 ? '' : 's'} from inventory.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _exportExcel(
      Warehouse warehouse, List<WarehouseItem> items) async {
    try {
      final bytes = ref
          .read(warehouseRepositoryProvider)
          .buildExportExcel(warehouse, items);
      final fileName =
          '${warehouse.name.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}_Stock.xlsx';
      final totalQty = items.fold<int>(0, (s, i) => s + i.quantity.round());
      final previewRows = <List<String>>[
        for (int i = 0; i < items.length; i++)
          [
            '${i + 1}',
            items[i].itemName,
            items[i].hsnSac ?? '',
            items[i].uom,
            '${items[i].quantity.round()}',
          ],
        ['', 'TOTAL', '', '${items.length} item${items.length == 1 ? '' : 's'}', '$totalQty'],
      ];
      if (!mounted) return;
      await ExportPreviewDialog.show(
        context,
        title: '${warehouse.name} (${warehouse.location})',
        fileName: fileName,
        headers: const ['S. No.', 'Item Name', 'HSN Code', 'Unit', 'Quantity'],
        rows: previewRows,
        fileBytes: bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _downloadTemplate(
      Warehouse warehouse, List<WarehouseItem> items) async {
    try {
      final bytes = ref
          .read(warehouseRepositoryProvider)
          .buildImportTemplateExcel(warehouse, items);
      final fileName =
          '${warehouse.name.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}_Import_Template.xlsx';
      final previewRows = items.isNotEmpty
          ? items
              .map((i) => [
                    i.itemName,
                    i.uom,
                    '${i.quantity.round()}',
                  ])
              .toList()
          : const [
              ['Sample Item 1', 'NOS', '10'],
              ['Sample Item 2', 'NOS', '25'],
            ];
      if (!mounted) return;
      await ExportPreviewDialog.show(
        context,
        title: 'Import Template — ${warehouse.name}',
        fileName: fileName,
        headers: const ['Item Name', 'Unit', 'Quantity'],
        rows: previewRows,
        fileBytes: bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Template failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  Future<void> _importExcel() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
      );
      if (files.isEmpty) return;
      final bytes = await files.first.readAsBytes();
      if (bytes.isEmpty) {
        throw StateError('Could not read the selected Excel file.');
      }

      setState(() => _working = true);
      final inventoryItems = await ref.read(inventoryProvider.future);
      final result = await ref.read(warehouseRepositoryProvider).importExcel(
            warehouseId: widget.warehouseId,
            bytes: bytes,
            inventoryItems: inventoryItems,
          );
      ref.invalidate(warehouseItemsProvider(widget.warehouseId));
      ref.invalidate(warehouseDetailProvider(widget.warehouseId));
      ref.invalidate(warehousesProvider);

      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(LucideIcons.circleCheck,
                  color: AppColors.success, size: 22),
              SizedBox(width: 8),
              Text('Excel Import Complete'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Added: ${result.added} new item(s)'),
              const SizedBox(height: 4),
              Text('Updated: ${result.updated} existing item(s)'),
              const SizedBox(height: 4),
              Text('Skipped: ${result.skipped} duplicate/unchanged/invalid row(s)'),
              if (result.notes.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final note in result.notes)
                          Text('• $note',
                              style: const TextStyle(
                                  fontSize: 11.5, color: Color(0xFF92400E))),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              const Text(
                'Matched by Item Name (case-insensitive). Whole numbers only. All changes are logged in each item\'s timeline.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Import failed: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Color _qtyBg(double qty) {
    if (qty <= 0) return const Color(0xFFFEE2E2);
    if (qty <= 5) return const Color(0xFFFEF3C7);
    return const Color(0xFFDCFCE7);
  }

  Color _qtyFg(double qty) {
    if (qty <= 0) return const Color(0xFFB91C1C);
    if (qty <= 5) return const Color(0xFFB45309);
    return const Color(0xFF15803D);
  }

  @override
  Widget build(BuildContext context) {
    final warehouseAsync = ref.watch(warehouseDetailProvider(widget.warehouseId));
    final itemsAsync = ref.watch(warehouseItemsProvider(widget.warehouseId));

    final warehouse =
        warehouseAsync.asData?.value ?? widget.initialWarehouse;
    final items = itemsAsync.asData?.value ?? const <WarehouseItem>[];

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              warehouse?.name ?? 'Loading...',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if (warehouse != null)
              Text(
                warehouse.location,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Colors.white70,
                  fontWeight: FontWeight.w400,
                ),
              ),
          ],
        ),
        actions: [
          if (_isEditQtyMode) ...[
            TextButton(
              onPressed: _saving ? null : _cancelEditQtyMode,
              style: TextButton.styleFrom(foregroundColor: Colors.white70),
              child: const Text('Cancel'),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _saveEditedQty(items),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.primary,
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.check, size: 16),
                label: Text(_saving ? 'Saving...' : 'Save'),
              ),
            ),
          ] else
            PopupMenuButton<String>(
              tooltip: 'Store menu',
              icon: const Icon(Icons.more_vert),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              onSelected: (value) {
                switch (value) {
                  case 'edit_qty':
                    if (items.isNotEmpty) _enterEditQtyMode(items);
                    break;
                  case 'add_items':
                    _openAddItemsDialog(items);
                    break;
                  case 'add_all':
                    _addAllFromInventory(items);
                    break;
                  case 'import':
                    _importExcel();
                    break;
                  case 'template':
                    if (warehouse != null) _downloadTemplate(warehouse, items);
                    break;
                  case 'export':
                    if (warehouse != null) _exportExcel(warehouse, items);
                    break;
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'edit_qty',
                  enabled: items.isNotEmpty,
                  child: Row(
                    children: [
                      Icon(LucideIcons.slidersHorizontal,
                          size: 17,
                          color: items.isNotEmpty
                              ? AppColors.textPrimary
                              : Colors.grey),
                      const SizedBox(width: 10),
                      const Text('Edit qty'),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'add_items',
                  child: Row(
                    children: [
                      Icon(LucideIcons.packagePlus,
                          size: 17, color: AppColors.primary),
                      SizedBox(width: 10),
                      Text('Add from inventory'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'add_all',
                  child: Row(
                    children: [
                      Icon(LucideIcons.layers,
                          size: 17, color: AppColors.primary),
                      SizedBox(width: 10),
                      Text('Add all from inventory'),
                    ],
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'template',
                  enabled: warehouse != null,
                  child: Row(
                    children: [
                      Icon(LucideIcons.fileSpreadsheet,
                          size: 17,
                          color: warehouse != null
                              ? const Color(0xFF0284C7)
                              : Colors.grey),
                      const SizedBox(width: 10),
                      const Text('Import Template'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'import',
                  child: Row(
                    children: [
                      Icon(LucideIcons.fileUp,
                          size: 17, color: Color(0xFF15803D)),
                      SizedBox(width: 10),
                      Text('Excel Import'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'export',
                  enabled: warehouse != null && items.isNotEmpty,
                  child: Row(
                    children: [
                      Icon(LucideIcons.fileDown,
                          size: 17,
                          color: warehouse != null && items.isNotEmpty
                              ? const Color(0xFF2563EB)
                              : Colors.grey),
                      const SizedBox(width: 10),
                      const Text('Excel Export'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          if (_working) const LinearProgressIndicator(),
          Expanded(
            child: itemsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error loading items: $e')),
              data: (allItems) {
                if (allItems.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.primary
                                      .withValues(alpha: 0.08),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(LucideIcons.boxes,
                                    size: 38, color: AppColors.primary),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'No Items in This Store',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Add items from your Inventory (Items only — no supplementary or products).',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 20),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _working
                                      ? null
                                      : () => _openAddItemsDialog(allItems),
                                  icon: const Icon(LucideIcons.packagePlus,
                                      size: 18),
                                  label:
                                      const Text('Add Item from Inventory'),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _working
                                      ? null
                                      : () => _addAllFromInventory(allItems),
                                  icon: const Icon(LucideIcons.layers, size: 18),
                                  label: const Text(
                                      'Add All Items from Inventory'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                final q = _search.trim().toLowerCase();
                final filtered = q.isEmpty
                    ? allItems
                    : allItems
                        .where((item) =>
                            item.itemName.toLowerCase().contains(q) ||
                            (item.hsnSac ?? '').toLowerCase().contains(q))
                        .toList();

                final inStock = allItems.where((i) => i.quantity > 0).length;
                final outOfStock = allItems.length - inStock;
                final totalQty =
                    allItems.fold<double>(0, (s, i) => s + i.quantity);

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(warehouseItemsProvider(widget.warehouseId));
                    ref.invalidate(warehouseDetailProvider(widget.warehouseId));
                  },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                    children: [
                      // Summary chips
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _SummaryChip(
                            label: '${allItems.length} items',
                            icon: LucideIcons.boxes,
                            color: AppColors.primary,
                          ),
                          _SummaryChip(
                            label:
                                '${WarehouseStockTransaction.fmtQty(totalQty)} total qty',
                            icon: LucideIcons.layers,
                            color: const Color(0xFF2563EB),
                          ),
                          _SummaryChip(
                            label: '$inStock in stock',
                            icon: LucideIcons.circleCheck,
                            color: AppColors.success,
                          ),
                          if (outOfStock > 0)
                            _SummaryChip(
                              label: '$outOfStock out of stock',
                              icon: LucideIcons.circleAlert,
                              color: AppColors.error,
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Edit qty mode banner
                      if (_isEditQtyMode)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.45)),
                          ),
                          child: const Row(
                            children: [
                              Icon(LucideIcons.slidersHorizontal,
                                  size: 18, color: Color(0xFFB45309)),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Editing quantities — whole numbers only (no decimals or negatives). Use − / + or type a number, then tap Save.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                      // Search bar
                      TextField(
                        decoration: InputDecoration(
                          hintText: 'Search store items by name or HSN...',
                          prefixIcon: const Icon(LucideIcons.search,
                              size: 18, color: AppColors.textSecondary),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 11),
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
                      const SizedBox(height: 12),

                      // Regular vertical list of items
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            for (final (i, item) in filtered.indexed) ...[
                              if (i > 0)
                                const Divider(height: 1, color: AppColors.border),
                              _buildItemRow(item, warehouse),
                            ],
                          ],
                        ),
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

  Widget _buildItemRow(WarehouseItem item, Warehouse? warehouse) {
    final ctrl = _qtyControllers[item.id];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _isEditQtyMode
                      ? null
                      : () {
                          context.push(
                            '/inventory/warehouses/${widget.warehouseId}/items/${item.id}',
                            extra: {
                              'item': item,
                              'warehouse': warehouse,
                            },
                          );
                        },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.itemName,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (!_isEditQtyMode) ...[
                            const SizedBox(width: 4),
                            const Icon(LucideIcons.history,
                                size: 13, color: AppColors.textSecondary),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        children: [
                          _MetaTag('Unit: ${item.uom}'),
                          if ((item.hsnSac ?? '').trim().isNotEmpty)
                            _MetaTag('HSN: ${item.hsnSac}'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (!_isEditQtyMode)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _qtyBg(item.quantity),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${item.formattedQty} ${item.uom}',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: _qtyFg(item.quantity),
                    ),
                  ),
                ),
            ],
          ),

          // Stepper input box (+ 0 -) shown underneath each item during Edit qty mode
          if (_isEditQtyMode && ctrl != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Text(
                  'Available Qty:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Decrease',
                        onPressed: () => _stepQty(item.id, -1),
                        icon: const Icon(LucideIcons.minus, size: 17),
                      ),
                      SizedBox(
                        width: 72,
                        child: TextField(
                          controller: ctrl,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding:
                                EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                            border: InputBorder.none,
                          ),
                          onChanged: (val) {
                            final parsed = int.tryParse(val) ?? 0;
                            _editedQty[item.id] =
                                (parsed < 0 ? 0 : parsed).toDouble();
                          },
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Increase',
                        onPressed: () => _stepQty(item.id, 1),
                        icon: const Icon(LucideIcons.plus, size: 17),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  item.uom,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  const _SummaryChip({
    required this.label,
    required this.icon,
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
              fontFamily: 'Inter',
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

class _MetaTag extends StatelessWidget {
  final String text;
  const _MetaTag(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

// ── SEARCHABLE MULTI-SELECT INVENTORY DIALOG (ITEMS ONLY) ────────
class _InventoryMultiSelectDialog extends StatefulWidget {
  final List<InventoryItem> inventoryItems;
  final Set<String> existingNames;

  const _InventoryMultiSelectDialog({
    required this.inventoryItems,
    required this.existingNames,
  });

  @override
  State<_InventoryMultiSelectDialog> createState() =>
      _InventoryMultiSelectDialogState();
}

class _InventoryMultiSelectDialogState
    extends State<_InventoryMultiSelectDialog> {
  String _search = '';
  final Set<String> _selectedIds = {};

  @override
  Widget build(BuildContext context) {
    final q = _search.trim().toLowerCase();
    final filtered = widget.inventoryItems.where((i) {
      if (q.isEmpty) return true;
      return i.itemName.toLowerCase().contains(q) ||
          (i.hsnSac ?? '').toLowerCase().contains(q);
    }).toList();

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Add Items from Inventory',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 520,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Showing Inventory Items only (no Supplementary or Products).',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search inventory items...',
                prefixIcon: Icon(LucideIcons.search, size: 18),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.separated(
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final item = filtered[i];
                  final alreadyIn = widget.existingNames
                      .contains(item.itemName.trim().toLowerCase());
                  final isChecked = _selectedIds.contains(item.id);
                  return CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: alreadyIn ? true : isChecked,
                    enabled: !alreadyIn,
                    title: Text(
                      item.itemName,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: alreadyIn
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      alreadyIn
                          ? 'Already in store'
                          : 'Unit: ${item.uom ?? "NOS"}'
                              '${(item.hsnSac ?? "").isNotEmpty ? " · HSN: ${item.hsnSac}" : ""}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onChanged: alreadyIn
                        ? null
                        : (v) {
                            setState(() {
                              if (v == true) {
                                _selectedIds.add(item.id);
                              } else {
                                _selectedIds.remove(item.id);
                              }
                            });
                          },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _selectedIds.isEmpty
              ? null
              : () {
                  final chosen = widget.inventoryItems
                      .where((i) => _selectedIds.contains(i.id))
                      .toList();
                  Navigator.pop(context, chosen);
                },
          icon: const Icon(LucideIcons.plus, size: 16),
          label: Text('Add (${_selectedIds.length})'),
        ),
      ],
    );
  }
}
