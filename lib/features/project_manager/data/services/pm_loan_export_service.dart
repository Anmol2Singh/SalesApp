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
  // ──────────────────────────────────────────────────────────────
  static Uint8List generatePortfolioSummaryExcel({
    required List<PmLoanAccount> accounts,
    required String companyName,
  }) {
    final wb = xl.Excel.createExcel();
    const sheetName = 'Loan Accounts';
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

    sheet.appendRow([xl.TextCellValue('$companyName — Loan Accounts Summary')]);
    sheet.appendRow([
      xl.TextCellValue('Generated On'),
      xl.TextCellValue(_dateTimeFmt.format(DateTime.now())),
    ]);
    sheet.appendRow([xl.TextCellValue('')]);

    final headerRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue('Sr'),
      xl.TextCellValue('Account Name'),
      xl.TextCellValue('Lender'),
      xl.TextCellValue('Branch'),
      xl.TextCellValue('LAN'),
      xl.TextCellValue('Loan Type'),
      xl.TextCellValue('Interest %'),
      xl.TextCellValue('Rate Type'),
      xl.TextCellValue('Tenure (Mo)'),
      xl.TextCellValue('EMI Amount'),
      xl.TextCellValue('Due Day'),
      xl.TextCellValue('Sanctioned'),
      xl.TextCellValue('Disbursed'),
      xl.TextCellValue('Principal Paid'),
      xl.TextCellValue('Interest Paid'),
      xl.TextCellValue('Other Charges'),
      xl.TextCellValue('Outstanding'),
      xl.TextCellValue('Status'),
    ]);
    for (int c = 0; c < 18; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: headerRowIndex))
          .cellStyle = headerStyle;
    }

    double totSanc = 0, totDisb = 0, totPrin = 0, totInt = 0, totChg = 0, totOut = 0;
    for (int i = 0; i < accounts.length; i++) {
      final a = accounts[i];
      totSanc += a.sanctionedAmount;
      totDisb += a.totalDisbursed;
      totPrin += a.totalPrincipalPaid;
      totInt += a.totalInterestPaid;
      totChg += a.totalOtherCharges;
      totOut += a.outstandingBalance;
      sheet.appendRow([
        xl.IntCellValue(i + 1),
        xl.TextCellValue(a.accountName),
        xl.TextCellValue(a.lenderName),
        xl.TextCellValue(a.branch ?? ''),
        xl.TextCellValue(a.loanAccountNumber ?? ''),
        xl.TextCellValue(a.loanType),
        xl.DoubleCellValue(a.interestRate),
        xl.TextCellValue(a.rateType),
        xl.IntCellValue(a.tenureMonths),
        xl.DoubleCellValue(a.emiAmount),
        xl.TextCellValue(a.dueDay?.toString() ?? ''),
        xl.DoubleCellValue(a.sanctionedAmount),
        xl.DoubleCellValue(a.totalDisbursed),
        xl.DoubleCellValue(a.totalPrincipalPaid),
        xl.DoubleCellValue(a.totalInterestPaid),
        xl.DoubleCellValue(a.totalOtherCharges),
        xl.DoubleCellValue(a.outstandingBalance),
        xl.TextCellValue(a.status),
      ]);
    }

    final totalRowIndex = sheet.maxRows;
    sheet.appendRow([
      xl.TextCellValue(''),
      xl.TextCellValue('TOTALS'),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.TextCellValue(''),
      xl.DoubleCellValue(totSanc),
      xl.DoubleCellValue(totDisb),
      xl.DoubleCellValue(totPrin),
      xl.DoubleCellValue(totInt),
      xl.DoubleCellValue(totChg),
      xl.DoubleCellValue(totOut),
      xl.TextCellValue(''),
    ]);
    for (int c = 0; c < 18; c++) {
      sheet
          .cell(xl.CellIndex.indexByColumnRow(
              columnIndex: c, rowIndex: totalRowIndex))
          .cellStyle = totalStyle;
    }

    return Uint8List.fromList(wb.encode() ?? const []);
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
