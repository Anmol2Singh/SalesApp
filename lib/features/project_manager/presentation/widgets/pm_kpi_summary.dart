import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'pm_stat_card.dart';

enum PmKpiPeriod {
  today('Today'),
  week('This Week'),
  month('This Month'),
  year('This Year'),
  lifetime('Lifetime'),
  custom('Custom range');

  const PmKpiPeriod(this.label);
  final String label;

  /// Calendar days in the user's local time, including both endpoints.
  DateTimeRange? rangeAt(DateTime now, {DateTimeRange? customRange}) {
    final today = DateUtils.dateOnly(now);
    final y = today.year;
    final m = today.month;
    final monday = today.day - today.weekday + 1;
    return switch (this) {
      PmKpiPeriod.today => DateTimeRange(start: today, end: today),
      week => DateTimeRange(
          start: DateTime(y, m, monday), end: DateTime(y, m, monday + 6)),
      month => DateTimeRange(start: DateTime(y, m), end: DateTime(y, m + 1, 0)),
      year => DateTimeRange(start: DateTime(y), end: DateTime(y, 12, 31)),
      lifetime => null,
      custom => customRange,
    };
  }
}

/// Keep the period and all derived totals local. Changing a chip never filters
/// or rebuilds the underlying directory, payments, or either export.
class PmKpiSummary extends StatefulWidget {
  const PmKpiSummary(
      {super.key, required this.records, required this.isPurchase});
  final List<dynamic> records;
  final bool isPurchase;

  @override
  State<PmKpiSummary> createState() => _PmKpiSummaryState();
}

class _PmKpiSummaryState extends State<PmKpiSummary> {
  final _currencyFormat = NumberFormat('#,##,##0', 'en_IN');
  final _shortDate = DateFormat('d MMM yyyy');
  PmKpiPeriod _period = PmKpiPeriod.lifetime;
  DateTimeRange? _custom;

  Future<void> _select(PmKpiPeriod next) async {
    if (next == PmKpiPeriod.custom) {
      final now = DateTime.now();
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 5, 12, 31),
        initialDateRange: _custom ??
            DateTimeRange(start: DateTime(now.year, now.month), end: now),
        helpText: 'Select KPI date range',
        saveText: 'Apply',
      );
      if (!mounted || range == null) return;
      _custom = range;
    }
    if (mounted) setState(() => _period = next);
  }

  @override
  Widget build(BuildContext context) {
    final isPurchase = widget.isPurchase;
    final range = _period.rangeAt(DateTime.now(), customRange: _custom);
    final until = range == null ? null : DateUtils.addDaysToDate(range.end, 1);
    var count = 0;
    var totalOrder = 0.0;
    var totalPaid = 0.0;
    var totalBalance = 0.0;
    for (final r in widget.records) {
      if (range != null) {
        final created = r.createdAt as DateTime;
        if (created.isBefore(range.start) || !created.isBefore(until!)) {
          continue;
        }
      }
      count++;
      totalOrder += (r.orderValue as num).toDouble();
      totalPaid += (r.paymentReceived as num).toDouble();
      totalBalance += (r.balance as num).toDouble();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;
            final cards = [
              PmStatCard(
                title: isPurchase ? 'Active Vendors' : 'Active Projects',
                value: count.toString(),
                description: isPurchase
                    ? 'Total vendors managed'
                    : 'Total projects managed',
                icon: const Icon(LucideIcons.briefcase),
                iconBgColor: const Color(0xFFEFF6FF),
                iconColor: const Color(0xFF2563EB),
              ),
              PmStatCard(
                title: isPurchase ? 'Quotation Value' : 'Total Order Value',
                value: '₹${_currencyFormat.format(totalOrder)}',
                description: 'Combined contract values',
                icon: const Icon(LucideIcons.indianRupee),
                iconBgColor: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF059669),
              ),
              PmStatCard(
                title: isPurchase ? 'Payment Paid' : 'Payment Received',
                value: '₹${_currencyFormat.format(totalPaid)}',
                description: isPurchase
                    ? 'Total payments made'
                    : 'Total funds collected',
                icon: const Icon(LucideIcons.wallet),
                iconBgColor: const Color(0xFFF5F3FF),
                iconColor: const Color(0xFF7C3AED),
              ),
              PmStatCard(
                title: 'Outstanding Balance',
                value: '₹${_currencyFormat.format(totalBalance)}',
                description: isPurchase
                    ? 'Pending payment balance'
                    : 'Remaining to be collected',
                icon: const Icon(LucideIcons.trendingDown),
                iconBgColor: const Color(0xFFFFF1F2),
                iconColor: const Color(0xFFE11D48),
              ),
            ];

            if (isWide) {
              return Row(
                children: cards
                    .map((c) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: c,
                          ),
                        ))
                    .toList(),
              );
            }

            final halfWidth = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: cards
                  .map((c) => SizedBox(
                        width: halfWidth,
                        child: c,
                      ))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tooltip(
                message: isPurchase
                    ? 'KPI cards by vendor creation date'
                    : 'KPI cards by project creation date',
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(LucideIcons.calendarDays,
                      size: 15, color: Color(0xFF64748B)),
                  SizedBox(width: 6),
                  Text('KPI period',
                      style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w700)),
                  SizedBox(width: 4),
                ]),
              ),
              for (final period in PmKpiPeriod.values) _chip(period),
              if (_period == PmKpiPeriod.custom && range != null)
                Text(
                    '${_shortDate.format(range.start)} – ${_shortDate.format(range.end)}',
                    style: const TextStyle(
                        color: Color(0xFF005CE6),
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chip(PmKpiPeriod period) {
    final selected = period == _period;
    const blue = Color(0xFF005CE6);
    final foreground = selected ? Colors.white : const Color(0xFF334155);
    return ChoiceChip(
      selected: selected,
      onSelected: (_) => _select(period),
      label: Text(period.label),
      avatar: period == PmKpiPeriod.custom
          ? Icon(LucideIcons.calendarRange, size: 15, color: foreground)
          : null,
      showCheckmark: false,
      backgroundColor: Colors.white,
      selectedColor: blue,
      labelStyle: TextStyle(
          fontSize: 12, color: foreground, fontWeight: FontWeight.w600),
      shape: const StadiumBorder(),
      side: BorderSide(color: selected ? blue : const Color(0xFFCBD5E1)),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
