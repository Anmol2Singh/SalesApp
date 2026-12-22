import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:salesapp/core/models/inventory_item.dart';
import 'package:salesapp/core/models/supplementary_item.dart';
import 'package:salesapp/features/admin/providers/inventory_provider.dart';
import 'package:salesapp/features/project_manager/data/models/pm_checklist_item.dart';
import 'package:salesapp/features/project_manager/presentation/tabs/pm_swh_checklist_tab.dart';
import 'package:salesapp/features/project_manager/data/models/pm_project.dart';
import 'package:salesapp/features/project_manager/data/models/pm_purchase.dart';
import 'package:salesapp/features/project_manager/presentation/screens/pm_dashboard_screen.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_directory_columns.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_directory_table.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_excel_preview_modal.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_kpi_summary.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_payment_date_filter_bar.dart';
import 'package:salesapp/features/project_manager/presentation/widgets/pm_stat_card.dart';
import 'package:salesapp/features/project_manager/providers/pm_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

final now = DateTime.now();
final _projects = [
  for (var i = 0; i < 3; i++)
    PmProject(
      id: 'project$i',
      idNo: 3100 + i,
      customerId: 'test-$i',
      orderType: 'Heat Pump',
      siteName: 'Office $i',
      address: 'Demo address $i',
      orderValue: 1200,
      paymentReceived: 500,
      extraWorkValue: 100,
      reminderDate: now,
      createdAt: i == 0 ? now.toUtc() : DateTime(now.year - i, 1, 1),
    ),
];

void _size(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _tap(WidgetTester tester, String label) async {
  final finder = find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Widget _table({bool purchase = false}) => MaterialApp(
        home: Scaffold(
      body: SingleChildScrollView(
          child: PmDirectoryTable(
        records: purchase
            ? [
                PmPurchase(
                    id: 'vendor',
                    idNo: 111,
                    siteName: 'A vendor',
                    orderType: 'Supply',
                    createdAt: now,
                    updatedAt: now),
              ]
            : _projects,
        isPurchase: purchase,
        sortField: 'id_no',
        sortAscending: false,
        onSort: (_) {},
      )),
    ));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('checklist searches both catalogs in one field', (tester) async {
    _size(tester, const Size(1100, 920));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          pmChecklistItemsProvider('p').overrideWith((ref) async => []),
          inventoryProvider.overrideWith((ref) async => [
                InventoryItem(id: 'i', itemName: 'Pump motor', createdAt: now),
              ]),
          supplementaryItemsProvider.overrideWith((ref) async => [
                const SupplementaryItem(
                    name: 'Pump fitting', rate: 100, amount: 100),
              ]),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: PmSwhChecklistTab(projectId: 'p', onRefresh: () {})))));
    await tester.pumpAndSettle();
    await _tap(tester, 'Add Item');
    final field = find.byType(TextFormField).first;
    await tester.enterText(field, 'pump');
    await tester.pumpAndSettle();
    expect(find.text('Pump motor'), findsOneWidget);
    await _tap(tester, 'Pump fitting');
    expect(
        tester.widget<TextFormField>(field).controller!.text, 'Pump fitting');
    expect(tester.state<FormState>(find.byType(Form)).validate(), isTrue);
  });

  testWidgets('PM search preserves spaces and caret while matching words',
      (tester) async {
    _size(tester, const Size(1520, 1050));
    await tester.pumpWidget(ProviderScope(overrides: [
      pmProjectsListProvider.overrideWith((ref) async => _projects),
      pmCustomerPaymentsListProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PmDashboardScreen())));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).first;
    for (final query in ['Office', 'Office ', 'Office 1']) {
      await tester.enterText(field, query);
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(field).controller!;
      expect(controller.text, query);
      expect(
          controller.selection, TextSelection.collapsed(offset: query.length));
    }
    expect(find.text('1 Total'), findsOneWidget);
  });

  testWidgets('checklist fits with long remarks and visible actions',
      (tester) async {
    _size(tester, const Size(1440, 900));
    final item = PmChecklistItem(
        id: '1',
        projectId: 'p',
        itemName: 'Pump assembly',
        remark: 'Long checklist note ' * 12,
        createdAt: now);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          pmChecklistItemsProvider('p').overrideWith((ref) async => [item]),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: PmSwhChecklistTab(projectId: 'p', onRefresh: () {})))));
    for (final width in [1440.0, 1000.0, 768.0, 360.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expect(find.text(item.remark!), findsOneWidget);
      expect(tester.getRect(find.byTooltip('Delete Item')).right,
          lessThanOrEqualTo(width));
      expect(
          find.byWidgetPredicate((w) =>
              w is SingleChildScrollView &&
              w.scrollDirection == Axis.horizontal),
          findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  test(
      'calendar boundaries include the last date across month and year changes',
      () {
    final ref = DateTime(2026, 1, 1, 22);
    final week = PmKpiPeriod.week.rangeAt(ref)!;
    expect(week.start, DateTime(2025, 12, 29));
    expect(week.end, DateTime(2026, 1, 4));
    expect(PmKpiPeriod.today.rangeAt(ref)!.start, DateTime(2026, 1, 1));
    expect(PmKpiPeriod.month.rangeAt(DateTime(2024, 2, 11))!.end,
        DateTime(2024, 2, 29));
    expect(PmKpiPeriod.year.rangeAt(ref)!.end, DateTime(2026, 12, 31));
    expect(PmKpiPeriod.lifetime.rangeAt(ref), isNull);
    final range =
        DateTimeRange(start: DateTime(2025, 1, 1), end: DateTime(2025, 1, 2));
    expect(PmKpiPeriod.custom.rangeAt(ref, customRange: range), range);
  });

  testWidgets(
      'only KPI totals change while directory, selections, payments and exports stay intact',
      (tester) async {
    _size(tester, const Size(1520, 1050));
    var loads = 0;
    await tester.pumpWidget(ProviderScope(overrides: [
      pmProjectsListProvider.overrideWith((ref) async {
        loads++;
        return _projects;
      }),
      pmCustomerPaymentsListProvider.overrideWith((ref) async => []),
    ], child: const MaterialApp(home: PmDashboardScreen())));
    await tester.pumpAndSettle();
    List<String> values() => tester
        .widgetList<PmStatCard>(find.byType(PmStatCard))
        .map((card) => card.value)
        .toList();
    expect(values(), ['3', '₹3,600', '₹1,500', '₹2,400']);
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    final directory =
        tester.widget<PmDirectoryTable>(find.byType(PmDirectoryTable));
    for (final label in ['Today', 'This Week', 'This Month', 'This Year']) {
      await _tap(tester, label);
      expect(values(), ['1', '₹1,200', '₹500', '₹800']);
      expect(find.text('3 Total'), findsOneWidget);
      expect(find.text('1 selected'), findsOneWidget);
      expect(tester.widget<PmDirectoryTable>(find.byType(PmDirectoryTable)),
          same(directory));
    }
    await _tap(tester, 'Custom range');
    await _tap(tester, 'Apply');
    expect(values().first, '1');
    expect(loads, 1);
    await _tap(tester, 'Export to Excel');
    expect(
        tester
            .widget<PmExcelPreviewModal>(find.byType(PmExcelPreviewModal))
            .records
            .length,
        3);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();
    await _tap(tester, 'Customer Payments');
    expect(
        tester
            .widget<PmPaymentDateFilterBar>(find.byType(PmPaymentDateFilterBar))
            .filter
            .isActive,
        isFalse);
    await _tap(tester, 'Lifetime');
    expect(values().first, '3');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'all fields selectable, popup stays open, cancel is safe, settings persist by mode',
      (tester) async {
    _size(tester, const Size(1230, 850));
    SharedPreferences.setMockInitialValues({
      'pm_directory_visible_columns_v2_sales': <String>['type', 'balance']
    });
    await tester.pumpWidget(_table());
    await tester.pumpAndSettle();
    expect(find.text('ID'), findsOneWidget);
    expect(find.text('MOBILE NO.'), findsNothing);
    await _tap(tester, 'Columns');
    expect(find.byType(CheckboxListTile),
        findsNWidgets(PmTableColumn.available(false).length));
    await _tap(tester, 'ID');
    await _tap(tester, 'Customer / Site Name');
    await _tap(tester, 'Action');
    await _tap(tester, 'Cancel');
    expect(find.text('ID'), findsOneWidget);
    await _tap(tester, 'Columns');
    await _tap(tester, 'Clear');
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull);
    await tester.enterText(find.byType(TextField), 'balance');
    await tester.pumpAndSettle();
    await _tap(tester, 'Balance');
    await _tap(tester, 'Apply');
    expect(find.text('ID'), findsNothing);
    expect(tester.widget<DataTable>(find.byType(DataTable)).columns.length, 1);
    await tester.pumpWidget(_table(purchase: true));
    await tester.pumpAndSettle();
    expect(find.text('VENDOR ID'), findsOneWidget);
    await _tap(tester, 'Columns');
    expect(find.text('Extra Work'), findsNothing);
    await _tap(tester, 'Select all');
    await _tap(tester, 'Apply');
    expect(tester.widget<DataTable>(find.byType(DataTable)).columns.length,
        PmTableColumn.available(true).length);
    await tester.pumpWidget(_table());
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(find.byType(DataTable)).columns.length, 1);
    await _tap(tester, 'Columns');
    await _tap(tester, 'Reset');
    await _tap(tester, 'Apply');
    expect(find.text('CUSTOMER / SITE NAME'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 768.0, 1180.0]) {
    testWidgets('top scrollbar and multi-select at $width', (tester) async {
      _size(tester, Size(width, 800));
      await tester.pumpWidget(_table());
      await tester.pumpAndSettle();
      await _tap(tester, 'Columns');
      await _tap(tester, 'Select all');
      await _tap(tester, 'Apply');
      expect(tester.widget<DataTable>(find.byType(DataTable)).columns.length,
          PmTableColumn.available(false).length);
      final bar = find.byKey(const ValueKey('directory-horizontal-bar'));
      final scroll = tester.widget<RawScrollbar>(bar);
      expect(scroll.scrollbarOrientation, ScrollbarOrientation.top);
      expect(scroll.controller!.position.maxScrollExtent, greaterThan(0));
      expect(tester.getTopLeft(bar).dy,
          lessThan(tester.getTopLeft(find.text('ID')).dy));
      await tester.dragFrom(
          tester.getTopLeft(bar) + const Offset(22, 7), Offset(width / 3, 0));
      await tester.pumpAndSettle();
      expect(scroll.controller!.offset, greaterThan(0));
      if (width < 800) {
        await _tap(tester, 'Cards');
        expect(find.byType(DataTable), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
