// lib/features/warehouse/models/warehouse_models.dart

class Warehouse {
  final String id;
  final String name;
  final String location;
  final bool isActive;
  final int itemCount;
  final double totalQty;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Warehouse({
    required this.id,
    required this.name,
    required this.location,
    this.isActive = true,
    this.itemCount = 0,
    this.totalQty = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Warehouse.fromJson(
    Map<String, dynamic> json, {
    int itemCount = 0,
    double totalQty = 0,
  }) {
    return Warehouse(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      location: json['location']?.toString() ?? '',
      isActive: json['is_active'] != false,
      itemCount: itemCount,
      totalQty: totalQty,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class WarehouseItem {
  final String id;
  final String warehouseId;
  final String? inventoryItemId;
  final String itemName;
  final String? hsnSac;
  final String uom;
  final double quantity;
  final DateTime createdAt;
  final DateTime updatedAt;

  const WarehouseItem({
    required this.id,
    required this.warehouseId,
    this.inventoryItemId,
    required this.itemName,
    this.hsnSac,
    this.uom = 'NOS',
    this.quantity = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory WarehouseItem.fromJson(Map<String, dynamic> json) {
    return WarehouseItem(
      id: json['id'].toString(),
      warehouseId: json['warehouse_id'].toString(),
      inventoryItemId: json['inventory_item_id']?.toString(),
      itemName: json['item_name']?.toString() ?? '',
      hsnSac: json['hsn_sac']?.toString(),
      uom: (json['uom']?.toString() ?? '').trim().isEmpty
          ? 'NOS'
          : json['uom'].toString().trim(),
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  String get formattedQty {
    if (quantity == quantity.roundToDouble()) {
      return quantity.toInt().toString();
    }
    return quantity.toStringAsFixed(2);
  }
}

class WarehouseStockTransaction {
  final String id;
  final String warehouseId;
  final String warehouseItemId;
  final String transactionType; // 'added' | 'manual_edit' | 'deal_deduction' | 'excel_import'
  final double previousQty;
  final double changeQty;
  final double newQty;
  final String? referenceType;
  final String? referenceId;
  final String? referenceLabel;
  final String? notes;
  final String? createdByName;
  final DateTime createdAt;

  const WarehouseStockTransaction({
    required this.id,
    required this.warehouseId,
    required this.warehouseItemId,
    required this.transactionType,
    required this.previousQty,
    required this.changeQty,
    required this.newQty,
    this.referenceType,
    this.referenceId,
    this.referenceLabel,
    this.notes,
    this.createdByName,
    required this.createdAt,
  });

  factory WarehouseStockTransaction.fromJson(Map<String, dynamic> json) {
    return WarehouseStockTransaction(
      id: json['id'].toString(),
      warehouseId: json['warehouse_id'].toString(),
      warehouseItemId: json['warehouse_item_id'].toString(),
      transactionType: json['transaction_type']?.toString() ?? 'manual_edit',
      previousQty: (json['previous_qty'] as num?)?.toDouble() ?? 0,
      changeQty: (json['change_qty'] as num?)?.toDouble() ?? 0,
      newQty: (json['new_qty'] as num?)?.toDouble() ?? 0,
      referenceType: json['reference_type']?.toString(),
      referenceId: json['reference_id']?.toString(),
      referenceLabel: json['reference_label']?.toString(),
      notes: json['notes']?.toString(),
      createdByName: json['created_by_name']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  String get title {
    switch (transactionType) {
      case 'added':
        return 'Added to Store';
      case 'deal_deduction':
        return 'Deal Auto-Deduction';
      case 'excel_import':
        return 'Excel Import';
      default:
        return 'Quantity Adjusted';
    }
  }

  static String fmtQty(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2);
  }
}

class WarehouseExcelImportResult {
  final int added;
  final int updated;
  final int skipped;
  final List<String> notes;

  const WarehouseExcelImportResult({
    required this.added,
    required this.updated,
    required this.skipped,
    this.notes = const [],
  });
}
