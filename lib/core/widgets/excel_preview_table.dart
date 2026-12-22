import 'dart:math' as math;
import 'package:flutter/material.dart';

/// One horizontal viewport keeps the heading and virtualized body aligned.
/// Scrollbars belong to the viewport so they're reachable on the first row.
class ExcelPreviewTable extends StatefulWidget {
  const ExcelPreviewTable({
    super.key,
    required this.headers,
    required this.rows,
    this.numeric = const {},
  });
  final List<String> headers;
  final List<List<String>> rows;
  final Set<int> numeric;

  @override
  State<ExcelPreviewTable> createState() => _ExcelPreviewTableState();
}

class _ExcelPreviewTableState extends State<ExcelPreviewTable> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();
  late List<double> _widths;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(ExcelPreviewTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.headers != widget.headers || oldWidget.rows != widget.rows) {
      _measure();
      if (_horizontal.hasClients) _horizontal.jumpTo(0);
    }
  }

  void _measure() {
    _widths = [
      for (final (x, heading) in widget.headers.indexed)
        widget.rows
            .take(60)
            .fold<double>(heading.length * 8.5 + 34,
                (width, row) => math.max(width, row[x].length * 7.8 + 30))
            .clamp(88, 360)
            .toDouble(),
    ];
  }

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  Widget _row(List<String> values, int index, double scale) {
    final header = index < 0;
    return ColoredBox(
      color: header
          ? const Color(0xFF193853)
          : index.isEven
              ? Colors.white
              : const Color(0xFFEFF5FA),
      child: Row(children: [
        for (final (x, value) in values.indexed)
          SizedBox(
            width: _widths[x] * scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Text(
                value.isEmpty ? '–' : value,
                textAlign: widget.numeric.contains(x) || value.startsWith('₹')
                    ? TextAlign.right
                    : TextAlign.left,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: header ? FontWeight.w700 : FontWeight.w500,
                    color: header ? Colors.white : const Color(0xFF19324B)),
              ),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty || widget.headers.isEmpty) {
      return const Center(child: Text('No matching records to export.'));
    }
    return LayoutBuilder(builder: (context, size) {
      final width = _widths.reduce((a, b) => a + b);
      final scale = math.max(1.0, size.maxWidth / width);
      return ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: _vertical,
          notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
          child: Scrollbar(
            controller: _horizontal,
            notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
            thumbVisibility: true,
            trackVisibility: true,
            interactive: true,
            thickness: 11,
            scrollbarOrientation: ScrollbarOrientation.bottom,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width * scale,
                child: Column(children: [
                  _row(widget.headers, -1, scale),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      controller: _vertical,
                      itemCount: widget.rows.length,
                      itemBuilder: (_, i) => _row(widget.rows[i], i, scale),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}
