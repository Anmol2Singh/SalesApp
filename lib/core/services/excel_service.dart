// lib/core/services/excel_service.dart

import 'dart:convert';
import 'excel_report.dart';
import 'package:flutter/material.dart';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../models/pipeline.dart';
import '../models/customer.dart';
import '../models/amc_contract.dart';
import '../../features/crm/data/models/prospect_model.dart';
import '../../features/crm/data/models/lead_model.dart';
import '../../features/complaints/data/models/complaint_model.dart';
import '../../features/reports/models/activity_report_data.dart';
import '../models/inventory_item.dart';
import '../models/product.dart';
import '../widgets/export_preview_dialog.dart';

class ExcelService {
  static Future<void> exportPipelines(
      BuildContext context, List<SalesPipeline> pipelines) async {
    final headers = [
      'Deal ID',
      'Customer',
      'Contact Person',
      'Phone',
      'Email',
      'Address',
      'Product',
      'Current Step',
      'Status',
      'Salesperson (Created By)',
      'Created Date',
      'Last Updated',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < pipelines.length; rowIdx++) {
      final p = pipelines[rowIdx];

      final data = [
        p.id,
        p.customer?.companyName ?? '',
        p.customer?.contactPerson ?? '',
        p.customer?.phone ?? '',
        p.customer?.email ?? '',
        p.customer?.address ?? '',
        p.product?.name ?? '',
        p.currentStep.displayName,
        p.status.displayName,
        p.createdByProfile?.fullName ?? '',
        p.createdAt,
        p.updatedAt,
      ];

      rows.add(data);
    }

    final report = ReportSheet('Deals', headers, rows);
    final fileBytes = report.encode();

    final fileName =
        'IZYHEAT_Deals_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Deals',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportCustomers(
      BuildContext context, List<Customer> customers) async {
    final headers = [
      'Company / Customer Name',
      'Contact Person',
      'Phone',
      'Email',
      'Address',
      'GST Number',
      'Created By (User)',
      'Assigned Salesperson',
      'Created Date',
      'Notes',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < customers.length; rowIdx++) {
      final c = customers[rowIdx];

      final data = [
        c.companyName,
        c.contactPerson ?? '',
        c.phone ?? '',
        c.email ?? '',
        c.address ?? '',
        c.gstNumber ?? '',
        c.salesmanName ?? c.createdBy,
        c.assignedToName ?? '-',
        c.createdAt,
        c.notes ?? '',
      ];

      rows.add(data);
    }

    final report = ReportSheet('Customers', headers, rows);
    final fileBytes = report.encode();

    final fileName =
        'IZYHEAT_Customers_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Customers',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportProspects(
      BuildContext context, List<Prospect> prospects) async {
    final headers = [
      'Prospect Name',
      'Phone',
      'Email',
      'Company / Business',
      'Address',
      'GST Number',
      'Lead Source',
      'Created By (User)',
      'Assigned To',
      'Created Date',
      'Notes',
      'Converted to Lead',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < prospects.length; rowIdx++) {
      final p = prospects[rowIdx];

      final data = [
        p.name,
        p.phone,
        p.email ?? '',
        p.company ?? '',
        p.address ?? '',
        p.gst ?? '',
        p.source,
        p.createdByName ?? p.createdBy,
        p.assignedByName ?? p.assignedTo ?? '-',
        p.createdAt,
        p.notes ?? '',
        p.convertedToLeadId != null ? 'Yes' : 'No',
      ];

      rows.add(data);
    }

    final report = ReportSheet('Prospects', headers, rows);
    final fileBytes = report.encode();

    final fileName =
        'Prospects_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Prospects',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportLeads(
      BuildContext context, List<Lead> leads, List<Prospect> prospects) async {
    final headers = [
      'Prospect / Contact',
      'Phone',
      'Address',
      'Product Name',
      'Status',
      'Estimated Value',
      'Created By (User)',
      'Assigned To',
      'Expected Date',
      'Created Date',
      'Notes',
      'Converted to Customer',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < leads.length; rowIdx++) {
      final l = leads[rowIdx];
      final p = prospects
          .where((p) =>
              p.id == l.prospectId ||
              (p.phone.isNotEmpty && p.phone == l.contactPhone))
          .firstOrNull;
      final displayName = (l.prospectName != null && l.prospectName!.isNotEmpty)
          ? l.prospectName!
          : (p?.name ?? 'Lead');
      final displayPhone =
          (l.contactPhone != null && l.contactPhone!.isNotEmpty)
              ? l.contactPhone!
              : (p?.phone ?? '');

      String productDisplay = l.productName;
      if (l.components != null && l.components!.isNotEmpty) {
        final compNames = l.components!
            .map((c) => c is Map
                ? (c['display_name'] ?? c['product_name'])?.toString()
                : null)
            .whereType<String>()
            .where((s) => s.isNotEmpty)
            .toList();
        if (compNames.isNotEmpty) {
          productDisplay = compNames.join(', ');
        }
      }

      final data = [
        displayName,
        displayPhone,
        p?.address ?? '',
        productDisplay,
        l.status,
        l.estimatedValue,
        l.createdByName ?? l.createdBy,
        l.assignedByName ?? l.assignedTo ?? '-',
        l.expectedDate,
        l.createdAt,
        l.notes ?? '',
        (l.convertedToCustomerId != null || l.status == 'Won') ? 'Yes' : 'No',
      ];

      rows.add(data);
    }

    final report = ReportSheet('Leads', headers, rows, moneyColumns: {5});
    final fileBytes = report.encode();

    final fileName =
        'Leads_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Leads',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportCrmCustomers(
      BuildContext context, List<Lead> leads, List<Prospect> prospects) async {
    final headers = [
      'Customer Name',
      'Product',
      'Phone',
      'Email',
      'Address',
      'GST',
      'Deal Value',
      'Created By (User)',
      'Assigned To',
      'Won Date',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < leads.length; rowIdx++) {
      final l = leads[rowIdx];
      final p = prospects.where((p) => p.id == l.prospectId).firstOrNull;
      final displayName = (l.prospectName != null && l.prospectName!.isNotEmpty)
          ? l.prospectName!
          : (p?.name ?? 'Customer');
      final displayPhone =
          (l.contactPhone != null && l.contactPhone!.isNotEmpty)
              ? l.contactPhone!
              : (p?.phone ?? '');

      final data = [
        displayName,
        l.productName,
        displayPhone,
        p?.email ?? '',
        p?.address ?? '',
        p?.gst ?? '',
        l.estimatedValue,
        l.createdByName ?? l.createdBy,
        l.assignedByName ?? l.assignedTo ?? '-',
        l.updatedAt,
      ];

      rows.add(data);
    }

    final report =
        ReportSheet('CRM Customers', headers, rows, moneyColumns: {6});
    final fileBytes = report.encode();

    final fileName =
        'CRMCustomers_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — CRM Customers',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportComplaints(
      BuildContext context, List<Complaint> complaints) async {
    final headers = [
      'Ticket Number',
      'Title',
      'Customer Name',
      'Phone',
      'Address',
      'Product',
      'Priority',
      'Status',
      'Technician / Handled By',
      'Source / Logged By',
      'TAT Remaining',
      'Date Logged',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < complaints.length; rowIdx++) {
      final c = complaints[rowIdx];

      final data = [
        c.ticketNumber,
        c.title,
        c.customerName,
        c.customerPhone,
        c.customerAddress,
        c.productName ?? '-',
        c.priority,
        c.status.toUpperCase(),
        c.technicianName ?? 'Unassigned',
        c.source,
        c.tatRemaining,
        c.createdAt,
      ];

      rows.add(data);
    }

    final report = ReportSheet('Complaints', headers, rows);
    final fileBytes = report.encode();

    final fileName =
        'Complaints_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Complaints',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportActivityReportExcel(
    BuildContext context, {
    required ActivityReportData data,
    required String userName,
    required String dateStr,
  }) async {
    final headers = [
      'Activity Category',
      'Count',
      'Staff Member',
      'Period',
    ];

    final summaryRows = [
      ['Daily Tasks Completed', data.dailyTasks.length, userName, dateStr],
      ['Prospects Added', data.prospects.length, userName, dateStr],
      ['Leads Added', data.leads.length, userName, dateStr],
      [
        'Lead Communications Logged',
        data.communications.length,
        userName,
        dateStr
      ],
      ['Deals Created', data.pipelines.length, userName, dateStr],
      ['Customers Added', data.customers.length, userName, dateStr],
      ['Complaints Handled', data.complaints.length, userName, dateStr],
      ['Deal Steps Completed', data.stepAuditLogs.length, userName, dateStr],
    ];

    final report = ReportSheet('Activity Summary', headers, summaryRows);
    DateTime? date(Object? raw) =>
        DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    final fileBytes = ExcelReport.encode([
      report,
      if (data.dailyTasks.isNotEmpty)
        ReportSheet('Daily Tasks', [
          'Sr. No.',
          'Customer / Prospect',
          'Task Description',
          'Completed At',
          'Staff Member',
          'Role'
        ], [
          for (final (i, task) in data.dailyTasks.indexed)
            [
              i + 1,
              task['customer_name'] ?? '-',
              task['task_description'] ?? '-',
              date(task['completed_at']),
              task['user_name'] ?? userName,
              task['user_role'] ?? '-'
            ]
        ]),
      if (data.prospects.isNotEmpty)
        ReportSheet('Prospects', [
          'Prospect Name',
          'Phone',
          'Company',
          'Source',
          'Converted',
          'Created At'
        ], [
          for (final p in data.prospects)
            [
              p['name'] ?? '-',
              p['phone']?.toString() ?? '-',
              p['company'] ?? '-',
              p['source'] ?? 'Manual',
              p['converted_to_lead_id'] != null ? 'Yes' : 'No',
              date(p['created_at'])
            ]
        ]),
      if (data.leads.isNotEmpty)
        ReportSheet('Leads', [
          'Lead / Prospect',
          'Product Name',
          'Estimated Value',
          'Status',
          'Created At'
        ], [
          for (final l in data.leads)
            [
              l['prospect_name'] ?? '-',
              l['product_name'] ?? '-',
              num.tryParse((l['estimated_value'] ?? 0)
                      .toString()
                      .replaceAll(',', '')) ??
                  l['estimated_value'],
              l['status'] ?? 'New',
              date(l['created_at'])
            ]
        ], moneyColumns: {
          2
        }),
    ]);

    final fileName =
        'Activity_Report_${userName.replaceAll(" ", "_")}_${DateFormat('yyyyMMdd').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Activity Report ($userName)',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportAmcContracts(
      BuildContext context, List<AmcContract> contracts) async {
    final headers = [
      'AMC Number',
      'Customer',
      'Product',
      'Status',
      'Start Date',
      'End Date',
      'Contract Amount',
      'Visits Completed',
      'Total Visits',
      'Created By',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < contracts.length; rowIdx++) {
      final c = contracts[rowIdx];

      final completedVisits = (c.serviceVisits ?? [])
          .where((v) => v.status.name == 'completed')
          .length;

      final data = [
        c.amcNumber,
        c.customer?.companyName ?? '',
        c.product?.name ?? '',
        c.status.displayName,
        c.startDate,
        c.endDate,
        c.contractAmount ?? 0.0,
        completedVisits,
        c.numberOfVisitsIncluded ?? 0,
        c.createdByProfile?.fullName ?? '',
      ];

      rows.add(data);
    }

    final report = ReportSheet('AMC Contracts', headers, rows,
        moneyColumns: {6}, dateColumns: {4, 5});
    final fileBytes = report.encode();

    final fileName =
        'IZYHEAT_AMC_Contracts_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — AMC Contracts',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportInventoryItems(
    BuildContext context,
    List<InventoryItem> items, {
    List<Product>? products,
  }) async {
    // Build map from item name (lowercase) to sell product name
    final itemToProductName = <String, String>{};
    if (products != null) {
      for (final p in products) {
        for (final li in p.baseSpecs.linkedItems) {
          itemToProductName[li.trim().toLowerCase()] = p.name;
        }
      }
    }

    final headers = [
      '#',
      'Item Name',
      'Under Product Category',
      'HSN / SAC Code',
      'Unit (UOM)',
      'Default Price (₹)',
      'GST Rate (%)',
      'Warranty (Months)',
      'Created Date',
      'Item ID',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < items.length; rowIdx++) {
      final item = items[rowIdx];

      final underProduct =
          itemToProductName[item.itemName.trim().toLowerCase()] ?? '';

      final data = [
        rowIdx + 1,
        item.itemName,
        underProduct,
        item.hsnSac ?? '',
        item.uom != null && item.uom!.isNotEmpty ? item.uom! : 'NOS',
        item.price,
        item.gstRate,
        item.warrantyMonths,
        item.createdAt.toLocal(),
        item.id,
      ];

      rows.add(data);
    }

    final report =
        ReportSheet('Inventory_Items', headers, rows, moneyColumns: {5});
    final fileBytes = report.encode();

    final fileName =
        'Inventory_Items_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Inventory Items (${items.length})',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> downloadInventoryTemplate(
    BuildContext context, {
    List<Product>? products,
  }) async {
    final headers = [
      'Item Name',
      'Under Product Category',
      'HSN / SAC Code',
      'Unit (UOM)',
      'Default Price (₹)',
      'GST Rate (%)',
      'Warranty (Months)',
    ];

    final sampleProductName = (products != null && products.isNotEmpty)
        ? products.first.name
        : 'Heat Pump';

    final sampleRows = [
      [
        'Heat Pump 4kW Outdoor Unit',
        sampleProductName,
        '84186990',
        'NOS',
        85000,
        18,
        24,
      ],
      [
        'GI Pressurized Tank 300Ltr',
        sampleProductName,
        '73090090',
        'NOS',
        35000,
        18,
        12,
      ],
      [
        'Circulation Pump 0.5 HP',
        sampleProductName,
        '84137010',
        'NOS',
        8500,
        18,
        12,
      ],
    ];

    final report =
        ReportSheet('Inventory_Items', headers, sampleRows, moneyColumns: {4});
    final fileBytes = report.encode();

    const fileName = 'Inventory_Import_Template.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Download Inventory Import Template',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportProducts(
      BuildContext context, List<Product> products) async {
    final headers = [
      '#',
      'Product Name',
      'Category',
      'Capacities',
      'Status',
      'Created Date',
      'Product ID',
    ];

    final rows = <List<Object?>>[];

    for (int rowIdx = 0; rowIdx < products.length; rowIdx++) {
      final p = products[rowIdx];

      final data = [
        rowIdx + 1,
        p.name,
        p.category ?? '',
        p.baseSpecs.capacities.join(', '),
        p.isActive ? 'Active' : 'Inactive',
        p.createdAt.toLocal(),
        p.id,
      ];

      rows.add(data);
    }

    final report = ReportSheet('Products', headers, rows);
    final fileBytes = report.encode();

    final fileName =
        'Product_Catalog_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Products (${products.length})',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> exportOldCustomers(
      BuildContext context, List<Customer> oldCustomers) async {
    final headers = [
      'Customer / Company Name',
      'Contact Person',
      'Phone',
      'Email',
      'Installation Address',
      'GSTIN',
      'Product Name',
      'Component Items',
      'Product Purchase Date',
      'Customer Since Date',
      'Notes',
      'Created Date',
    ];

    final rows = <List<Object?>>[];

    for (final c in oldCustomers) {
      final notes = c.notes ?? '';
      List<Map<String, dynamic>> products = [];
      String cleanNotes = notes;
      Object customerSinceStr = '';

      if (notes.contains('[OLD_CUSTOMER_DATA:')) {
        final sIdx =
            notes.indexOf('[OLD_CUSTOMER_DATA:') + '[OLD_CUSTOMER_DATA:'.length;
        final eIdx = notes.lastIndexOf(']');
        if (eIdx > sIdx) {
          final jsonStr = notes.substring(sIdx, eIdx).trim();
          try {
            final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
            products = List<Map<String, dynamic>>.from(
                decoded['products'] as List? ?? []);
            if (decoded['customer_since'] != null) {
              final rawSince = decoded['customer_since'].toString();
              final dt = DateTime.tryParse(rawSince);
              customerSinceStr = dt ?? rawSince;
            }
          } catch (_) {}
        }
        cleanNotes =
            notes.substring(0, notes.indexOf('[OLD_CUSTOMER_DATA:')).trim();
      }

      if (products.isEmpty) {
        final rowData = [
          c.companyName,
          c.contactPerson ?? '',
          c.phone ?? '',
          c.email ?? '',
          c.address ?? '',
          c.gstNumber ?? '',
          '',
          '',
          '',
          customerSinceStr,
          cleanNotes,
          c.createdAt,
        ];
        rows.add(rowData);
      } else {
        for (final p in products) {
          final pName = p['name']?.toString() ?? '';
          final pItems = (p['items'] as List? ?? []).map((it) {
            if (it is Map) {
              final n = it['name'] ?? '';
              final q = it['qty'] ?? 1;
              return '$n (Qty: $q)';
            }
            return it.toString();
          }).join(', ');

          final rawPDate = p['purchase_date']?.toString() ?? '';
          Object pPurchaseDate = '';
          if (rawPDate.isNotEmpty) {
            final dt = DateTime.tryParse(rawPDate);
            pPurchaseDate = dt ?? rawPDate;
          }

          final rowData = [
            c.companyName,
            c.contactPerson ?? '',
            c.phone ?? '',
            c.email ?? '',
            c.address ?? '',
            c.gstNumber ?? '',
            pName,
            pItems,
            pPurchaseDate,
            customerSinceStr,
            cleanNotes,
            c.createdAt,
          ];
          rows.add(rowData);
        }
      }
    }

    final report =
        ReportSheet('Old Customers', headers, rows, dateColumns: {8, 9});
    final fileBytes = report.encode();

    final fileName =
        'Old_Customers_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Export Preview — Old Customers (${oldCustomers.length})',
        fileName: fileName,
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static Future<void> downloadOldCustomerTemplate(BuildContext context) async {
    final headers = [
      'Customer Name',
      'Contact Person',
      'Phone',
      'Email',
      'Address',
      'GSTIN',
      'Product Name',
      'Component Items',
      'Product Purchase Date',
      'Customer Since Date',
      'Notes',
    ];

    final sampleRows = [
      [
        'Sharma Residency',
        'Rohit Sharma',
        '9876543210',
        'rohit@example.com',
        'Flat 402, Green Avenue, Pune',
        '27AAPCS1234F1Z5',
        'Heat Pump 300L',
        'Compressor, Fan Motor, Tank, Thermostat, Sensor',
        DateTime(2023, 4, 15),
        DateTime(2023, 1, 10),
        'Installed in 2023',
      ],
      [
        'Hotel Sunshine',
        'Amit Patel',
        '9822334455',
        'amit@sunshine.com',
        'MG Road, Mumbai',
        '27AABCT9876C1Z3',
        'Commercial Solar Water Heater 500LPD',
        'Solar Collector Tubes, Tank, Stand, Backup Heater',
        DateTime(2022, 11, 20),
        DateTime(2022, 9, 1),
        'Installed in 2022',
      ],
    ];

    final report = ReportSheet('Old Customers Template', headers, sampleRows,
        dateColumns: {8, 9});
    final fileBytes = report.encode();

    if (context.mounted) {
      ExportPreviewDialog.show(
        context,
        title: 'Sample Excel Template — Old Customers',
        fileName: 'Old_Customers_Template.xlsx',
        headers: headers,
        rows: report.preview,
        fileBytes: fileBytes,
      );
    }
  }

  static List<Map<String, dynamic>> parseOldCustomersExcel(List<int> bytes) {
    final excel = Excel.decodeBytes(bytes);
    final results = <Map<String, dynamic>>[];

    for (var tableName in excel.tables.keys) {
      final sheet = excel.tables[tableName];
      if (sheet == null || sheet.rows.isEmpty) continue;

      int nameCol = 0;
      int contactCol = 1;
      int phoneCol = 2;
      int emailCol = 3;
      int addressCol = 4;
      int gstCol = 5;
      int productCol = 6;
      int itemsCol = 7;
      int purchaseDateCol = -1;
      int sinceDateCol = -1;
      int notesCol = 8;

      bool isHeader = true;
      for (final row in sheet.rows) {
        if (isHeader) {
          isHeader = false;
          for (int i = 0; i < row.length; i++) {
            final val = row[i]?.value?.toString().toLowerCase().trim() ?? '';
            if (val.contains('purchase') &&
                (val.contains('date') || val.contains('dt'))) {
              purchaseDateCol = i;
            } else if (val.contains('since') ||
                (val.contains('customer') && val.contains('date'))) {
              sinceDateCol = i;
            } else if (val.contains('customer') || val.contains('company')) {
              nameCol = i;
            } else if (val.contains('contact') || val.contains('person')) {
              contactCol = i;
            } else if (val.contains('phone') ||
                val.contains('mobile') ||
                val.contains('contact no')) {
              phoneCol = i;
            } else if (val.contains('email') || val.contains('mail')) {
              emailCol = i;
            } else if (val.contains('address') || val.contains('location')) {
              addressCol = i;
            } else if (val.contains('gst') || val.contains('tax')) {
              gstCol = i;
            } else if (val.contains('product')) {
              productCol = i;
            } else if (val.contains('component') || val.contains('item')) {
              itemsCol = i;
            } else if (val.contains('note') || val.contains('remark')) {
              notesCol = i;
            }
          }
          continue;
        }

        String getCellVal(int idx) {
          if (idx < 0 || idx >= row.length) return '';
          final cell = row[idx];
          if (cell == null) return '';
          return cell.value?.toString().trim() ?? '';
        }

        String parseDateVal(int idx) {
          if (idx < 0 || idx >= row.length) return '';
          final cell = row[idx];
          if (cell == null || cell.value == null) return '';
          final raw = cell.value.toString().trim();
          if (raw.isEmpty) return '';

          DateTime? dt = DateTime.tryParse(raw);
          if (dt != null) return dt.toIso8601String();

          final formats = [
            DateFormat('yyyy-MM-dd'),
            DateFormat('dd/MM/yyyy'),
            DateFormat('dd-MM-yyyy'),
            DateFormat('yyyy/MM/dd'),
            DateFormat('d MMM yyyy'),
            DateFormat('dd MMM yyyy'),
            DateFormat('MM/dd/yyyy'),
          ];
          for (final fmt in formats) {
            try {
              final parsed = fmt.parseLoose(raw);
              return parsed.toIso8601String();
            } catch (_) {}
          }
          return raw;
        }

        final custName = getCellVal(nameCol);
        final phone = getCellVal(phoneCol);
        final contact = getCellVal(contactCol);
        final email = getCellVal(emailCol);
        final address = getCellVal(addressCol);
        final gstin = getCellVal(gstCol);
        final productName = getCellVal(productCol);
        final itemsStr = getCellVal(itemsCol);
        final purchaseDate = parseDateVal(purchaseDateCol);
        final customerSince = parseDateVal(sinceDateCol);
        final notes = getCellVal(notesCol);

        if (custName.isEmpty && phone.isEmpty && productName.isEmpty) continue;

        final itemsList = itemsStr
            .split(RegExp(r'[,;\n]'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();

        results.add({
          'customer_name': custName.isNotEmpty
              ? custName
              : (contact.isNotEmpty ? contact : 'Customer $phone'),
          'contact_person': contact,
          'phone': phone,
          'email': email,
          'address': address,
          'gst_number': gstin.toUpperCase(),
          'product_name': productName,
          'items': itemsList,
          'purchase_date': purchaseDate,
          'customer_since': customerSince,
          'notes': notes,
        });
      }
    }
    return results;
  }
}
