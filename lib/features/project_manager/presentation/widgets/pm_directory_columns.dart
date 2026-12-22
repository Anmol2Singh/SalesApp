import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// One ordered list drives the picker, table headings and data cells.
/// The keys of existing options are also used to read earlier preferences.
enum PmTableColumn {
  selection('select', 'Select rows', 56),
  serial('s_no', 'S No.', 72, initial: false),
  id('id_no', 'ID', 92, purchaseLabel: 'Vendor ID', sortable: true),
  type('type', 'Type', 128),
  name('site_name', 'Customer / Site Name', 230,
      purchaseLabel: 'Vendor Name', sortable: true),
  party('party_name', 'Party Print Name', 172),
  firm('firm_name', 'Firm Name', 166, initial: false),
  phone('mobile', 'Mobile No.', 140),
  address('address', 'Address', 190),
  gst('gst_no', 'GST Number', 160, initial: false, salesOnly: true),
  salesperson('salesman', 'Sales Man', 156, initial: false, salesOnly: true),
  order('order_value', 'Order Value', 144,
      purchaseLabel: 'Quotation Value', sortable: true, amount: true),
  extra('extra_work', 'Extra Work', 116, salesOnly: true, amount: true),
  payment('payment_recd', 'Payment Received', 148,
      purchaseLabel: 'Payment Paid', amount: true),
  balance('balance', 'Balance', 126, sortable: true, amount: true),
  reminder('reminder_date', 'Reminder Date', 142),
  created('created_at', 'Created Date', 132, initial: false),
  updated('updated_at', 'Last Updated', 132, initial: false),
  lastCall('last_call_remark', 'Last Call Remark', 190, initial: false),
  workRemark('work_remark', 'Work Remark', 190,
      initial: false, salesOnly: true),
  hpType('hp_type', 'Heat Pump Type', 150, initial: false, salesOnly: true),
  hpQty('hp_qty', 'Heat Pump Qty', 132, initial: false, salesOnly: true),
  tankType('tank_type', 'Tank Type', 150, initial: false, salesOnly: true),
  tankQty('tank_qty', 'Tank Qty', 100, initial: false, salesOnly: true),
  tankCapacity('gl', 'Tank Capacity', 128, initial: false, salesOnly: true),
  salesM('sales_m_value', 'Sales M', 120,
      initial: false, salesOnly: true, amount: true),
  outward('m_outward', 'M Outward', 120,
      initial: false, salesOnly: true, amount: true),
  mBalance('m_balance', 'M Balance', 120,
      initial: false, salesOnly: true, amount: true),
  action('action', 'Action', 106);

  const PmTableColumn(
    this.key,
    this.label,
    this.width, {
    this.purchaseLabel,
    this.initial = true,
    this.salesOnly = false,
    this.sortable = false,
    this.amount = false,
  });
  final String key;
  final String label;
  final double width;
  final String? purchaseLabel;
  final bool initial;
  final bool salesOnly;
  final bool sortable;
  final bool amount;

  String title(bool purchase) => purchase ? purchaseLabel ?? label : label;
  static List<PmTableColumn> available(bool purchase) =>
      values.where((c) => !purchase || !c.salesOnly).toList();
  static Set<PmTableColumn> defaults(bool purchase) =>
      available(purchase).where((c) => c.initial).toSet();
  static bool valid(Set<PmTableColumn> selected) =>
      selected.any((c) => c != selection && c != action && c != serial);
}

class PmDirectoryColumnsDialog extends StatefulWidget {
  const PmDirectoryColumnsDialog({
    super.key,
    required this.purchase,
    required this.visible,
  });
  final bool purchase;
  final Set<PmTableColumn> visible;

  @override
  State<PmDirectoryColumnsDialog> createState() =>
      _PmDirectoryColumnsDialogState();
}

class _PmDirectoryColumnsDialogState extends State<PmDirectoryColumnsDialog> {
  late final _options = PmTableColumn.available(widget.purchase);
  late final _draft = {...widget.visible};
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reset() {
    _search.clear();
    setState(() {
      _draft
        ..clear()
        ..addAll(PmTableColumn.defaults(widget.purchase));
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final matches = _options
        .where((field) =>
            field.title(widget.purchase).toLowerCase().contains(query))
        .toList();
    final valid = PmTableColumn.valid(_draft);
    const blue = Color(0xFF005CE6);
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740, maxHeight: 670),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Icon(LucideIcons.slidersHorizontal,
                    size: 18, color: blue),
                const SizedBox(width: 10),
                const Expanded(
                    child: Text('Choose columns',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A)))),
                IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(LucideIcons.x, size: 18)),
              ]),
              const SizedBox(height: 6),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(LucideIcons.search, size: 17),
                  hintText: 'Search columns',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(_search.clear),
                          icon: const Icon(LucideIcons.x, size: 16),
                        ),
                ),
              ),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: matches.isEmpty
                        ? null
                        : () => setState(() => _draft.addAll(matches)),
                    child:
                        Text(query.isEmpty ? 'Select all' : 'Select matches'),
                  ),
                  TextButton(
                    onPressed: matches.isEmpty
                        ? null
                        : () => setState(() => _draft.removeAll(matches)),
                    child: const Text('Clear'),
                  ),
                  TextButton(onPressed: _reset, child: const Text('Reset')),
                ],
              ),
              Flexible(
                child: Material(
                  color: const Color(0xFFF8FAFC),
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: matches.isEmpty
                      ? const Center(child: Text('No matching columns'))
                      : LayoutBuilder(builder: (context, constraints) {
                          final width = constraints.maxWidth - 20;
                          final count = (width /
                                  (208 *
                                      MediaQuery.textScalerOf(context)
                                          .scale(1)))
                              .floor()
                              .clamp(1, 3);
                          return SingleChildScrollView(
                            primary: false,
                            padding: const EdgeInsets.all(8),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            child: Wrap(children: [
                              for (final field in matches)
                                SizedBox(
                                  width: width / count,
                                  child: CheckboxListTile(
                                    key: ValueKey(field.key),
                                    value: _draft.contains(field),
                                    activeColor: blue,
                                    onChanged: (on) => setState(() {
                                      if (on == true) {
                                        _draft.add(field);
                                      } else {
                                        _draft.remove(field);
                                      }
                                    }),
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    title: Text(field.title(widget.purchase),
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF1E293B))),
                                  ),
                                ),
                            ]),
                          );
                        }),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                      valid
                          ? '${_draft.length} of ${_options.length} selected'
                          : 'Select a data column',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: valid
                              ? const Color(0xFF475569)
                              : const Color(0xFFB91C1C))),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    const SizedBox(width: 6),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: blue),
                      onPressed:
                          valid ? () => Navigator.pop(context, _draft) : null,
                      child: const Text('Apply'),
                    ),
                  ]),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
