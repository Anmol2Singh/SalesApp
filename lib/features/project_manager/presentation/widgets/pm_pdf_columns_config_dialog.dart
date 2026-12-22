import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/services/pm_directory_export.dart';

class PmPdfColumnsConfigDialog extends StatefulWidget {
  final bool isPurchase;
  final PmExportFormat format;
  final bool showConfirmation;

  const PmPdfColumnsConfigDialog({
    super.key,
    this.isPurchase = false,
    this.format = PmExportFormat.pdf,
    this.showConfirmation = true,
  });

  @override
  State<PmPdfColumnsConfigDialog> createState() =>
      _PmPdfColumnsConfigDialogState();
}

class _PmPdfColumnsConfigDialogState extends State<PmPdfColumnsConfigDialog> {
  final Map<String, bool> _selected = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final cols = await widget.format.loadColumns();
    if (mounted) {
      setState(() {
        _selected.addAll(cols);
        _loading = false;
      });
    }
  }

  Future<void> _handleSave() async {
    if (_saving || !_selected.containsValue(true)) return;
    setState(() => _saving = true);
    try {
      await widget.format.saveColumns(_selected);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      if (!widget.showConfirmation) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${widget.format.label} export columns saved.'),
        backgroundColor: const Color(0xFF047857),
      ));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save settings. Please try again.';
        });
      }
    }
  }

  Widget _buildCheckRow(PmDirectoryColumn col) {
    final checked = _selected[col.key] ?? col.defaultEnabled;
    return Semantics(
      checked: checked,
      child: InkWell(
        onTap: _saving
            ? null
            : () => setState(() {
                  _selected[col.key] = !checked;
                  _error = null;
                }),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            children: [
              Icon(checked ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: checked
                      ? const Color(0xFF005CE6)
                      : const Color(0xFF94A3B8),
                  size: 20),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(col.heading(widget.isPurchase),
                      style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A)))),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.settings,
                      size: 20, color: Color(0xFF005CE6)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('${widget.format.label} Export Columns',
                        style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A))),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(LucideIcons.x,
                        size: 18, color: Color(0xFF64748B)),
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _loading
                    ? const Center(
                        child:
                            CircularProgressIndicator(color: Color(0xFF005CE6)))
                    : SingleChildScrollView(
                        primary: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                                'Select the columns to include when exporting the directory and filtered results to ${widget.format.label}.',
                                style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                    height: 1.4)),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: LayoutBuilder(
                                  builder: (context, constraints) {
                                final two = constraints.maxWidth >= 350;
                                return Wrap(
                                  spacing: 12,
                                  children: [
                                    for (final col
                                        in PmDirectoryColumn.pickerOrder)
                                      SizedBox(
                                        width: two
                                            ? (constraints.maxWidth - 12) / 2
                                            : constraints.maxWidth,
                                        child: _buildCheckRow(col),
                                      ),
                                  ],
                                );
                              }),
                            ),
                          ],
                        ),
                      ),
              ),
              if (_error != null ||
                  (!_loading && !_selected.containsValue(true)))
                Text(_error ?? 'Select at least one column.',
                    style: const TextStyle(
                        color: Color(0xFFB91C1C), fontSize: 12)),
              const SizedBox(height: 12),
              // Actions
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 11),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9999)),
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: _saving || !_selected.containsValue(true)
                        ? null
                        : _handleSave,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF005CE6),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 11),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9999)),
                    ),
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Text(
                            'Save Config',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
