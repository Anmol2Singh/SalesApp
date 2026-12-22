import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Order here is the report order. The picker groups related options differently.
enum PmDirectoryColumn {
  serial('s_no', 'S No.', 9),
  id('id', 'ID', 14),
  name('customer_name', 'Customer Name', 34, purchaseLabel: 'Vendor Name'),
  party('party_print', 'Party Print', 32),
  type('type', 'Type', 22),
  firm('firm_name', 'Firm Name', 30),
  mobile('mobile', 'Mobile No.', 23),
  city('city', 'City', 40),
  salesperson('sales_man', 'Sales Man', 24),
  order('order_val', 'Order Val', 18, purchaseLabel: 'Quotation'),
  extra('extra_wrk', 'Extra Wrk', 18),
  received('received', 'Received', 18, purchaseLabel: 'Paid'),
  balance('balance', 'Balance', 18),
  reminder('reminder_date', 'Reminder Date', 19, defaultEnabled: false);

  const PmDirectoryColumn(this.key, this.label, this.width,
      {this.purchaseLabel, this.defaultEnabled = true});
  final String key;
  final String label;
  final double width;
  final String? purchaseLabel;
  final bool defaultEnabled;

  static const pickerOrder = [
    serial,
    name,
    mobile,
    id,
    type,
    firm,
    party,
    salesperson,
    city,
    order,
    extra,
    received,
    balance,
    reminder,
  ];

  String heading(bool isPurchase) =>
      isPurchase ? purchaseLabel ?? label : label;

  bool get isAmount =>
      this == order || this == extra || this == received || this == balance;

  static List<PmDirectoryColumn> selected(Map<String, bool> settings) {
    final enabled =
        values.where((c) => settings[c.key] ?? c.defaultEnabled).toList();
    // Keep the original PDF fallback for older empty configurations.
    return enabled.isEmpty ? [id, name, type, balance] : enabled;
  }

  // Both PmProject and PmPurchase expose the same directory getters.
  Object value(dynamic record, int index, bool isPurchase, String companyName) {
    String text(String? value, [String fallback = '-']) =>
        value == null || value.trim().isEmpty ? fallback : value.trim();
    return switch (this) {
      serial => index + 1,
      id => record.idNo.toString(),
      name => record.siteName,
      party => text(record.partyPrintName),
      type => record.orderType,
      firm => isPurchase
          ? text(record.firmName, companyName)
          : text(companyName, record.firmName),
      mobile => text(record.mobileNumber),
      city => text(record.address),
      salesperson => text(record.salesMan),
      order => record.orderValue,
      extra => isPurchase ? '-' : record.extraWorkValue,
      received => record.paymentReceived,
      balance => record.balance,
      reminder => record.reminderDate ?? '-',
    };
  }

  static final _date = DateFormat('dd-MM-yyyy');
  static final _amount = NumberFormat('#,##,##0', 'en_IN');

  String display(Object value) {
    if (value is DateTime) return _date.format(value);
    if (isAmount && value is num) {
      return _amount.format(value);
    }
    return value.toString();
  }
}

enum PmExportFormat {
  pdf('PDF', 'pm_pdf_export_columns'),
  excel('Excel', 'pm_excel_export_columns');

  const PmExportFormat(this.label, this.preferenceKey);
  final String label;
  final String preferenceKey;

  Future<Map<String, bool>> loadColumns() async {
    List<String>? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = prefs.getStringList(preferenceKey);
      // Excel follows PDF until a separate Excel configuration is saved.
      if (this == excel) saved ??= prefs.getStringList(pdf.preferenceKey);
    } catch (_) {
      // Use the original defaults if local storage is unavailable.
    }
    return {
      for (final c in PmDirectoryColumn.values)
        c.key: saved?.contains(c.key) ?? c.defaultEnabled,
    };
  }

  Future<void> saveColumns(Map<String, bool> settings) async {
    final keys = [
      for (final c in PmDirectoryColumn.values)
        if (settings[c.key] == true) c.key,
    ];
    if (keys.isEmpty) throw ArgumentError('Select at least one column.');
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(preferenceKey, keys)) {
      throw StateError('Could not save export settings.');
    }
  }
}
