// lib/features/project_manager/data/services/pm_loan_export_service.dart

import 'dart:typed_data';
import 'package:excel/excel.dart' as xl;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/pm_loan_account.dart';

class PmLoanExportService {
  static final _money = NumberFormat('#,##,##0.00', 'en_IN');
  static final _money0 = NumberFormat('#,##,##0', 'en_IN');
  static final _dateFmt = DateFormat('dd-MM-yyyy');
  static final _dateTimeFmt = DateFormat('dd/MM/yyyy hh:mm a');

  // ──────────────────────────────────────────────────────────────
  // 1. SINGLE LOAN ACCOUNT STATEMENT (PDF)
  // ──────────────────────────────────────────────────────────────
  static Future<Uint8List> generateAccountStatementPdf({
    required PmLoanAccount account,
    required String companyName,
  }) async {
    final doc = pw.Document();
    final txs = account.transactions;

    double runningBal = account.baseDisbursed;
    final rows = <List<String>>[];
    for (int i = 0; i < txs.length; i++) {
      final t = txs[i];
      if (t.isDisbursal) {
        runningBal += t.totalAmount;
      } else {
        runningBal = (runningBal - t.principalAmount).clamp(0.0, double.infinity);
      }
      rows.add([
        '${i + 1}',
        _dateFmt.format(t.date),
        t.entryType,
        t.emiNumber != null ? '#${t.emiNumber}' : '-',
        t.paymentMode,
        t.referenceNo?.trim().isNotEmpty == true ? t.referenceNo!.trim() : '-',
        t.isDisbursal ? '+${_money.format(t.totalAmount)}' : _money.format(t.totalAmount),
        t.principalAmount > 0 ? _money.format(t.principalAmount) : '-',
        t.interestAmount > 0 ? _money.format(t.interestAmount) : '-',
        t.otherCharges > 0 ? _money.format(t.otherCharges) : '-',
        _money.format(runningBal),
      ]);
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  companyName,
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
                pw.Text(
                  'LOAN ACCOUNT STATEMENT',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: const PdfColor(0.12, 0.16, 0.22),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Container(height: 1.4, color: PdfColors.black),
            pw.SizedBox(height: 2),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Text(
                'Generated: ${_dateTimeFmt.format(DateTime.now())}',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
              ),
            ),
            pw.SizedBox(height: 6),
          ],
        ),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '$companyName  •  ${account.accountName}',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
        build: (ctx) => [
          // Loan Profile Box
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: const PdfColor(0.97, 0.98, 0.99),
              border: pw.Border.all(color: const PdfColor(0.85, 0.88, 0.92), width: 0.6),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        '${account.accountName}  (${account.status})',
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: const PdfColor(0.06, 0.36, 0.9),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      _kv('Lender / Branch',
                          '${account.lenderName}${(account.branch ?? '').isNotEmpty ? ' • ${account.branch}' : ''}'),
                      _kv('Loan A/c No.', account.loanAccountNumber ?? 'N/A'),
                      _kv('Loan Type', account.loanType),
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _kv('Interest Rate',
                          '${account.interestRate.toStringAsFixed(2)}% p.a. (${account.rateType})'),
                      _kv('Tenure / EMIs',
                          '${account.tenureMonths} months (${account.emisPaid} paid, ${account.remainingEmis} left)'),
                      _kv('Monthly EMI',
                          'Rs. ${_money0.format(account.emiAmount)}  (Due day: ${account.dueDay ?? "-"})'),
                      _kv('Disbursal / Maturity',
                          '${account.disbursalDate != null ? _dateFmt.format(account.disbursalDate!) : "N/A"}  →  ${account.maturityDate != null ? _dateFmt.format(account.maturityDate!) : "N/A"}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),

          // Summary KPI Strip
          pw.Row(
            children: [
              _kpiBox('Total Disbursed', 'Rs. ${_money.format(account.totalDisbursed)}',
                  const PdfColor(0.06, 0.36, 0.9)),
              pw.SizedBox(width: 6),
              _kpiBox('Principal Paid', 'Rs. ${_money.format(account.totalPrincipalPaid)}',
                  const PdfColor(0.1, 0.6, 0.3)),
              pw.SizedBox(width: 6),
              _kpiBox('Interest Paid', 'Rs. ${_money.format(account.totalInterestPaid)}',
                  const PdfColor(0.85, 0.45, 0.05)),
              pw.SizedBox(width: 6),
              _kpiBox('Other Charges', 'Rs. ${_money.format(account.totalOtherCharges)}',
                  PdfColors.grey800),
              pw.SizedBox(width: 6),
              _kpiBox('Outstanding Balance',
                  'Rs. ${_money.format(account.outstandingBalance)}',
                  account.outstandingBalance > 0
                      ? const PdfColor(0.85, 0.15, 0.15)
                      : const PdfColor(0.1, 0.6, 0.3)),
            ],
          ),
          pw.SizedBox(height: 10),

          pw.Text(
            'LOAN TRANSACTION LEDGER (${txs.length} ENTRIES)',
            style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),

          if (rows.isEmpty)
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
              ),
              child: pw.Center(
                child: pw.Text(
                  'No debit or repayment entries recorded yet.',
                  style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
                ),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColor(0.12, 0.16, 0.22)),
              headerStyle: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              oddRowDecoration:
                  const pw.BoxDecoration(color: PdfColor(0.97, 0.98, 0.99)),
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              columnWidths: {
                0: const pw.FixedColumnWidth(20),
                1: const pw.FixedColumnWidth(54),
                2: const pw.FlexColumnWidth(1.5),
                3: const pw.FixedColumnWidth(32),
                4: const pw.FlexColumnWidth(1.1),
                5: const pw.FlexColumnWidth(1.1),
                6: const pw.FixedColumnWidth(62),
                7: const pw.FixedColumnWidth(58),
                8: const pw.FixedColumnWidth(54),
                9: const pw.FixedColumnWidth(48),
                10: const pw.FixedColumnWidth(64),
              },
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.center,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.center,
                4: pw.Alignment.centerLeft,
                5: pw.Alignment.centerLeft,
                6: pw.Alignment.centerRight,
                7: pw.Alignment.centerRight,
                8: pw.Alignment.centerRight,
                9: pw.Alignment.centerRight,
                10: pw.Alignment.centerRight,
              },
              headers: [
                'Sr',
                'Date',
                'Entry Type',
                'EMI #',
                'Mode',
                'Ref / UTR',
                'Total Amt',
                'Principal',
                'Interest',
                'Charges',
                'Balance',
              ],
              data: [
                ...rows,
                [
                  '',
                  '',
                  'TOTALS (DEBITS)',
                  '',
                  '',
                  '',
                  'Rs. ${_money.format(account.totalDebited)}',
                  'Rs. ${_money.format(account.totalPrincipalPaid)}',
                  'Rs. ${_money.format(account.totalInterestPaid)}',
                  'Rs. ${_money.format(account.totalOtherCharges)}',
                  'Rs. ${_money.format(account.outstandingBalance)}',
                ],
              ],
            ),
        ],
      ),
    );

    return doc.save();
  }

  // ──────────────────────────────────────────────────────────────
  // 2. PORTFOLIO SUMMARY OF ALL LOAN ACCOUNTS (PDF)
  // ──────────────────────────────────────────────────────────────
  static Future<Uint8List> generatePortfolioSummaryPdf({
    required List<PmLoanAccount> accounts,
    required String companyName,
  }) async {
    final doc = pw.Document();

    final totSanctioned =
        accounts.fold(0.0, (s, a) => s + a.sanctionedAmount);
    final totDisbursed = accounts.fold(0.0, (s, a) => s + a.totalDisbursed);
    final totPrincipal = accounts.fold(0.0, (s, a) => s + a.totalPrincipalPaid);
    final totInterest = accounts.fold(0.0, (s, a) => s + a.totalInterestPaid);
    final totCharges = accounts.fold(0.0, (s, a) => s + a.totalOtherCharges);
    final totOutstanding =
        accounts.fold(0.0, (s, a) => s + a.outstandingBalance);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  companyName,
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold),
                ),
                pw.Text(
                  'LOAN ACCOUNTS PORTFOLIO SUMMARY',
                  style: pw.TextStyle(
                      fontSize: 9.5, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
            pw.SizedBox(height: 3),
            pw.Container(height: 1.4, color: PdfColors.black),
            pw.SizedBox(height: 6),
          ],
        ),
        build: (ctx) => [
          pw.Row(
            children: [
              _kpiBox('Total Disbursed', 'Rs. ${_money.format(totDisbursed)}',
                  const PdfColor(0.06, 0.36, 0.9)),
              pw.SizedBox(width: 6),
              _kpiBox('Principal Paid', 'Rs. ${_money.format(totPrincipal)}',
                  const PdfColor(0.1, 0.6, 0.3)),
              pw.SizedBox(width: 6),
              _kpiBox('Interest + Charges',
                  'Rs. ${_money.format(totInterest + totCharges)}',
                  const PdfColor(0.85, 0.45, 0.05)),
              pw.SizedBox(width: 6),
              _kpiBox('Outstanding Balance',
                  'Rs. ${_money.format(totOutstanding)}',
                  const PdfColor(0.85, 0.15, 0.15)),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColor(0.12, 0.16, 0.22)),
            headerStyle: pw.TextStyle(
                fontSize: 7.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColor(0.97, 0.98, 0.99)),
            cellPadding:
                const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            cellAlignments: {
              0: pw.Alignment.center,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.centerRight,
              9: pw.Alignment.centerRight,
              10: pw.Alignment.centerRight,
              11: pw.Alignment.center,
            },
            headers: [
              'Sr',
              'Account Name',
              'Lender',
              'LAN',
              'Type',
              'Sanctioned',
              'Disbursed',
              'Principal Paid',
              'Interest Paid',
              'Charges',
              'Outstanding',
              'Status',
            ],
            data: [
              for (int i = 0; i < accounts.length; i++)
                [
                  '${i + 1}',
                  accounts[i].accountName,
                  accounts[i].lenderName,
                  accounts[i].loanAccountNumber ?? '-',
                  accounts[i].loanType,
                  _money.format(accounts[i].sanctionedAmount),
                  _money.format(accounts[i].totalDisbursed),
                  _money.format(accounts[i].totalPrincipalPaid),
                  _money.format(accounts[i].totalInterestPaid),
                  _money.format(accounts[i].totalOtherCharges),
                  _money.format(accounts[i].outstandingBalance),
                  accounts[i].status,
                ],
              [
                '',
                'TOTALS (${accounts.length} Accounts)',
                '',
                '',
                '',
                'Rs. ${_money.format(totSanctioned)}',
                'Rs. ${_money.format(totDisbursed)}',
                'Rs. ${_money.format(totPrincipal)}',
                'Rs. ${_money.format(totInterest)}',
                'Rs. ${_money.format(totCharges)}',
                'Rs. ${_money.format(totOutstanding)}',
                '',
              ],
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  // ──────────────────────────────────────────────────────────────
  // 3. SINGLE LOAN ACCOUNT STATEMENT (EXCEL)
  // ──────────────────────────────────────────────────────────────
  static Uint8List generateAccountStatementExcel({
    required PmLoanAccount account,
    required String companyName,
  }) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Loan Statement';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final headerStyle = xl.CellStyle(
      bold: true,
      backgroundColorHex: xl.ExcelColor.fromHexString('#1E293B'),
      fontColorHex: xl.ExcelColor.fromHexString('#FFFFFF'),
    );
    final totalStyle = xl.CellStyle(
      bold: true,
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
    );

    sheet.appendRow([xl.TextCellValue('$companyName — Loan Account Statement')]);
    sheet.appendRow([
      xl.TextCellValue('Account Name'),
      xl.TextCellValue(account.accountName),
      xl.TextCellValue('Lender'),
      xl.TextCellValue(account.lenderName),
      xl.TextCellValue('LAN'),
      xl.TextCellValue(account.loanAccountNumber ?? '-'),
    ]);
    sheet.appendRow([
      xl.TextCellValue('Loan Type'),
      xl.TextCellValue(account.loanType),
      xl.TextCellValue('Interest Rate'),
      xl.TextCellValue('${account.interestRate}% (${account.rateType})'),
      xl.TextCellValue('EMI Amount'),
      xl.DoubleCellValue(account.emiAmount),
    ]);
    sheet.appendRow([
      xl.TextCellValue('Sanctioned'),
      xl.DoubleCellValue(account.sanctionedAmount),
      xl.TextCellValue('Disbursed'),
      xl.DoubleCellValue(account.totalDisbursed),
      xl.TextCellValue('Outstanding'),
      xl.DoubleCellValue(account.outstandingBalance),
    ]);
    sheet.appendRow([xl.TextCellValue('')]);

    final headerRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue('Sr'),
      xl.TextCellValue('Date'),
      xl.TextCellValue('Entry Type'),
      xl.TextCellValue('EMI #'),
      xl.TextCellValue('Payment Mode'),
      xl.TextCellValue('Paid From'),
      xl.TextCellValue('Ref / UTR'),
      xl.TextCellValue('Particulars'),
      xl.TextCellValue('Total Amount'),
      xl.TextCellValue('Principal'),
      xl.TextCellValue('Interest'),
      xl.TextCellValue('Other Charges'),
      xl.TextCellValue('Running Balance'),
    ]);
    for (int c = 0; c < 13; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: headerRowIndex))
          .cellStyle = headerStyle;
    }

    double runningBal = account.baseDisbursed;
    for (int i = 0; i < account.transactions.length; i++) {
      final t = account.transactions[i];
      if (t.isDisbursal) {
        runningBal += t.totalAmount;
      } else {
        runningBal = (runningBal - t.principalAmount).clamp(0.0, double.infinity);
      }
      sheet.appendRow([
        xl.IntCellValue(i + 1),
        xl.TextCellValue(_dateFmt.format(t.date)),
        xl.TextCellValue(t.entryType),
        xl.TextCellValue(t.emiNumber?.toString() ?? ''),
        xl.TextCellValue(t.paymentMode),
        xl.TextCellValue(t.paidFromAccount ?? ''),
        xl.TextCellValue(t.referenceNo ?? ''),
        xl.TextCellValue(t.particulars ?? ''),
        xl.DoubleCellValue(t.totalAmount),
        xl.DoubleCellValue(t.principalAmount),
        xl.DoubleCellValue(t.interestAmount),
        xl.DoubleCellValue(t.otherCharges),
        xl.DoubleCellValue(runningBal),
      ]);
    }

    final totalRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue('TOTALS (DEBITS)'),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.DoubleCellValue(account.totalDebited),
      xl.DoubleCellValue(account.totalPrincipalPaid),
      xl.DoubleCellValue(account.totalInterestPaid),
      xl.DoubleCellValue(account.totalOtherCharges),
      xl.DoubleCellValue(account.outstandingBalance),
    ]);
    for (int c = 0; c < 13; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIndex))
          .cellStyle = totalStyle;
    }

    return Uint8List.fromList(wb.encode() ?? const []);
  }

  // ──────────────────────────────────────────────────────────────
  // 4. PORTFOLIO SUMMARY OF ALL LOAN ACCOUNTS (EXCEL)
  //    Matches exact register columns from user's Excel sheet:
  //    Sr No | A/C Type | Loan Type | Start Date | Sanction Amount |
  //    Sanction Date | Total Recovery | ACNO | CUST_NAME | Bank Name |
  //    Firm | Submission at bank | Email ID | Statement status
  // ──────────────────────────────────────────────────────────────
  static const List<String> portfolioExcelHeaders = [
    'Sr No',
    'A/C Type',
    'Loan Type',
    'Start Date',
    'Sanction Amount',
    'Sanction Date',
    'Total Recovery',
    'ACNO',
    'CUST_NAME',
    'Bank Name',
    'Firm',
    'Submission at bank',
    'Email ID',
    'Statement status',
  ];

  static final _excelDateFmt = DateFormat('dd-MMM-yy');

  static List<List<String>> buildPortfolioPreviewRows(
      List<PmLoanAccount> accounts) {
    return [
      for (int i = 0; i < accounts.length; i++)
        [
          '${i + 1}',
          accounts[i].acType,
          accounts[i].loanType,
          accounts[i].emiStartDate != null
              ? _excelDateFmt.format(accounts[i].emiStartDate!)
              : '',
          '₹ ${_money0.format(accounts[i].sanctionedAmount)}',
          accounts[i].sanctionDate != null
              ? _excelDateFmt.format(accounts[i].sanctionDate!)
              : (accounts[i].disbursalDate != null
                  ? _excelDateFmt.format(accounts[i].disbursalDate!)
                  : ''),
          '₹ ${_money0.format(accounts[i].totalRecovery > 0 ? accounts[i].totalRecovery : accounts[i].totalDebited)}',
          accounts[i].loanAccountNumber ?? '',
          accounts[i].accountName,
          accounts[i].lenderName,
          accounts[i].firmName ?? '',
          accounts[i].submissionAtBank ?? '',
          accounts[i].emailId ?? '',
          accounts[i].statementStatus ?? '',
        ],
    ];
  }

  static Uint8List generatePortfolioSummaryExcel({
    required List<PmLoanAccount> accounts,
    required String companyName,
  }) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Loan Accounts';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final thinBorder = xl.Border(
      borderStyle: xl.BorderStyle.Thin,
      borderColorHex: xl.ExcelColor.fromHexString('#CBD5E1'),
    );
    final headerBorder = xl.Border(
      borderStyle: xl.BorderStyle.Thin,
      borderColorHex: xl.ExcelColor.fromHexString('#0F172A'),
    );
    final totalBorder = xl.Border(
      borderStyle: xl.BorderStyle.Medium,
      borderColorHex: xl.ExcelColor.fromHexString('#1E293B'),
    );
    final currencyFmt = xl.CustomNumericNumFormat(formatCode: '₹#,##0');

    final titleStyle = xl.CellStyle(
      bold: true,
      fontSize: 13,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#1E1B4B'),
      verticalAlign: xl.VerticalAlign.Center,
    );
    final metaStyle = xl.CellStyle(
      italic: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#E0E7FF'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#312E81'),
    );
    final headerStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#193853'),
      horizontalAlign: xl.HorizontalAlign.Center,
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: headerBorder,
      bottomBorder: headerBorder,
      leftBorder: headerBorder,
      rightBorder: headerBorder,
    );
    final evenStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.white,
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final oddStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#F1F5F9'),
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final evenCurrStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.white,
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFmt,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final oddCurrStyle = xl.CellStyle(
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#F1F5F9'),
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFmt,
      topBorder: thinBorder,
      bottomBorder: thinBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final totalStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
      verticalAlign: xl.VerticalAlign.Center,
      topBorder: totalBorder,
      bottomBorder: totalBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );
    final totalCurrStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      backgroundColorHex: xl.ExcelColor.fromHexString('#E2E8F0'),
      horizontalAlign: xl.HorizontalAlign.Right,
      verticalAlign: xl.VerticalAlign.Center,
      numberFormat: currencyFmt,
      topBorder: totalBorder,
      bottomBorder: totalBorder,
      leftBorder: thinBorder,
      rightBorder: thinBorder,
    );

    final colCount = portfolioExcelHeaders.length;
    final lastCol = colCount - 1;

    // Row 0: Title Banner
    sheet.appendRow(List.generate(
      colCount,
      (i) => xl.TextCellValue(
          i == 0 ? '$companyName - LOAN ACCOUNTS REGISTER' : ''),
    ));
    sheet.merge(
      xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      xl.CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 0),
    );
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = titleStyle;
    }

    // Row 1: Meta row
    sheet.appendRow(List.generate(
      colCount,
      (i) => xl.TextCellValue(i == 0
          ? 'Generated On: ${_dateTimeFmt.format(DateTime.now())}   |   Total Accounts: ${accounts.length}'
          : ''),
    ));
    sheet.merge(
      xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      xl.CellIndex.indexByColumnRow(columnIndex: lastCol, rowIndex: 1),
    );
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
          .cellStyle = metaStyle;
    }

    // Row 2: Spacer
    sheet.appendRow([xl.TextCellValue('')]);

    // Row 3: Table Headers
    final maxLens = portfolioExcelHeaders.map((h) => h.length).toList();
    final headerRowIndex = sheet.maxRows;
    sheet.appendRow(
        portfolioExcelHeaders.map((h) => xl.TextCellValue(h)).toList());
    for (int c = 0; c < colCount; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: headerRowIndex))
          .cellStyle = headerStyle;
    }

    final dataStartRow1Based = headerRowIndex + 2;
    for (int i = 0; i < accounts.length; i++) {
      final a = accounts[i];
      final rec = a.totalRecovery > 0 ? a.totalRecovery : a.totalDebited;
      final rowIndex = sheet.maxRows;
      final startStr =
          a.emiStartDate != null ? _excelDateFmt.format(a.emiStartDate!) : '';
      final sancDateStr = a.sanctionDate != null
          ? _excelDateFmt.format(a.sanctionDate!)
          : (a.disbursalDate != null
              ? _excelDateFmt.format(a.disbursalDate!)
              : '');

      final displayLens = [
        '${i + 1}',
        a.acType,
        a.loanType,
        startStr,
        '₹ ${_money0.format(a.sanctionedAmount)}',
        sancDateStr,
        '₹ ${_money0.format(rec)}',
        a.loanAccountNumber ?? '',
        a.accountName,
        a.lenderName,
        a.firmName ?? '',
        a.submissionAtBank ?? '',
        a.emailId ?? '',
        a.statementStatus ?? '',
      ];
      for (int c = 0; c < colCount; c++) {
        if (displayLens[c].length > maxLens[c]) {
          maxLens[c] = displayLens[c].length;
        }
      }

      sheet.appendRow([
        xl.IntCellValue(i + 1),
        xl.TextCellValue(a.acType),
        xl.TextCellValue(a.loanType),
        xl.TextCellValue(startStr),
        xl.DoubleCellValue(a.sanctionedAmount),
        xl.TextCellValue(sancDateStr),
        xl.DoubleCellValue(rec),
        xl.TextCellValue(a.loanAccountNumber ?? ''),
        xl.TextCellValue(a.accountName),
        xl.TextCellValue(a.lenderName),
        xl.TextCellValue(a.firmName ?? ''),
        xl.TextCellValue(a.submissionAtBank ?? ''),
        xl.TextCellValue(a.emailId ?? ''),
        xl.TextCellValue(a.statementStatus ?? ''),
      ]);

      for (int c = 0; c < colCount; c++) {
        final isCurr = c == 4 || c == 6;
        sheet
            .cell(xl.CellIndex.indexByColumnRow(
                columnIndex: c, rowIndex: rowIndex))
            .cellStyle = isCurr
                ? (i.isEven ? evenCurrStyle : oddCurrStyle)
                : (i.isEven ? evenStyle : oddStyle);
      }
    }

    // Total Row with live SUM formulas
    final dataEndRow1Based = dataStartRow1Based + accounts.length - 1;
    final totalRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue(''),
      xl.TextCellValue('TOTAL'),
      xl.TextCellValue('${accounts.length} A/c'),
      xl.TextCellValue(''),
      accounts.isNotEmpty
          ? xl.FormulaCellValue('SUM(E$dataStartRow1Based:E$dataEndRow1Based)')
          : xl.DoubleCellValue(0),
      xl.TextCellValue(''),
      accounts.isNotEmpty
          ? xl.FormulaCellValue('SUM(G$dataStartRow1Based:G$dataEndRow1Based)')
          : xl.DoubleCellValue(0),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
    ]);
    for (int c = 0; c < colCount; c++) {
      final isCurr = c == 4 || c == 6;
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIndex))
          .cellStyle = isCurr ? totalCurrStyle : totalStyle;
    }

    for (int c = 0; c < colCount; c++) {
      sheet.setColumnWidth(c, (maxLens[c] + 5).clamp(9, 44).toDouble());
    }

    return Uint8List.fromList(wb.encode() ?? const []);
  }

  // ──────────────────────────────────────────────────────────────
  // 5. LOAN ACCOUNTS IMPORT TEMPLATE (EXCEL)
  // ──────────────────────────────────────────────────────────────
  static Uint8List generateImportTemplateExcel({
    required String companyName,
  }) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Loan Import Template';
    final sheet = wb[sheetName];
    wb.setDefaultSheet(sheetName);
    if (wb.sheets.containsKey('Sheet1')) wb.delete('Sheet1');

    final noteStyle = xl.CellStyle(
      italic: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.fromHexString('#475569'),
      backgroundColorHex: xl.ExcelColor.fromHexString('#FEF9C3'),
    );
    final headerStyle = xl.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: xl.ExcelColor.white,
      backgroundColorHex: xl.ExcelColor.fromHexString('#193853'),
      horizontalAlign: xl.HorizontalAlign.Center,
    );
    final currencyFmt = xl.CustomNumericNumFormat(formatCode: '₹#,##0');
    final currStyle = xl.CellStyle(
      fontSize: 10,
      numberFormat: currencyFmt,
    );

    final cols = portfolioExcelHeaders.sublist(1); // Exclude auto Sr No
    sheet.appendRow(List.generate(
      cols.length,
      (i) => xl.TextCellValue(i == 0
          ? '$companyName - Loan Import Template: Existing accounts are matched & updated by ACNO. Dates: dd-MMM-yy (e.g. 21-Jul-22).'
          : ''),
    ));
    sheet.merge(
      xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      xl.CellIndex.indexByColumnRow(columnIndex: cols.length - 1, rowIndex: 0),
    );
    for (int c = 0; c < cols.length; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = noteStyle;
    }

    sheet.appendRow(cols.map((h) => xl.TextCellValue(h)).toList());
    for (int c = 0; c < cols.length; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
          .cellStyle = headerStyle;
    }

    // Two sample rows matching the user's register
    sheet.appendRow([
      xl.TextCellValue('Loan'),
      xl.TextCellValue('Auto Loan'),
      xl.TextCellValue(''),
      xl.DoubleCellValue(1400000),
      xl.TextCellValue('08-Feb-22'),
      xl.DoubleCellValue(67000),
      xl.TextCellValue('60408849557'),
      xl.TextCellValue('PERFECT ENGINEERING'),
      xl.TextCellValue('BOM'),
      xl.TextCellValue('Solar'),
      xl.TextCellValue(''),
      xl.TextCellValue('perfectsolarindia@gmail.com'),
      xl.TextCellValue(''),
    ]);
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 2))
        .cellStyle = currStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 2))
        .cellStyle = currStyle;

    sheet.appendRow([
      xl.TextCellValue('Loan CC'),
      xl.TextCellValue('CC'),
      xl.TextCellValue('29-May-18'),
      xl.DoubleCellValue(13000000),
      xl.TextCellValue('05-Jun-26'),
      xl.DoubleCellValue(8500),
      xl.TextCellValue('60307957012'),
      xl.TextCellValue('INSIYA TRADING CORPORATION'),
      xl.TextCellValue('BOM'),
      xl.TextCellValue('Trading'),
      xl.TextCellValue(''),
      xl.TextCellValue('insiyaindia@gmail.com'),
      xl.TextCellValue(''),
    ]);
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: 3))
        .cellStyle = currStyle;
    sheet
        .cell(xl.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 3))
        .cellStyle = currStyle;

    for (int c = 0; c < cols.length; c++) {
      sheet.setColumnWidth(c, (cols[c].length + 10).clamp(12, 34).toDouble());
    }

    return Uint8List.fromList(wb.encode() ?? const []);
  }

  // ──────────────────────────────────────────────────────────────
  // 6. PARSE IMPORTED LOAN ACCOUNTS EXCEL
  // ──────────────────────────────────────────────────────────────
  static DateTime? _parseExcelDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is xl.DateCellValue) return raw.asDateTimeLocal();
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso;
    for (final pattern in const [
      'dd-MMM-yy',
      'd-MMM-yy',
      'dd-MMM-yyyy',
      'd-MMM-yyyy',
      'dd-MM-yyyy',
      'dd/MM/yyyy',
      'yyyy-MM-dd',
      'dd/MM/yy',
    ]) {
      try {
        return DateFormat(pattern).parseStrict(s);
      } catch (_) {}
    }
    return null;
  }

  static double _parseMoney(dynamic raw) {
    if (raw == null) return 0;
    if (raw is xl.DoubleCellValue) return raw.value;
    if (raw is xl.IntCellValue) return raw.value.toDouble();
    final cleaned = raw
        .toString()
        .replaceAll('₹', '')
        .replaceAll('Rs.', '')
        .replaceAll('Rs', '')
        .replaceAll(',', '')
        .trim();
    return double.tryParse(cleaned) ?? 0;
  }

  static List<Map<String, dynamic>> parseImportExcel({
    required Uint8List bytes,
    required String companyId,
  }) {
    final wb = xl.Excel.decodeBytes(bytes);
    if (wb.tables.isEmpty) {
      throw StateError('The selected Excel file has no sheets.');
    }
    final table = wb.tables[wb.tables.keys.first]!;
    final rows = table.rows;
    if (rows.isEmpty) return const [];

    // Locate header row dynamically (first 10 rows)
    int headerRowIdx = -1;
    final colMap = <String, int>{};
    for (int r = 0; r < rows.length && r < 10; r++) {
      final headers = rows[r]
          .map((c) => (c?.value?.toString() ?? '')
              .trim()
              .toLowerCase()
              .replaceAll(RegExp(r'\s+'), ' '))
          .toList();
      final hasAcno = headers.any((h) => h.contains('acno') || h.contains('account no'));
      final hasCust = headers.any((h) => h.contains('cust') || h.contains('account name'));
      if (hasAcno || hasCust) {
        headerRowIdx = r;
        for (int c = 0; c < headers.length; c++) {
          final h = headers[c];
          if (h.contains('a/c type') || h == 'ac type') {
            colMap['ac_type'] = c;
          } else if (h.contains('loan type')) {
            colMap['loan_type'] = c;
          } else if (h.contains('start date')) {
            colMap['start_date'] = c;
          } else if (h.contains('sanction amount') || h.contains('sanctioned')) {
            colMap['sanctioned_amount'] = c;
          } else if (h.contains('sanction date')) {
            colMap['sanction_date'] = c;
          } else if (h.contains('recovery')) {
            colMap['total_recovery'] = c;
          } else if (h.contains('acno') || h.contains('account no') || h == 'lan') {
            colMap['acno'] = c;
          } else if (h.contains('cust') || h.contains('account name')) {
            colMap['cust_name'] = c;
          } else if (h.contains('bank name') || h == 'lender') {
            colMap['bank_name'] = c;
          } else if (h == 'firm') {
            colMap['firm_name'] = c;
          } else if (h.contains('submission')) {
            colMap['submission_at_bank'] = c;
          } else if (h.contains('email')) {
            colMap['email_id'] = c;
          } else if (h.contains('statement')) {
            colMap['statement_status'] = c;
          }
        }
        break;
      }
    }

    if (headerRowIdx == -1) {
      throw StateError(
          'Could not find header row (expected ACNO, CUST_NAME, Sanction Amount, etc.).');
    }

    String cellStr(List<xl.Data?> row, String key) {
      final idx = colMap[key];
      if (idx == null || idx >= row.length) return '';
      return (row[idx]?.value?.toString() ?? '').trim();
    }

    xl.CellValue? cellVal(List<xl.Data?> row, String key) {
      final idx = colMap[key];
      if (idx == null || idx >= row.length) return null;
      return row[idx]?.value;
    }

    final parsed = <Map<String, dynamic>>[];
    final seenAcno = <String>{};

    for (int r = headerRowIdx + 1; r < rows.length; r++) {
      final row = rows[r];
      final custName = cellStr(row, 'cust_name');
      final acno = cellStr(row, 'acno');
      if (custName.isEmpty && acno.isEmpty) continue;
      if (custName.toUpperCase() == 'TOTAL' ||
          cellStr(row, 'ac_type').toUpperCase() == 'TOTAL') {
        continue;
      }
      if (acno.isNotEmpty) {
        final key = acno.toLowerCase();
        if (seenAcno.contains(key)) continue;
        seenAcno.add(key);
      }

      final startDate = _parseExcelDate(cellVal(row, 'start_date'));
      final sancDate = _parseExcelDate(cellVal(row, 'sanction_date'));
      final sancAmt = _parseMoney(cellVal(row, 'sanctioned_amount'));
      final recovery = _parseMoney(cellVal(row, 'total_recovery'));
      final acType = cellStr(row, 'ac_type');
      final loanType = cellStr(row, 'loan_type');
      final bank = cellStr(row, 'bank_name');
      final firm = cellStr(row, 'firm_name');
      final sub = cellStr(row, 'submission_at_bank');
      final email = cellStr(row, 'email_id');
      final stmt = cellStr(row, 'statement_status');

      parsed.add({
        'company_id': companyId,
        'ac_type': acType.isNotEmpty ? acType : 'Loan',
        'loan_type': loanType.isNotEmpty ? loanType : 'Term Loan',
        'account_name': custName.isNotEmpty ? custName : 'Loan Account',
        'lender_name': bank.isNotEmpty ? bank : 'Bank',
        'loan_account_number': acno.isNotEmpty ? acno : null,
        'sanctioned_amount': sancAmt,
        'disbursed_amount': sancAmt,
        'total_recovery': recovery,
        'emi_start_date': startDate?.toIso8601String().split('T').first,
        'sanction_date': sancDate?.toIso8601String().split('T').first,
        'disbursal_date': sancDate?.toIso8601String().split('T').first,
        'firm_name': firm.isNotEmpty ? firm : null,
        'submission_at_bank': sub.isNotEmpty ? sub : null,
        'email_id': email.isNotEmpty ? email : null,
        'statement_status': stmt.isNotEmpty ? stmt : null,
        'status': 'Active',
      });
    }

    return parsed;
  }

  static pw.Widget _kv(String label, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 82,
            child: pw.Text(
              '$label:',
              style: pw.TextStyle(
                  fontSize: 7.5,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.grey700),
            ),
          ),
          pw.Expanded(
            child: pw.Text(value, style: const pw.TextStyle(fontSize: 7.8)),
          ),
        ],
      ),
    );
  }

  static pw.Widget _kpiBox(String label, String value, PdfColor color) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: pw.BoxDecoration(
          color: const PdfColor(0.98, 0.98, 0.99),
          border: pw.Border.all(
              color: const PdfColor(0.85, 0.88, 0.92), width: 0.6),
          borderRadius: pw.BorderRadius.circular(3),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(label,
                style:
                    const pw.TextStyle(fontSize: 7.2, color: PdfColors.grey700)),
            pw.SizedBox(height: 2),
            pw.Text(value,
                style: pw.TextStyle(
                    fontSize: 9, fontWeight: pw.FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
}
