import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xls;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/core/models/customer.dart';
import 'package:salesapp/core/services/excel_report.dart';
import 'package:salesapp/core/services/excel_service.dart';
import 'package:salesapp/core/widgets/data_refresh_button.dart';
import 'package:salesapp/core/widgets/excel_preview_table.dart';
import 'package:salesapp/core/widgets/export_preview_dialog.dart';
import 'package:salesapp/features/project_manager/data/models/pm_ledger_entry.dart';
import 'package:salesapp/features/project_manager/data/models/pm_project.dart';
import 'package:salesapp/features/project_manager/data/models/pm_purchase.dart';
import 'package:salesapp/features/project_manager/data/services/pm_directory_export.dart';
import 'package:salesapp/features/project_manager/data/services/pm_excel_service.dart';
import 'package:salesapp/features/project_manager/data/services/pm_pdf_service.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_excel_preview_modal.dart';
import 'package:salesapp/features/reports/services/customer_report_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

final _day = DateTime(2026, 12, 21);
final _customer = Customer(
    id: 'demo',
    companyName: 'Sample & Co.',
    phone: '0012345678',
    createdBy: 'staff',
    createdAt: _day,
    updatedAt: _day);
final _project = PmProject(
    id: 'p',
    idNo: 123,
    customerId: _customer.id,
    siteName: 'Sample site',
    customer: _customer,
    orderType: 'Installation',
    orderValue: 123456.75,
    paymentReceived: 600,
    extraWorkValue: 23.5,
    address: 'A long sample address in Pune',
    salesmanName: 'Sam',
    reminderDate: _day,
    createdAt: _day);
final _vendor = PmPurchase(
    id: 'v',
    idNo: 2,
    siteName: 'Vendor',
    orderType: 'Supply',
    quotationValue: 899.45,
    paymentPaid: 950,
    balance: -50.55,
    createdAt: _day,
    updatedAt: _day);

class _Downloads extends FilePickerPlatform {
  final names = <String>[];
  Uint8List? content;
  final done = Completer<Uri?>();
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) {
    names.add(fileName);
    content = bytes;
    return done.future;
  }
}

List<List<xls.Data?>> _rows(List<int> bytes) =>
    xls.Excel.decodeBytes(bytes).tables.values.single.rows;

num _number(xls.Data? data) => switch (data!.value) {
      xls.IntCellValue n => n.value,
      xls.DoubleCellValue n => n.value,
      _ => throw StateError(
          'Expected numeric Excel cell, found ${data.value.runtimeType}'),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Excel inherits PDF options until saved and selection is independent',
      () async {
    expect((await PmExportFormat.excel.loadColumns())['reminder_date'], false);
    await PmPdfService.savePdfExportColumns(
        {'id': true, 'customer_name': true});
    final config = await PmExportFormat.excel.loadColumns();
    expect(PmDirectoryColumn.selected(config),
        [PmDirectoryColumn.id, PmDirectoryColumn.name]);
    config['id'] = false;
    config['received'] = true;
    await PmExportFormat.excel.saveColumns(config);
    expect((await PmPdfService.loadPdfExportColumns())['id'], true);
    expect((await PmExportFormat.excel.loadColumns())['id'], false);
    await expectLater(
        PmExportFormat.excel.saveColumns({}), throwsArgumentError);
    final pdf = await PmPdfService.generateDirectoryPdf(
        records: [_project], companyName: 'Demo', isPurchase: false);
    expect(pdf, isNotEmpty);
  });

  test(
      'directory keeps numeric money, serials, text contacts, dates and configured order',
      () {
    final report = PmExcelService.directory(
        records: [
          _project,
          _project.copyWith(siteName: 'Next', orderValue: 25.25)
        ],
        companyName: 'Demo',
        isPurchase: false,
        columns: PmDirectoryColumn.values);
    final bytes = report.encode();
    final rows = _rows(bytes);
    expect(rows.first.map((c) => c!.value.toString()).toList(), report.headers);
    expect(rows.first.length, 14);
    expect(PmExcelService.isDirectoryHeader(report.headers), isTrue);
    expect(
        PmExcelService.isDirectoryHeader(
            ['ID Number', 'Site Name', 'Mobile Number']),
        isFalse);
    expect(_number(rows[2][0]), 2);
    expect(rows[1][5]!.value.toString(), 'Demo');
    expect(rows[1][6]!.value, isA<xls.TextCellValue>());
    expect(rows[1][6]!.value.toString(), '0012345678');
    expect(_number(rows[1][9]) + _number(rows[2][9]), 123482);
    expect(_number(rows[1][10]), 23.5);
    expect(_number(rows[1][11]), 600);
    expect(_number(rows[1][12]), 122880.25);
    expect(rows[1][13]!.value,
        anyOf(isA<xls.DateCellValue>(), isA<xls.DateTimeCellValue>()));
    final archive = ZipDecoder().decodeBytes(bytes);
    final xml = XmlDocument.parse(utf8.decode(archive.files
        .singleWhere((f) => f.name.startsWith('xl/worksheets/sheet'))
        .content));
    expect(
        xml.findAllElements('autoFilter').single.getAttribute('ref'), 'A1:N3');
    expect(xml.findAllElements('pane').single.getAttribute('state'), 'frozen');
    expect(xml.findAllElements('col').length, greaterThan(3));
    expect(xml.findAllElements('row').first.getAttribute('ht'), isNotNull);
  });

  test(
      'purchase and ledger exports preserve credits, decimals and selected fields only',
      () {
    final rows = _rows(PmExcelService.exportDirectoryToExcel(
        records: [_vendor],
        isPurchase: true,
        columns: [
          PmDirectoryColumn.name,
          PmDirectoryColumn.order,
          PmDirectoryColumn.received,
          PmDirectoryColumn.balance
        ]));
    expect(rows.first.map((c) => c!.value.toString()),
        ['Vendor Name', 'Quotation', 'Paid', 'Balance']);
    expect(rows[1].skip(1).map(_number), [899.45, 950, -50.55]);
    for (final purchase in [true, false]) {
      final ledger = _rows(PmExcelService.exportLedgerToExcel(entries: [
        PmLedgerEntry(
            id: '1',
            projectId: 'demo',
            srNo: 1,
            date: _day,
            createdAt: _day,
            referenceNumber: '001234',
            orderValue: 900.5,
            extraWorkValue: 20,
            paymentReceived: -50.6)
      ], isPurchase: purchase));
      expect(ledger[1][3]!.value.toString(), '001234');
      expect(_number(ledger[1][8]), 900.5);
      expect(_number(ledger[1][purchase ? 9 : 10]), -50.6);
    }
  });

  test('Customer 360 has seven named sheets and numeric counts and totals',
      () async {
    final bytes = await CustomerReportService.generateExcelBytes(
        _customer,
        Customer360Data(
            pipelines: const [],
            tasks: const [],
            complaints: const [],
            serviceVisits: const [],
            quotations: const [
              {'grand_total': 501.25, 'status': 'approved'},
              {'grand_total': 102.75, 'status': 'draft'}
            ]));
    final tables = xls.Excel.decodeBytes(bytes).tables;
    expect(tables.length, 7);
    expect(tables.keys.first, 'Summary');
    final summary = tables['Summary']!.rows;
    expect(_number(summary[7][1]), 604);
    expect(_number(summary[8][1]), 501.25);
    expect(_number(summary[9][1]), 0);
  });

  test('multi-sheet typed cells keep percentages and literal text', () {
    final bytes = ExcelReport.encode([
      ReportSheet('Activity', [
        'Count',
        'Percent',
        'Phone',
        'When'
      ], [
        [5, .75, '+91 001', DateTime(2026, 12, 21, 14, 30)]
      ], percentColumns: {
        1
      }),
      const ReportSheet('Leads', [
        'Name',
        'Amount'
      ], [
        ['=DEMO', 37.8]
      ], moneyColumns: {
        1
      }),
    ]);
    final tabs = xls.Excel.decodeBytes(bytes).tables;
    expect(tabs.keys, ['Activity', 'Leads']);
    expect(_number(tabs['Activity']!.rows[1][1]), .75);
    expect(tabs['Activity']!.rows[1][3]!.value, isA<xls.DateTimeCellValue>());
    expect(tabs['Leads']!.rows[1][0]!.value, isA<xls.TextCellValue>());
    expect(_number(tabs['Leads']!.rows[1][1]), 37.8);
  });

  for (final size in [
    const Size(360, 740),
    const Size(820, 1000),
    const Size(1440, 860)
  ]) {
    testWidgets(
        'preview at $size scrolls both ways, updates options, saves once',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final original = FilePickerPlatform.instance;
      final downloads = _Downloads();
      FilePickerPlatform.instance = downloads;
      addTearDown(() => FilePickerPlatform.instance = original);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PmExcelPreviewModal(
        companyName: 'Demo',
        isPurchase: false,
        records: List.filled(50, _project),
        filtered: true,
      ))));
      await tester.pumpAndSettle();
      expect(downloads.names, isEmpty);
      final view = find.byType(ExcelPreviewTable);
      await tester.drag(view, const Offset(-500, 0));
      await tester.pumpAndSettle();
      final scrollable =
          find.descendant(of: view, matching: find.byType(Scrollable));
      expect(
          tester.stateList<ScrollableState>(scrollable).first.position.pixels,
          greaterThan(0));
      await tester.drag(view, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.stateList<ScrollableState>(scrollable).last.position.pixels,
          greaterThan(0));
      await tester.tap(
          find.text(size.width < 600 ? 'Columns' : 'Excel Export Columns'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reminder Date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reminder Date'));
      await tester.tap(find.text('Save Config'));
      await tester.pumpAndSettle();
      expect(find.textContaining('14 columns'), findsOneWidget);
      final download =
          find.text(size.width < 600 ? 'Download' : 'Download Excel (.xlsx)');
      await tester.tap(download);
      await tester.tap(download);
      await tester.pump();
      expect(downloads.names, ['Demo_Project_Directory_Filtered.xlsx']);
      expect(_rows(downloads.content!).length, 51);
      downloads.done.complete(null);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'inventory template is numeric and opening preview does not download',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () =>
                        ExcelService.downloadInventoryTemplate(context),
                    child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final preview =
        tester.widget<ExportPreviewDialog>(find.byType(ExportPreviewDialog));
    final row = _rows(preview.fileBytes)[1];
    expect(row[2]!.value, isA<xls.TextCellValue>());
    expect(row.skip(4).map(_number), [85000, 18, 24]);
  });

  testWidgets('refresh waits for the load, prevents repeats and allows retry',
      (tester) async {
    var calls = 0;
    final pending = Completer<void>();
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: DataRefreshButton(onPressed: () async {
      if (++calls == 1) await pending.future;
    }))));
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    await tester.tap(find.byType(IconButton));
    expect(calls, 1);
    pending.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not refresh'), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });
}
