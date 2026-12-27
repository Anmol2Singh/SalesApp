// lib/features/warehouse/providers/warehouse_providers.dart

import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/models/inventory_item.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/warehouse_models.dart';

final warehouseRepositoryProvider = Provider<WarehouseRepository>((ref) {
  final supabase = ref.watch(supabaseClientProvider);
  final profile = ref.watch(currentProfileProvider);
  return WarehouseRepository(
    supabase,
    userId: profile?.id,
    userName: profile?.fullName,
  );
});

final warehousesProvider = FutureProvider<List<Warehouse>>((ref) {
  return ref.watch(warehouseRepositoryProvider).listWarehouses();
});

final warehouseDetailProvider =
    FutureProvider.family<Warehouse?, String>((ref, id) async {
  // Fast path: reuse already-loaded warehouses list with zero extra network call
  final cached = ref.watch(warehousesProvider).asData?.value;
  if (cached != null) {
    final match = cached.where((w) => w.id == id).firstOrNull;
    if (match != null) return match;
  }
  return ref.watch(warehouseRepositoryProvider).getWarehouse(id);
});

final warehouseItemsProvider =
    FutureProvider.family<List<WarehouseItem>, String>((ref, warehouseId) {
  return ref.watch(warehouseRepositoryProvider).listItems(warehouseId);
});

final warehouseItemTimelineProvider = FutureProvider.autoDispose
    .family<List<WarehouseStockTransaction>, String>((ref, warehouseItemId) {
  return ref.watch(warehouseRepositoryProvider).getItemTimeline(warehouseItemId);
});

class WarehouseRepository {
  final SupabaseClient _supabase;
  final String? userId;
  final String? userName;

  WarehouseRepository(this._supabase, {this.userId, this.userName});

  Future<List<Warehouse>> listWarehouses() async {
    final results = await Future.wait([
      _supabase
          .from('warehouses')
          .select()
          .order('is_active', ascending: false)
          .order('name', ascending: true),
      _supabase.from('warehouse_items').select('warehouse_id, quantity'),
    ]);
    final rows = results[0] as List;
    final statsRows = results[1] as List;

    final countMap = <String, int>{};
    final qtyMap = <String, double>{};
    for (final s in statsRows) {
      final wid = s['warehouse_id']?.toString();
      if (wid == null) continue;
      countMap[wid] = (countMap[wid] ?? 0) + 1;
      qtyMap[wid] =
          (qtyMap[wid] ?? 0) + ((s['quantity'] as num?)?.toDouble() ?? 0);
    }

    return rows.map((r) {
      final m = Map<String, dynamic>.from(r as Map);
      final id = m['id'].toString();
      return Warehouse.fromJson(
        m,
        itemCount: countMap[id] ?? 0,
        totalQty: qtyMap[id] ?? 0,
      );
    }).toList();
  }

  Future<Warehouse?> getWarehouse(String id) async {
    final row = await _supabase
        .from('warehouses')
        .select()
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;

    final statsRows = await _supabase
        .from('warehouse_items')
        .select('quantity')
        .eq('warehouse_id', id);
    double total = 0;
    for (final s in (statsRows as List)) {
      total += (s['quantity'] as num?)?.toDouble() ?? 0;
    }

    return Warehouse.fromJson(
      Map<String, dynamic>.from(row),
      itemCount: (statsRows as List).length,
      totalQty: total,
    );
  }

  Future<Warehouse> createWarehouse({
    required String name,
    required String location,
  }) async {
    final inserted = await _supabase
        .from('warehouses')
        .insert({
          'name': name.trim(),
          'location': location.trim(),
          'is_active': true,
          if (userId != null) 'created_by': userId,
        })
        .select()
        .single();
    return Warehouse.fromJson(Map<String, dynamic>.from(inserted));
  }

  Future<void> updateWarehouse({
    required String id,
    required String name,
    required String location,
  }) async {
    await _supabase.from('warehouses').update({
      'name': name.trim(),
      'location': location.trim(),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  Future<void> setWarehouseActive(String id, bool isActive) async {
    await _supabase.from('warehouses').update({
      'is_active': isActive,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', id);
  }

  Future<void> deleteWarehouse(String id) async {
    await _supabase.from('warehouses').delete().eq('id', id);
  }

  Future<List<WarehouseItem>> listItems(String warehouseId) async {
    final rows = await _supabase
        .from('warehouse_items')
        .select()
        .eq('warehouse_id', warehouseId)
        .order('item_name', ascending: true);
    return (rows as List)
        .map((r) => WarehouseItem.fromJson(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  Future<int> addInventoryItems({
    required String warehouseId,
    required List<InventoryItem> items,
  }) async {
    if (items.isEmpty) return 0;

    final existing = await listItems(warehouseId);
    final existingNames = {
      for (final e in existing) e.itemName.trim().toLowerCase(),
    };

    final toInsert = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final item in items) {
      final key = item.itemName.trim().toLowerCase();
      if (key.isEmpty || existingNames.contains(key) || seen.contains(key)) {
        continue;
      }
      seen.add(key);
      toInsert.add({
        'warehouse_id': warehouseId,
        'inventory_item_id': item.id,
        'item_name': item.itemName.trim(),
        'hsn_sac': item.hsnSac,
        'uom': (item.uom ?? '').trim().isEmpty ? 'NOS' : item.uom!.trim(),
        'quantity': 0,
      });
    }

    if (toInsert.isEmpty) return 0;

    final inserted = await _supabase
        .from('warehouse_items')
        .insert(toInsert)
        .select();

    final txRows = (inserted as List).map((raw) {
      final m = Map<String, dynamic>.from(raw as Map);
      return {
        'warehouse_id': warehouseId,
        'warehouse_item_id': m['id'],
        'transaction_type': 'added',
        'previous_qty': 0,
        'change_qty': 0,
        'new_qty': 0,
        'reference_type': 'manual',
        'reference_label': 'Added from Inventory',
        'notes': 'Initial entry created with 0 qty',
        if (userId != null) 'created_by': userId,
        if (userName != null) 'created_by_name': userName,
      };
    }).toList();

    if (txRows.isNotEmpty) {
      await _supabase.from('warehouse_stock_transactions').insert(txRows);
    }

    return inserted.length;
  }

  Future<int> saveEditedQuantities({
    required String warehouseId,
    required List<WarehouseItem> currentItems,
    required Map<String, double> updatedQtyMap,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final txRows = <Map<String, dynamic>>[];
    final updates = <Future<dynamic>>[];

    for (final item in currentItems) {
      final nextRaw = updatedQtyMap[item.id];
      if (nextRaw == null) continue;
      final next = nextRaw < 0 ? 0.0 : nextRaw.roundToDouble();
      final diff = next - item.quantity;
      if (diff.abs() < 0.0001) continue;

      updates.add(
        _supabase.from('warehouse_items').update({
          'quantity': next,
          'updated_at': nowIso,
        }).eq('id', item.id),
      );

      txRows.add({
        'warehouse_id': warehouseId,
        'warehouse_item_id': item.id,
        'transaction_type': 'manual_edit',
        'previous_qty': item.quantity,
        'change_qty': diff,
        'new_qty': next,
        'reference_type': 'manual',
        'reference_label': 'Manual Qty Update',
        'notes': diff > 0
            ? 'Stock increased by ${WarehouseStockTransaction.fmtQty(diff)}'
            : 'Stock reduced by ${WarehouseStockTransaction.fmtQty(diff.abs())}',
        if (userId != null) 'created_by': userId,
        if (userName != null) 'created_by_name': userName,
      });
    }

    if (updates.isNotEmpty) {
      await Future.wait(updates);
    }
    if (txRows.isNotEmpty) {
      await _supabase.from('warehouse_stock_transactions').insert(txRows);
    }
    return updates.length;
  }

  Future<List<WarehouseStockTransaction>> getItemTimeline(
      String warehouseItemId) async {
    final rows = await _supabase
        .from('warehouse_stock_transactions')
        .select()
        .eq('warehouse_item_id', warehouseItemId)
        .order('created_at', ascending: false);

    return (rows as List)
        .map((r) => WarehouseStockTransaction.fromJson(
            Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  /// Export store items to a well-formatted Excel (.xlsx) byte array.
  /// Includes Store Name, Location, Export Date, Total SKUs, Total Qty, S. No.,
  /// integer quantities, styled header rows, and a bold Total row.
  Uint8List buildExportExcel(Warehouse warehouse, List<WarehouseItem> items) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Store Stock';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final exportDate =
        DateFormat('dd MMM yyyy, h:mm a').format(DateTime.now());
    final totalQty =
        items.fold<int>(0, (sum, i) => sum + i.quantity.round());

    final titleStyle = xl.CellStyle(
      bold: true,
      fontSize: 13,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#1E1B4B'),
      horizontalAlign: xl.HorizontalAlign.Left,
      verticalAlign: xl.VerticalAlign.Center,
    );
    final metaLabelStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#1E293B'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#EEF2FF'),
    );
    final metaValueStyle = xl.CellStyle(
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#0F172A'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#EEF2FF'),
    );
    final headerStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#193853'),
      horizontalAlign: xl.HorizontalAlign.Center,
    );
    final evenStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.white,
    );
    final oddStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#F1F5F9'),
    );
    final totalStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#0F172A'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
    );

    // Row 0: Title Banner
    sheet.appendRow([
      xl.TextCellValue('STORE / WAREHOUSE STOCK REPORT'),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
    ]);
    sheet.merge(
      xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: 0),
    );
    for (int c = 0; c < 5; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = titleStyle;
    }

    // Row 1: Store metadata
    sheet.appendRow([
      xl.TextCellValue('Store Name'),
      xl.TextCellValue(warehouse.name),
      xl.TextCellValue('Location'),
      xl.TextCellValue(warehouse.location),
      xl.TextCellValue('Export: $exportDate'),
    ]);
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1))
        .cellStyle = metaLabelStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 1))
        .cellStyle = metaValueStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 1))
        .cellStyle = metaLabelStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 1))
        .cellStyle = metaValueStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: 1))
        .cellStyle = metaValueStyle;

    // Row 2: Summary metadata
    sheet.appendRow([
      xl.TextCellValue('Total SKUs'),
      xl.IntCellValue(items.length),
      xl.TextCellValue('Total Qty'),
      xl.IntCellValue(totalQty),
      xl.TextCellValue(warehouse.isActive ? 'Status: Active' : 'Status: Inactive'),
    ]);
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2))
        .cellStyle = metaLabelStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 2))
        .cellStyle = metaValueStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 2))
        .cellStyle = metaLabelStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2))
        .cellStyle = metaValueStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: 2))
        .cellStyle = metaValueStyle;

    // Row 3: Blank spacer
    sheet.appendRow([xl.TextCellValue('')]);

    // Row 4: Table headers
    const headers = ['S. No.', 'Item Name', 'HSN Code', 'Unit', 'Quantity'];
    sheet.appendRow(headers.map((h) => xl.TextCellValue(h)).toList());
    for (int c = 0; c < headers.length; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 4))
          .cellStyle = headerStyle;
    }

    // Data rows (integer qty only)
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final rowIdx = 5 + i;
      sheet.appendRow([
        xl.IntCellValue(i + 1),
        xl.TextCellValue(item.itemName),
        xl.TextCellValue(item.hsnSac ?? ''),
        xl.TextCellValue(item.uom),
        xl.IntCellValue(item.quantity.round()),
      ]);
      final st = i.isEven ? evenStyle : oddStyle;
      for (int c = 0; c < 5; c++) {
        sheet
            .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowIdx))
            .cellStyle = st;
      }
    }

    // Total footer row
    final totalRowIdx = 5 + items.length;
    sheet.appendRow([
      xl.TextCellValue(''),
      xl.TextCellValue('TOTAL'),
      xl.TextCellValue(''),
      xl.TextCellValue('${items.length} item${items.length == 1 ? '' : 's'}'),
      xl.IntCellValue(totalQty),
    ]);
    for (int c = 0; c < 5; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIdx))
          .cellStyle = totalStyle;
    }

    sheet.setColumnWidth(0, 10);
    sheet.setColumnWidth(1, 34);
    sheet.setColumnWidth(2, 16);
    sheet.setColumnWidth(3, 12);
    sheet.setColumnWidth(4, 14);

    return Uint8List.fromList(wb.encode() ?? const []);
  }

  /// Build an Excel Import Template (.xlsx) pre-populated with current store items
  /// (or sample rows if empty) so users can fill whole-number quantities and import.
  Uint8List buildImportTemplateExcel(
    Warehouse warehouse,
    List<WarehouseItem> items,
  ) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Import Template';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final headerStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#193853'),
    );
    final noteStyle = xl.CellStyle(
      italic: true,
      fontSize: 9,
      fontColorHex: xl.ExcelColor.fromHexString('#475569'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#FEF9C3'),
    );

    sheet.appendRow([
      xl.TextCellValue(
          'Template for "${warehouse.name}" (${warehouse.location}) — Use whole numbers only for Quantity (no decimals or negative values). Matching is by Item Name.'),
    ]);
    sheet.merge(
      xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      xl.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: 0),
    );
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
        .cellStyle = noteStyle;

    const headers = ['Item Name', 'Unit', 'Quantity'];
    sheet.appendRow(headers.map((h) => xl.TextCellValue(h)).toList());
    for (int c = 0; c < headers.length; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
          .cellStyle = headerStyle;
    }

    if (items.isNotEmpty) {
      for (final item in items) {
        sheet.appendRow([
          xl.TextCellValue(item.itemName),
          xl.TextCellValue(item.uom),
          xl.IntCellValue(item.quantity.round()),
        ]);
      }
    } else {
      sheet.appendRow([
        xl.TextCellValue('Sample Item 1'),
        xl.TextCellValue('NOS'),
        xl.IntCellValue(10),
      ]);
      sheet.appendRow([
        xl.TextCellValue('Sample Item 2'),
        xl.TextCellValue('NOS'),
        xl.IntCellValue(25),
      ]);
    }

    sheet.setColumnWidth(0, 34);
    sheet.setColumnWidth(1, 14);
    sheet.setColumnWidth(2, 14);

    return Uint8List.fromList(wb.encode() ?? const []);
  }

  /// Import Excel bytes into a store.
  /// Matches by Item Name (case-insensitive trimmed):
  /// - Already in store: update qty & log `excel_import`
  /// - Not in store: add it (linking inventory_item_id if matched in inventory) & log `excel_import`
  /// - Duplicate rows inside the same Excel file or decimal/negative quantities: skipped
  Future<WarehouseExcelImportResult> importExcel({
    required String warehouseId,
    required Uint8List bytes,
    required List<InventoryItem> inventoryItems,
  }) async {
    final wb = xl.Excel.decodeBytes(bytes);
    if (wb.tables.isEmpty) {
      throw StateError('The selected Excel file has no sheets.');
    }
    final table = wb.tables[wb.tables.keys.first]!;
    final rows = table.rows;
    if (rows.isEmpty) {
      return const WarehouseExcelImportResult(
        added: 0,
        updated: 0,
        skipped: 0,
        notes: ['No data rows found in the sheet.'],
      );
    }

    // Locate header row dynamically (supports both raw imports and formatted exports)
    int headerRowIdx = 0;
    int nameIdx = 0;
    int hsnIdx = 1;
    int uomIdx = 2;
    int qtyIdx = 3;
    for (int r = 0; r < rows.length && r < 10; r++) {
      final header = rows[r]
          .map((c) => (c?.value?.toString() ?? '').trim().toLowerCase())
          .toList();
      final foundName = header.indexWhere(
          (h) => (h.contains('item') && h.contains('name')) || h == 'name');
      final foundQty = header.indexWhere(
          (h) => h.contains('qty') || h.contains('quantity') || h.contains('stock'));
      if (foundName != -1 && foundQty != -1) {
        headerRowIdx = r;
        nameIdx = foundName;
        qtyIdx = foundQty;
        final foundHsn = header.indexWhere((h) => h.contains('hsn'));
        final foundUom =
            header.indexWhere((h) => h.contains('unit') || h.contains('uom'));
        hsnIdx = foundHsn != -1 ? foundHsn : -1;
        uomIdx = foundUom != -1 ? foundUom : -1;
        break;
      }
    }

    final existingItems = await listItems(warehouseId);
    final existingByName = {
      for (final item in existingItems) item.itemName.trim().toLowerCase(): item,
    };
    final inventoryByName = {
      for (final inv in inventoryItems) inv.itemName.trim().toLowerCase(): inv,
    };

    int added = 0;
    int updated = 0;
    int skipped = 0;
    final notes = <String>[];
    final seenInFile = <String>{};
    final nowIso = DateTime.now().toUtc().toIso8601String();

    for (int r = headerRowIdx + 1; r < rows.length; r++) {
      final row = rows[r];
      if (nameIdx >= row.length) {
        skipped++;
        continue;
      }
      final rawName = (row[nameIdx]?.value?.toString() ?? '').trim();
      if (rawName.isEmpty || rawName.toUpperCase() == 'TOTAL') {
        skipped++;
        continue;
      }
      final key = rawName.toLowerCase();
      if (seenInFile.contains(key)) {
        skipped++;
        continue;
      }
      seenInFile.add(key);

      final rawQtyStr =
          qtyIdx < row.length ? (row[qtyIdx]?.value?.toString() ?? '0').trim() : '0';
      final parsedQty = double.tryParse(rawQtyStr.replaceAll(',', ''));
      if (parsedQty == null || parsedQty < 0) {
        skipped++;
        notes.add('Skipped "$rawName": invalid or negative quantity ($rawQtyStr)');
        continue;
      }
      if (parsedQty != parsedQty.roundToDouble()) {
        skipped++;
        notes.add('Skipped "$rawName": decimals are not allowed ($rawQtyStr)');
        continue;
      }
      final safeQty = parsedQty.round().toDouble();

      final existing = existingByName[key];
      if (existing != null) {
        if ((safeQty - existing.quantity).abs() < 0.0001) {
          skipped++;
          continue;
        }
        await _supabase.from('warehouse_items').update({
          'quantity': safeQty,
          'updated_at': nowIso,
        }).eq('id', existing.id);

        await _supabase.from('warehouse_stock_transactions').insert({
          'warehouse_id': warehouseId,
          'warehouse_item_id': existing.id,
          'transaction_type': 'excel_import',
          'previous_qty': existing.quantity,
          'change_qty': safeQty - existing.quantity,
          'new_qty': safeQty,
          'reference_type': 'excel',
          'reference_label': 'Excel Import',
          'notes': 'Updated quantity via Excel import',
          if (userId != null) 'created_by': userId,
          if (userName != null) 'created_by_name': userName,
        });
        updated++;
      } else {
        final invMatch = inventoryByName[key];
        final hsn = (hsnIdx >= 0 && hsnIdx < row.length)
            ? (row[hsnIdx]?.value?.toString() ?? '').trim()
            : '';
        final uom = (uomIdx >= 0 && uomIdx < row.length)
            ? (row[uomIdx]?.value?.toString() ?? '').trim()
            : '';

        final inserted = await _supabase
            .from('warehouse_items')
            .insert({
              'warehouse_id': warehouseId,
              'inventory_item_id': invMatch?.id,
              'item_name': invMatch?.itemName ?? rawName,
              'hsn_sac': hsn.isNotEmpty ? hsn : invMatch?.hsnSac,
              'uom': uom.isNotEmpty
                  ? uom
                  : ((invMatch?.uom ?? '').trim().isNotEmpty
                      ? invMatch!.uom!.trim()
                      : 'NOS'),
              'quantity': safeQty,
            })
            .select()
            .single();

        await _supabase.from('warehouse_stock_transactions').insert({
          'warehouse_id': warehouseId,
          'warehouse_item_id': inserted['id'],
          'transaction_type': 'excel_import',
          'previous_qty': 0,
          'change_qty': safeQty,
          'new_qty': safeQty,
          'reference_type': 'excel',
          'reference_label': 'Excel Import',
          'notes': 'Added to store via Excel import',
          if (userId != null) 'created_by': userId,
          if (userName != null) 'created_by_name': userName,
        });
        added++;
      }
    }

    return WarehouseExcelImportResult(
      added: added,
      updated: updated,
      skipped: skipped,
      notes: notes,
    );
  }

  /// Fetch aggregated available stock across all ACTIVE stores by lowercased item_name.
  Future<Map<String, double>> getActiveStoreStockMap() async {
    final rows = await _supabase
        .from('warehouse_items')
        .select('item_name, quantity, warehouses!inner(is_active)')
        .eq('warehouses.is_active', true);

    final map = <String, double>{};
    for (final r in (rows as List)) {
      final name = (r['item_name']?.toString() ?? '').trim().toLowerCase();
      if (name.isEmpty) continue;
      final qty = (r['quantity'] as num?)?.toDouble() ?? 0;
      map[name] = (map[name] ?? 0) + qty;
    }
    return map;
  }

  /// Fetch quantities already deducted from Store/Warehouse(s) for a specific deal/pipeline,
  /// keyed by lowercased trimmed item_name.
  Future<Map<String, double>> getDeductedStockForDeal(String pipelineId) async {
    final rows = await _supabase
        .from('warehouse_stock_transactions')
        .select('change_qty, warehouse_items!inner(item_name)')
        .eq('reference_type', 'pipeline')
        .eq('reference_id', pipelineId)
        .eq('transaction_type', 'deal_deduction');

    final map = <String, double>{};
    for (final r in (rows as List)) {
      final wi = r['warehouse_items'];
      final rawName = wi is Map ? wi['item_name']?.toString() : null;
      final name = (rawName ?? '').trim().toLowerCase();
      if (name.isEmpty) continue;
      final change = (r['change_qty'] as num?)?.toDouble() ?? 0;
      final deducted = change < 0 ? -change : 0.0;
      if (deducted > 0) {
        map[name] = (map[name] ?? 0) + deducted;
      }
    }
    return map;
  }
}
