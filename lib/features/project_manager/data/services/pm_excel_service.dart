import 'dart:typed_data';
import '../../../../core/services/excel_report.dart';
import 'pm_directory_export.dart';
import '../models/pm_ledger_entry.dart';

class PmExcelService {
  /// Import and bulk update templates use fixed positions. A configurable
  /// directory may start with a serial number rather than a project ID.
  static bool isDirectoryHeader(Iterable<String> headings) {
    final labels = {
      for (final col in PmDirectoryColumn.values) ...[
        col.label,
        col.heading(true)
      ],
    };
    final columns = headings.where((h) => h.isNotEmpty);
    return columns.isNotEmpty && columns.every(labels.contains);
  }

  static ReportSheet directory({
    required List<dynamic> records,
    required bool isPurchase,
    required String companyName,
    required List<PmDirectoryColumn> columns,
  }) {
    if (columns.isEmpty) throw ArgumentError('Select at least one column.');
    return ReportSheet(
      isPurchase ? 'Vendors' : 'Customers',
      [for (final column in columns) column.heading(isPurchase)],
      [
        for (final (i, record) in records.indexed)
          [
            for (final column in columns)
              column.value(record, i, isPurchase, companyName)
          ],
      ],
      widths: {for (final (x, column) in columns.indexed) x: column.width},
      moneyColumns: {
        for (final (x, column) in columns.indexed)
          if (column.isAmount) x
      },
      dateColumns: {
        for (final (x, column) in columns.indexed)
          if (column == PmDirectoryColumn.reminder) x
      },
    );
  }

  static Uint8List exportDirectoryToExcel({
    required List<dynamic> records,
    required bool isPurchase,
    String companyName = '',
    List<PmDirectoryColumn>? columns,
  }) =>
      directory(
        records: records,
        isPurchase: isPurchase,
        companyName: companyName,
        columns: columns ?? PmDirectoryColumn.selected({}),
      ).encode();

  static ReportSheet ledger({
    required List<PmLedgerEntry> entries,
    required bool isPurchase,
  }) =>
      ReportSheet(
          'Ledger',
          [
            'Sr No',
            'Date',
            'Type',
            'Reference',
            'Invoice',
            'Particulars',
            if (isPurchase) ...[
              'Bill Received',
              'Payment Bill',
              'Quotation Value',
              'Payment Paid'
            ] else ...[
              'Bill Submitted',
              'Payment Receipt',
              'Order Value',
              'Extra Work Value',
              'Payment Received',
              'Sales M',
              'M Outward',
              'Remarks'
            ],
          ],
          [
            for (final (i, e) in entries.indexed)
              [
                i + 1,
                e.date,
                e.paymentType ?? '',
                e.referenceNumber ?? '',
                e.invoiceNo ?? '',
                e.particulars ?? '',
                (isPurchase ? e.billReceived : e.billSubmitted) ? 'Yes' : 'No',
                (isPurchase ? e.paymentBill : e.paymentReceipt) ? 'Yes' : 'No',
                e.orderValue,
                if (!isPurchase) e.extraWorkValue,
                e.paymentReceived,
                if (!isPurchase) ...[
                  e.salesMValue,
                  e.mOutwardValue,
                  e.workRemark ?? ''
                ],
              ],
          ],
          dateColumns: {1},
          moneyColumns: isPurchase ? {8, 9} : {8, 9, 10, 11, 12});

  static Uint8List exportLedgerToExcel({
    required List<PmLedgerEntry> entries,
    required bool isPurchase,
  }) =>
      ledger(entries: entries, isPurchase: isPurchase).encode();
}
