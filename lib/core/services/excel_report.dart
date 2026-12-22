import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:xml/xml.dart';

/// A raw, typed table. Only the preview formats values as strings.
/// Identifiers, contact numbers and codes must stay strings, even if all digits.
class ReportSheet {
  final String name;
  final List<String> headers;
  final List<List<Object?>> rows;
  final Set<int> moneyColumns;
  final Set<int> percentColumns;
  final Set<int> dateColumns;
  final Map<int, double> widths;
  final Set<int> moneyRows;

  const ReportSheet(
    this.name,
    this.headers,
    this.rows, {
    this.moneyColumns = const {},
    this.percentColumns = const {},
    this.dateColumns = const {},
    this.widths = const {},
    this.moneyRows = const {},
  });

  static final _money = NumberFormat('#,##,##0.00', 'en_IN');
  static final _percent = NumberFormat('0.##%', 'en_IN');
  static final _date = DateFormat('dd-MM-yyyy');
  static final _timestamp = DateFormat('dd-MM-yyyy HH:mm');

  String display(int x, Object? value) {
    if (value is DateTime) {
      return (dateColumns.contains(x) ? _date : _timestamp).format(value);
    }
    if (value is num) {
      if (moneyColumns.contains(x)) return '₹${_money.format(value)}';
      if (percentColumns.contains(x)) return _percent.format(value);
    }
    return value?.toString() ?? '';
  }

  List<List<String>> get preview => [
        for (final row in rows)
          [for (final (x, value) in row.indexed) display(x, value)],
      ];

  Uint8List encode() => ExcelReport.encode([this]);
}

class ExcelReport {
  static final _header = CellStyle(
    bold: true,
    fontSize: 11,
    fontFamily: 'Calibri',
    backgroundColorHex: ExcelColor.fromHexString('#193853'),
    fontColorHex: ExcelColor.white,
    horizontalAlign: HorizontalAlign.Center,
    verticalAlign: VerticalAlign.Center,
    textWrapping: TextWrapping.WrapText,
    rightBorder:
        Border(borderStyle: BorderStyle.Thin, borderColorHex: ExcelColor.white),
  );
  static const _money =
      CustomNumericNumFormat(formatCode: '"₹"#,##0.00;("₹"#,##0.00);"₹"0.00');
  static const _date = CustomDateTimeNumFormat(formatCode: 'dd-mm-yyyy');
  static const _timestamp =
      CustomDateTimeNumFormat(formatCode: 'dd-mm-yyyy hh:mm');

  static Uint8List encode(List<ReportSheet> tables) {
    final excel = Excel.createExcel();
    excel.rename(excel.getDefaultSheet()!, tables.first.name);
    for (final table in tables) {
      _write(excel[table.name], table);
    }
    // Excel.save() triggers its own web download. Only the explicit Download
    // action should save a file, and only with the user's intended filename.
    final bytes = excel.encode();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Could not generate Excel file.');
    }
    return _addTableViews(bytes);
  }

  static void _write(Sheet sheet, ReportSheet table) {
    final styles = <(bool, NumFormat, bool), CellStyle>{};
    final widths = <double>[];
    for (final (x, heading) in table.headers.indexed) {
      final numeric = table.moneyColumns.contains(x);
      var width = math.max(numeric ? 22 : 12, heading.length + 6).toDouble();
      for (final row in table.rows) {
        final value = row[x];
        if (value == null) continue;
        final size = value is DateTime
            ? (table.dateColumns.contains(x) ? 16 : 24)
            : value is num
                ? table.display(x, value).length + 5
                : (value.toString().length * 1.1).ceil() + 4;
        width = math.max(width, math.min(size, 48).toDouble());
      }
      widths.add(math.max(width, table.widths[x] ?? 0));
      sheet.setColumnWidth(x, widths[x]);
      sheet.updateCell(CellIndex.indexByColumnRow(columnIndex: x, rowIndex: 0),
          TextCellValue(heading),
          cellStyle: _header);
    }
    sheet.setRowHeight(0, 30);

    for (final (i, row) in table.rows.indexed) {
      var lines = 1;
      for (final (x, value) in row.indexed) {
        final money = table.moneyColumns.contains(x) ||
            (value is num && table.moneyRows.contains(i));
        final dateOnly = table.dateColumns.contains(x);
        final percent = table.percentColumns.contains(x);
        final (cell, format) = switch (value) {
          DateTime dt when dateOnly => (DateCellValue.fromDateTime(dt), _date),
          DateTime dt => (DateTimeCellValue.fromDateTime(dt), _timestamp),
          num n when money => (DoubleCellValue(n.toDouble()), _money),
          num n when percent => (
              DoubleCellValue(n.toDouble()),
              NumFormat.standard_10
            ),
          int n => (IntCellValue(n), NumFormat.standard_3),
          num n => (DoubleCellValue(n.toDouble()), NumFormat.standard_4),
          _ => (TextCellValue(value?.toString() ?? ''), NumFormat.standard_0),
        };
        if (value is String) {
          final chars = (widths[x] * .84).floor();
          var count = 0;
          for (final part in value.split('\n')) {
            count += math.max(1, (part.length / chars).ceil());
          }
          lines = math.max(lines, count);
        }
        final right = money || percent || value is num || value is DateTime;
        final style = styles.putIfAbsent(
            (i.isOdd, format, right),
            () => CellStyle(
                  fontSize: 11,
                  fontFamily: 'Calibri',
                  fontColorHex:
                      ExcelColor.fromHexString(money ? '#064E49' : '#19324B'),
                  backgroundColorHex:
                      ExcelColor.fromHexString(i.isOdd ? '#EFF5FA' : '#FFFFFF'),
                  horizontalAlign:
                      right ? HorizontalAlign.Right : HorizontalAlign.Left,
                  verticalAlign: VerticalAlign.Center,
                  textWrapping: TextWrapping.WrapText,
                  numberFormat: format,
                ));
        sheet.updateCell(
            CellIndex.indexByColumnRow(columnIndex: x, rowIndex: i + 1), cell,
            cellStyle: style);
      }
      // Long text uses Excel's own auto height to accommodate proportional fonts.
      if (lines == 1) sheet.setRowHeight(i + 1, 23);
    }
  }

  /// The Dart Excel writer does not expose frozen panes or filters. Add these
  /// to the generated worksheet XML, using its actual last cell for the range.
  static Uint8List _addTableViews(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final file in archive.files
        .where((f) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name))
        .toList()) {
      final doc = XmlDocument.parse(utf8.decode(file.content as List<int>));
      final sheet = doc.rootElement;
      final data = sheet.getElement('sheetData')!;
      final rows = data.findElements('row');
      if (rows.isEmpty) continue;
      final end = rows.last.findElements('c').last.getAttribute('r');
      final range = 'A1:$end';
      sheet.getElement('dimension')?.setAttribute('ref', range);
      final view = sheet.getElement('sheetViews')?.getElement('sheetView');
      if (view != null) {
        view.children.clear();
        view.children.add(XmlElement(XmlName('pane'), [
          XmlAttribute(XmlName('ySplit'), '1'),
          XmlAttribute(XmlName('topLeftCell'), 'A2'),
          XmlAttribute(XmlName('activePane'), 'bottomLeft'),
          XmlAttribute(XmlName('state'), 'frozen'),
        ]));
      }
      if (rows.length > 1) {
        sheet.children.insert(
            sheet.children.indexOf(data) + 1,
            XmlElement(
              XmlName('autoFilter'),
              [XmlAttribute(XmlName('ref'), range)],
            ));
      }
      final xml = utf8.encode(doc.toXmlString());
      archive.addFile(ArchiveFile(file.name, xml.length, xml));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }
}
