import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'pm_directory_columns.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/pm_tokens.dart';
import 'pm_button.dart';
import 'pm_card.dart';

class PmDirectoryTable extends StatefulWidget {
  final List<dynamic> records;
  final bool isPurchase;
  final String companyName;
  final Function(List<String> ids)? onBulkDelete;
  final String sortField;
  final bool sortAscending;
  final ValueChanged<String> onSort;

  const PmDirectoryTable({
    super.key,
    required this.records,
    required this.isPurchase,
    this.companyName = '',
    this.onBulkDelete,
    required this.sortField,
    required this.sortAscending,
    required this.onSort,
  });

  @override
  State<PmDirectoryTable> createState() => _PmDirectoryTableState();
}

class _PmDirectoryTableState extends State<PmDirectoryTable> {
  static const _blue = Color(0xFF005CE6);
  final _horizontal = ScrollController();
  final Set<String> _selectedIds = {};
  final _currencyFormat = NumberFormat('#,##,##0', 'en_IN');
  final _dateFormat = DateFormat('dd-MM-yyyy');
  late Set<PmTableColumn> _visible;
  bool _mobileTable = false;
  int _revision = 0;

  String get _mode => widget.isPurchase ? 'purchase' : 'sales';
  String get _prefsKey => 'pm_directory_visible_columns_v3_$_mode';

  @override
  void initState() {
    super.initState();
    _loadColumns();
  }

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PmDirectoryTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPurchase != widget.isPurchase) {
      _selectedIds.clear();
      _loadColumns();
    } else if (_selectedIds.isNotEmpty && oldWidget.records != widget.records) {
      // A subsequent bulk action must never include hidden search results.
      _selectedIds.retainAll(widget.records.map((r) => r.id as String));
    }
  }

  Future<void> _loadColumns() async {
    final revision = ++_revision;
    _visible = PmTableColumn.defaults(widget.isPurchase);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || revision != _revision) return;
      final current = prefs.getStringList(_prefsKey);
      final saved = current ??
          prefs.getStringList('pm_directory_visible_columns_v2_$_mode');
      if (saved == null || saved.isEmpty) return;
      final selection = PmTableColumn.available(widget.isPurchase)
          .where((c) => saved.contains(c.key))
          .toSet();
      // Earlier versions always displayed these four columns.
      if (current == null) {
        selection.addAll(const {
          PmTableColumn.selection,
          PmTableColumn.id,
          PmTableColumn.name,
          PmTableColumn.action
        });
      }
      if (PmTableColumn.valid(selection) && !setEquals(selection, _visible)) {
        setState(() => _visible = selection);
      }
    } catch (_) {
      // Keep the defaults when storage is unavailable.
    }
  }

  Future<void> _chooseColumns() async {
    final key = _prefsKey;
    final chosen = await showDialog<Set<PmTableColumn>>(
      context: context,
      builder: (_) => PmDirectoryColumnsDialog(
          purchase: widget.isPurchase, visible: _visible),
    );
    if (!mounted || chosen == null || key != _prefsKey) return;
    if (setEquals(chosen, _visible) && _mobileTable) return;
    final changed = !setEquals(chosen, _visible);
    setState(() {
      _mobileTable = true;
      _visible = chosen;
      if (!chosen.contains(PmTableColumn.selection)) _selectedIds.clear();
    });
    if (!changed) return;
    final revision = ++_revision;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && revision != _revision) return;
      if (!await prefs.setStringList(key, chosen.map((c) => c.key).toList())) {
        throw StateError('Storage unavailable');
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Columns changed for this view. Could not save preferences.')));
      }
    }
  }

  Widget _toolbar(bool compact) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          if (_selectedIds.isNotEmpty) ...[
            Text('${_selectedIds.length} selected',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: context.pm.destructive)),
            PmButton(
              variant: PmButtonVariant.destructive,
              size: PmButtonSize.sm,
              onPressed: () {
                widget.onBulkDelete?.call(_selectedIds.toList());
                setState(_selectedIds.clear);
              },
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(LucideIcons.trash2, size: 14),
                SizedBox(width: 6),
                Text('Delete Selected'),
              ]),
            ),
          ],
          if (compact)
            TextButton.icon(
              onPressed: () => setState(() {
                _mobileTable = !_mobileTable;
                _selectedIds.clear();
              }),
              icon: Icon(
                  _mobileTable
                      ? Icons.view_agenda_outlined
                      : Icons.table_chart_outlined,
                  size: 16),
              label: Text(_mobileTable ? 'Cards' : 'Table'),
            ),
          OutlinedButton.icon(
            onPressed: _chooseColumns,
            icon: const Icon(LucideIcons.slidersHorizontal, size: 15),
            label: const Text('Columns'),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF475569),
              side: const BorderSide(color: Color(0xFFCBD5E1)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 34),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth <= 800;
      final cards = compact && !_mobileTable;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PmCard(
          padding: EdgeInsets.zero,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _toolbar(compact),
            if (widget.records.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 52, horizontal: 16),
                child: Center(
                    child: Column(children: [
                  Icon(LucideIcons.inbox, size: 42, color: Color(0xFF94A3B8)),
                  SizedBox(height: 10),
                  Text('No records match your criteria.'),
                ])),
              )
            else if (!cards)
              LayoutBuilder(builder: (_, box) => _table(box.maxWidth)),
          ]),
        ),
        if (cards && widget.records.isNotEmpty) ...[
          const SizedBox(height: 10),
          _buildMobileCards(context.pm, widget.records),
        ],
      ]);
    });
  }

  Widget _table(double viewport) {
    final fields = PmTableColumn.values.where(_visible.contains).toList();
    final scale =
        math.max(1.0, MediaQuery.textScalerOf(context).scale(12) / 12);
    final minWidth =
        fields.fold<double>(0, (total, c) => total + c.width * scale);
    final extra = math.max(0.0, viewport - minWidth) / fields.length;
    final overflow = minWidth > viewport;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: RawScrollbar(
        key: const ValueKey('directory-horizontal-bar'),
        controller: _horizontal,
        scrollbarOrientation: ScrollbarOrientation.top,
        thumbVisibility: overflow,
        trackVisibility: overflow,
        thumbColor: const Color(0xFF8498B5),
        trackColor: const Color(0xFFEBF0F7),
        trackBorderColor: Colors.transparent,
        radius: const Radius.circular(8),
        thickness: 11,
        mainAxisMargin: 10,
        crossAxisMargin: 2,
        interactive: true,
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.only(top: overflow ? 16 : 0),
          child: DataTable(
            showCheckboxColumn: false,
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
            headingRowHeight: 44 * scale,
            dataRowMinHeight: 48 * scale,
            dataRowMaxHeight: 52 * scale,
            horizontalMargin: 10,
            columnSpacing: 16,
            dataRowColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? const Color(0xFFEFF6FF)
                    : Colors.white),
            columns: [
              for (final field in fields)
                DataColumn(
                  columnWidth: FixedColumnWidth(field.width * scale + extra),
                  numeric: field.amount,
                  label: Flexible(
                    child: FittedBox(
                        fit: BoxFit.scaleDown, child: _heading(field)),
                  ),
                ),
            ],
            rows: [
              for (final (index, record) in widget.records.indexed)
                _row(record, index, fields),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(PmTableColumn field) {
    if (field == PmTableColumn.selection) {
      final all = _selectedIds.length == widget.records.length;
      return _checkbox(
          all,
          'Select all rows',
          () => setState(() {
                _selectedIds.clear();
                if (!all) {
                  _selectedIds
                      .addAll(widget.records.map((r) => r.id as String));
                }
              }));
    }
    final title = field.title(widget.isPurchase).toUpperCase();
    if (field.sortable) {
      return _SortHeader(
          title: title,
          isActive: widget.sortField == field.key,
          isAsc: widget.sortAscending,
          onTap: () => widget.onSort(field.key));
    }
    return Text(title,
        style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            color: Color(0xFF475569)));
  }

  Widget _checkbox(bool selected, String label, VoidCallback onChanged) {
    return Checkbox(
      value: selected,
      semanticLabel: label,
      activeColor: _blue,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      side: const BorderSide(color: Color(0xFF94A3B8), width: 1.5),
      onChanged: (_) => onChanged(),
    );
  }

  DataRow _row(dynamic rec, int index, List<PmTableColumn> fields) {
    final id = rec.id as String;
    final selected = _selectedIds.contains(id);
    void openLedger() {
      context
          .push('/pm/projects/$id${widget.isPurchase ? "?mode=purchase" : ""}');
    }

    return DataRow(
      key: ValueKey(id),
      selected: selected,
      cells: [
        for (final field in fields)
          if (field == PmTableColumn.selection)
            DataCell(_checkbox(
                selected,
                'Select ${rec.siteName}',
                () => setState(() {
                      if (!_selectedIds.add(id)) _selectedIds.remove(id);
                    })))
          else
            DataCell(_value(field, rec, index), onTap: openLedger),
      ],
    );
  }

  Widget _value(PmTableColumn field, dynamic rec, int index) {
    const muted = Color(0xFF475569);
    const ink = Color(0xFF0F172A);
    const green = Color(0xFF168344);
    Widget text(Object? value,
        {bool strong = false, Color? color, int lines = 1}) {
      final label = value?.toString().trim() ?? '';
      return Text(label.isEmpty ? '–' : label,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: strong ? 12 : 11.5,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
              color: color ?? (strong ? ink : muted)));
    }

    String money(num value) => '₹${_currencyFormat.format(value)}';
    String date(DateTime? value) =>
        value == null ? '–' : _dateFormat.format(value.toLocal());

    switch (field) {
      case PmTableColumn.selection:
        throw StateError('Row selection is handled separately');
      case PmTableColumn.serial:
        return text(index + 1);
      case PmTableColumn.id:
        return text(rec.idNo, strong: true);
      case PmTableColumn.name:
        return text(rec.siteName.toString().toUpperCase(), strong: true);
      case PmTableColumn.party:
        return text(rec.partyPrintName);
      case PmTableColumn.firm:
        return text(widget.isPurchase &&
                (rec.firmName?.toString().trim().isNotEmpty ?? false)
            ? rec.firmName
            : widget.companyName);
      case PmTableColumn.phone:
        return text(rec.mobileNumber);
      case PmTableColumn.address:
        return text(rec.address, lines: 2);
      case PmTableColumn.gst:
        return text(rec.gstNo);
      case PmTableColumn.salesperson:
        return text(rec.salesMan);
      case PmTableColumn.order:
        return text(money(rec.orderValue), strong: true);
      case PmTableColumn.extra:
        return text(rec.extraWorkValue == 0 ? '–' : money(rec.extraWorkValue));
      case PmTableColumn.payment:
        return Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(6)),
          child: text(money(rec.paymentReceived), strong: true, color: green),
        );
      case PmTableColumn.balance:
        return text(money(rec.balance), strong: true, color: green);
      case PmTableColumn.type:
        final type = rec.orderType.toString().toUpperCase();
        final solar = type.contains('SWH') || type.contains('SOLAR');
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
              color: solar ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                  color: solar
                      ? const Color(0xFFBAE6FD)
                      : const Color(0xFFE2E8F0))),
          child: Text(type,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: solar ? const Color(0xFF0284C7) : muted)),
        );
      case PmTableColumn.reminder:
        if (rec.reminderDate == null) return text(null);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFBFDBFE))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(LucideIcons.calendar, size: 11, color: _blue),
            const SizedBox(width: 4),
            Flexible(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: text(_dateFormat.format(rec.reminderDate),
                        color: _blue))),
          ]),
        );
      case PmTableColumn.created:
        return text(date(rec.createdAt));
      case PmTableColumn.updated:
        return text(date(rec.updatedAt));
      case PmTableColumn.lastCall:
        return text(rec.lastCallRemark, lines: 2);
      case PmTableColumn.workRemark:
        return text(rec.workRemark, lines: 2);
      case PmTableColumn.hpType:
        return text(rec.hpType);
      case PmTableColumn.hpQty:
        return text(rec.hpQty);
      case PmTableColumn.tankType:
        return text(rec.tankType);
      case PmTableColumn.tankQty:
        return text(rec.tankQty);
      case PmTableColumn.tankCapacity:
        return text(rec.gl);
      case PmTableColumn.salesM:
        return text(money(rec.salesMValue));
      case PmTableColumn.outward:
        return text(money(rec.mOutwardValue));
      case PmTableColumn.mBalance:
        return text(money(rec.mBalance));
      case PmTableColumn.action:
        return const FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(LucideIcons.externalLink, size: 13, color: _blue),
              SizedBox(width: 4),
              Text('Ledger',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800, color: _blue)),
            ]));
    }
  }

  Widget _buildMobileCards(PmTokens pm, List<dynamic> sorted) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: sorted.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (ctx, i) {
        final rec = sorted[i];
        final orderVal = (rec.orderValue as num).toDouble();
        final paidVal = (rec.paymentReceived as num).toDouble();
        final bal = (rec.balance as num).toDouble();
        final percentCollected =
            orderVal > 0 ? (paidVal / orderVal).clamp(0.0, 1.0) : 0.0;
        final percentInt = (percentCollected * 100).round();

        final hasPhone = rec.mobileNumber != null &&
            rec.mobileNumber!.toString().trim().isNotEmpty;
        final hasAddress =
            rec.address != null && rec.address!.toString().trim().isNotEmpty;

        return Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                context.push(
                    '/pm/projects/${rec.id}${widget.isPurchase ? "?mode=purchase" : ""}');
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Bar: #ID + Product Badge + Arrow
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: const Color(0xFFCBD5E1), width: 0.8),
                              ),
                              child: Text(
                                '#${rec.idNo}',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(9999),
                                border: Border.all(
                                    color: const Color(0xFFBFDBFE), width: 0.8),
                              ),
                              child: Text(
                                rec.orderType.toString().isNotEmpty
                                    ? rec.orderType.toString()
                                    : 'Project',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: const Center(
                            child: Icon(
                              LucideIcons.arrowUpRight,
                              size: 16,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Site / Project Name
                    Text(
                      rec.siteName,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.3,
                      ),
                    ),

                    if (rec.partyPrintName != null &&
                        rec.partyPrintName!.toString().trim().isNotEmpty &&
                        rec.partyPrintName != rec.siteName) ...[
                      const SizedBox(height: 2),
                      Text(
                        rec.partyPrintName!,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],

                    if (hasPhone || hasAddress) const SizedBox(height: 8),

                    // Contact & Location Rows
                    if (hasPhone)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.phone,
                                size: 13, color: Color(0xFF2563EB)),
                            const SizedBox(width: 6),
                            Text(
                              rec.mobileNumber!,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                          ],
                        ),
                      ),

                    if (hasAddress)
                      Row(
                        children: [
                          const Icon(LucideIcons.mapPin,
                              size: 13, color: Color(0xFF94A3B8)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              rec.address!,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),

                    const SizedBox(height: 12),

                    // Progress Bar for Payment Collection
                    if (orderVal > 0) ...[
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 6,
                        children: [
                          Text(
                            'Collection Progress',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          Text(
                            '$percentInt% collected',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: percentInt >= 100
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: percentCollected,
                          minHeight: 5,
                          backgroundColor: const Color(0xFFE2E8F0),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            percentInt >= 100
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF2563EB),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Financial Stats Box (3 Columns)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _MobileStatCol(
                              title: widget.isPurchase
                                  ? 'QUOTATION'
                                  : 'ORDER VALUE',
                              value: '₹${_currencyFormat.format(orderVal)}',
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          Container(
                              width: 1,
                              height: 28,
                              color: const Color(0xFFE2E8F0)),
                          Expanded(
                            child: _MobileStatCol(
                              title: widget.isPurchase ? 'PAID' : 'RECEIVED',
                              value: '₹${_currencyFormat.format(paidVal)}',
                              color: const Color(0xFF16A34A),
                            ),
                          ),
                          Container(
                              width: 1,
                              height: 28,
                              color: const Color(0xFFE2E8F0)),
                          Expanded(
                            child: _MobileStatCol(
                              title: 'BALANCE',
                              value: '₹${_currencyFormat.format(bal)}',
                              color: bal > 0
                                  ? const Color(0xFFEA580C)
                                  : (bal < 0
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFF16A34A)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SortHeader extends StatelessWidget {
  final String title;
  final bool isActive;
  final bool isAsc;
  final VoidCallback onTap;

  const _SortHeader({
    required this.title,
    required this.isActive,
    required this.isAsc,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
          const SizedBox(width: 4),
          Icon(
            isActive
                ? (isAsc ? LucideIcons.chevronUp : LucideIcons.chevronDown)
                : LucideIcons.chevronsUpDown,
            size: 13,
          ),
        ],
      ),
    );
  }
}

class _MobileStatCol extends StatelessWidget {
  final String title;
  final String value;
  final Color? color;

  const _MobileStatCol({required this.title, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF64748B),
            letterSpacing: 0.4,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color ?? const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }
}
