import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/pm_tokens.dart';
import '../../providers/pm_providers.dart';
import '../../data/models/pm_checklist_item.dart';
import '../widgets/pm_button.dart';
import '../widgets/pm_card.dart';
import '../widgets/pm_badge.dart';
import '../../../admin/providers/inventory_provider.dart';
import '../../../../core/models/supplementary_item.dart';
import '../../../../core/models/inventory_item.dart';

class PmSwhChecklistTab extends ConsumerStatefulWidget {
  final String projectId;
  final VoidCallback onRefresh;

  const PmSwhChecklistTab({
    super.key,
    required this.projectId,
    required this.onRefresh,
  });

  @override
  ConsumerState<PmSwhChecklistTab> createState() => _PmSwhChecklistTabState();
}

class _PmSwhChecklistTabState extends ConsumerState<PmSwhChecklistTab> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final itemsAsync = ref.watch(pmChecklistItemsProvider(widget.projectId));

    return itemsAsync.when(
      loading: () => const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())),
      error: (err, _) => Center(child: Text('Error: $err', style: TextStyle(color: pm.destructive))),
      data: (items) {
        final filteredItems = items.where((it) {
          if (_searchQuery.trim().isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          return it.itemName.toLowerCase().contains(q) ||
              (it.remark != null && it.remark!.toLowerCase().contains(q));
        }).toList();

        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SWH & Heat Pump Technical Checklist',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: pm.foreground),
                      ),
                      const SizedBox(height: 4),
                      PmBadge(
                          label: '${filteredItems.length} Items',
                          variant: PmBadgeVariant.secondary),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PmButton(
                  size: PmButtonSize.sm,
                  onPressed: () => _showAddEditModal(context, ref),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.plus, size: 14),
                      SizedBox(width: 6),
                      Text('Add Item'),
                    ],
                  ),
                ),
              ],
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  style: TextStyle(fontSize: 13, color: pm.foreground),
                  decoration: InputDecoration(
                    hintText: 'Search checklist...',
                    hintStyle:
                        TextStyle(fontSize: 13, color: pm.mutedForeground),
                    prefixIcon: Icon(LucideIcons.search,
                        size: 14, color: pm.mutedForeground),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(LucideIcons.x,
                                size: 14, color: pm.mutedForeground),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 0),
                    isDense: true,
                    filled: true,
                    fillColor: pm.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(pm.radiusMd),
                      borderSide: BorderSide(color: pm.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(pm.radiusMd),
                      borderSide: BorderSide(color: pm.border),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (items.isEmpty)
              PmCard(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      Icon(LucideIcons.listCheck, size: 40, color: pm.mutedForeground.withOpacity(0.5)),
                      const SizedBox(height: 10),
                      Text('No checklist items added for this installation yet.', style: TextStyle(color: pm.mutedForeground)),
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () => _showAddEditModal(context, ref),
                        borderRadius: BorderRadius.circular(9999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF005CE6),
                            borderRadius: BorderRadius.circular(9999),
                          ),
                          child: const Text(
                            '+ Add Checklist Item',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              PmCard(
                padding: EdgeInsets.zero,
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    const labels = [
                      'SR',
                      'ITEM NAME',
                      'REQ QTY',
                      'CUSTOMER SCOPE',
                      'OUR SCOPE',
                      'DISPATCH QTY',
                      'DISPATCHED',
                      'INSTALLED QTY',
                      'INSTALLED',
                      'BALANCE QTY',
                      'REMARK',
                      'ACTIONS',
                    ];
                    final compact =
                        bounds.maxWidth <
                        1000 * MediaQuery.textScalerOf(context).scale(12) / 12;
                    Widget status(bool checked) => Icon(
                      checked ? Icons.check_box : Icons.check_box_outline_blank,
                      size: 20,
                      color: checked ? pm.primary : pm.mutedForeground,
                      semanticLabel: checked ? 'Yes' : 'No',
                    );
                    Widget heading(int i) => Text(
                      labels[i],
                      textAlign: compact || i == 1 || i == 10
                          ? TextAlign.start
                          : TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: pm.mutedForeground,
                      ),
                    );
                    final rows = <List<Widget>>[];
                    for (final (index, item) in filteredItems.indexed) {
                      final balQty = item.reqQty - item.dispatchQty;
                      rows.add([
                        Text(
                          '#${index + 1}',
                          style: TextStyle(fontSize: 11, color: pm.mutedForeground),
                        ),
                        Text(
                          item.itemName,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${item.reqQty}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        status(item.customerScope),
                        status(item.ourScope),
                        Text('${item.dispatchQty}', style: const TextStyle(fontSize: 12)),
                        status(item.dispatchYesNo),
                        Text('${item.installedQty}', style: const TextStyle(fontSize: 12)),
                        status(item.installationYesNo),
                        Text(
                          '$balQty',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: balQty > 0 ? pm.warning : pm.success,
                          ),
                        ),
                        Text(
                          item.remark ?? '-',
                          style: TextStyle(fontSize: 12, color: pm.mutedForeground),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(LucideIcons.pencil, size: 14),
                              tooltip: 'Edit Item',
                              onPressed: () => _showAddEditModal(context, ref, item),
                            ),
                            IconButton(
                              icon: Icon(LucideIcons.trash2, size: 14, color: pm.destructive),
                              tooltip: 'Delete Item',
                              onPressed: () async {
                                await ref
                                    .read(pmLedgerRepositoryProvider)
                                    .deleteChecklistItem(item.id);
                                ref.invalidate(pmChecklistItemsProvider(widget.projectId));
                                widget.onRefresh();
                              },
                            ),
                          ],
                        ),
                      ]);
                    }
                    if (compact) {
                      return Column(
                        children: [
                          for (final row in rows)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                border: Border(bottom: BorderSide(color: pm.border)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      row[0],
                                      const SizedBox(width: 8),
                                      Expanded(child: row[1]),
                                      row.last,
                                    ],
                                  ),
                                  Wrap(
                                    runSpacing: 10,
                                    children: [
                                      for (int i = 2; i <= 9; i++)
                                        SizedBox(
                                          width:
                                              (bounds.maxWidth - 24) /
                                              (bounds.maxWidth >= 560 ? 4 : 2),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [heading(i), row[i]],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  heading(10),
                                  row[10],
                                ],
                              ),
                            ),
                        ],
                      );
                    }
                    TableRow line(List<Widget> cells, {bool header = false}) => TableRow(
                      decoration: BoxDecoration(
                        color: header ? pm.secondary.withOpacity(0.6) : null,
                        border: Border(bottom: BorderSide(color: pm.border)),
                      ),
                      children: [
                        for (int i = 0; i < cells.length; i++)
                          Container(
                            alignment: i == 1 || i == 10
                                ? Alignment.centerLeft
                                : Alignment.center,
                            padding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: header
                                  ? 10
                                  : i == 11
                                  ? 0
                                  : 6,
                            ),
                            child: cells[i],
                          ),
                      ],
                    );
                    return Table(
                      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                      columnWidths: const {
                        0: FixedColumnWidth(44),
                        1: FlexColumnWidth(2.3),
                        2: FlexColumnWidth(.8),
                        4: FlexColumnWidth(.75),
                        10: FlexColumnWidth(2.1),
                        11: FixedColumnWidth(108),
                      },
                      children: [
                        line(List.generate(labels.length, heading), header: true),
                        for (final row in rows) line(row),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      );
      },
    );
  }

  void _showAddEditModal(BuildContext context, WidgetRef ref, [PmChecklistItem? item]) {
    showDialog(
      context: context,
      builder: (ctx) => _ChecklistDialog(
        projectId: widget.projectId,
        item: item,
        onSaved: () {
          ref.invalidate(pmChecklistItemsProvider(widget.projectId));
          widget.onRefresh();
        },
      ),
    );
  }
}

typedef _ChecklistOption = ({String itemName, String detail, double price});

List<_ChecklistOption> _catalog(
  List<InventoryItem> inventory,
  List<SupplementaryItem> supplementary,
) => [
  for (final item in inventory)
    (
      itemName: item.itemName.trim(),
      detail: [
        'Inventory',
        if (item.hsnSac != null) 'HSN: ${item.hsnSac}',
        if (item.uom != null) 'Unit: ${item.uom}',
      ].join(' - '),
      price: item.price,
    ),
  for (final item in supplementary)
    if (item.name.trim().isNotEmpty)
      (itemName: item.name.trim(), detail: 'Supplementary - ${item.type}', price: item.rate),
];

class _ChecklistDialog extends ConsumerStatefulWidget {
  final String projectId;
  final PmChecklistItem? item;
  final VoidCallback onSaved;

  const _ChecklistDialog({
    required this.projectId,
    this.item,
    required this.onSaved,
  });

  @override
  ConsumerState<_ChecklistDialog> createState() => _ChecklistDialogState();
}

class _ChecklistDialogState extends ConsumerState<_ChecklistDialog> {
  final _formKey = GlobalKey<FormState>();
  final _itemFocus = FocusNode();
  final _itemNameCtrl = TextEditingController();
  final _reqQtyCtrl = TextEditingController(text: '1');
  final _dispatchQtyCtrl = TextEditingController(text: '0');
  final _installedQtyCtrl = TextEditingController(text: '0');
  final _remarkCtrl = TextEditingController();
  bool _customerScope = false;
  bool _ourScope = true;
  bool _dispatchYesNo = false;
  bool _installationYesNo = false;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.item != null) {
      _itemNameCtrl.text = widget.item!.itemName;
      _reqQtyCtrl.text = widget.item!.reqQty.toString();
      _customerScope = widget.item!.customerScope;
      _ourScope = widget.item!.ourScope;
      _dispatchQtyCtrl.text = widget.item!.dispatchQty.toString();
      _dispatchYesNo = widget.item!.dispatchYesNo;
      _installedQtyCtrl.text = widget.item!.installedQty.toString();
      _installationYesNo = widget.item!.installationYesNo;
      _remarkCtrl.text = widget.item!.remark ?? '';
    }
  }

  @override
  void dispose() {
    _itemFocus.dispose();
    _itemNameCtrl.dispose();
    _reqQtyCtrl.dispose();
    _dispatchQtyCtrl.dispose();
    _installedQtyCtrl.dispose();
    _remarkCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      final reqQ = double.tryParse(_reqQtyCtrl.text) ?? 0.0;
      final dispQ = double.tryParse(_dispatchQtyCtrl.text) ?? 0.0;

      final data = {
        'project_id': widget.projectId,
        'item_name': _itemNameCtrl.text.trim(),
        'req_qty': reqQ,
        'customer_scope': _customerScope,
        'our_scope': _ourScope,
        'dispatch_qty': dispQ,
        'dispatch_yes_no': _dispatchYesNo,
        'installed_qty': double.tryParse(_installedQtyCtrl.text) ?? 0.0,
        'installation_yes_no': _installationYesNo,
        'dispatch_balance_qty': reqQ - dispQ,
        'remark': _remarkCtrl.text.trim(),
      };

      if (widget.item != null) {
        await ref.read(pmLedgerRepositoryProvider).updateChecklistItem(widget.item!.id, data);
      } else {
        await ref.read(pmLedgerRepositoryProvider).addChecklistItem(data);
      }

      widget.onSaved();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pm = context.pm;
    final inventoryAsync = ref.watch(inventoryProvider);
    final supplementary = ref.watch(supplementaryItemsProvider);
    final catalog = _catalog(
      inventoryAsync.valueOrNull ?? const [],
      supplementary.valueOrNull ?? const [],
    );
    final loading = inventoryAsync.isLoading || supplementary.isLoading;

    return Dialog(
      backgroundColor: pm.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pm.radiusLg)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(widget.item != null ? 'Edit Checklist Item' : 'Add Checklist Item',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: pm.foreground)),
                      IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: () => Navigator.of(context).pop()),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      return RawAutocomplete<_ChecklistOption>(
                        textEditingController: _itemNameCtrl,
                        focusNode: _itemFocus,
                        optionsBuilder: (textVal) async {
                          final q = textVal.text.trim().toLowerCase();
                          var items = catalog;
                          if (loading) {
                            final (inventory, extras) = await (
                              ref.read(inventoryProvider.future),
                              ref.read(supplementaryItemsProvider.future),
                            ).wait;
                            items = _catalog(inventory, extras);
                          }
                          return items.where((it) =>
                            it.itemName.toLowerCase().contains(q) ||
                            it.detail.toLowerCase().contains(q)).toList();
                        },
                        displayStringForOption: (it) => it.itemName,
                        fieldViewBuilder: (ctx, textCtrl, focusNode, onSubmitted) {
                          return TextFormField(
                            controller: textCtrl,
                            focusNode: focusNode,
                            onFieldSubmitted: (_) => onSubmitted(),
                            validator: (v) {
                              final trimmed = v?.trim() ?? '';
                              if (trimmed.isEmpty) return 'Item name is required';
                              if (trimmed == widget.item?.itemName.trim()) return null;
                              if (!catalog.any((it) => it.itemName.toLowerCase() == trimmed.toLowerCase())) {
                                return loading
                                    ? 'Items are loading. Please try again.'
                                    : 'Select an inventory or supplementary item';
                              }
                              return null;
                            },
                            decoration: InputDecoration(
                              labelText: 'Inventory or supplementary item *',
                              hintText: 'Search by name, HSN or unit...',
                              isDense: true,
                              prefixIcon: const Icon(LucideIcons.search, size: 16),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(pm.radiusMd)),
                            ),
                          );
                        },
                        optionsViewBuilder: (ctx, onSelected, options) {
                          return Align(
                            alignment: Alignment.topLeft,
                            child: Material(
                              elevation: 8,
                              borderRadius: BorderRadius.circular(pm.radiusMd),
                              color: pm.card,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: 220,
                                  maxWidth: constraints.maxWidth,
                                ),
                                child: ListView.separated(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  shrinkWrap: true,
                                  itemCount: options.length,
                                  separatorBuilder: (_, __) => Divider(height: 1, color: pm.border),
                                  itemBuilder: (ctx, index) {
                                    final option = options.elementAt(index);
                                    return InkWell(
                                      onTap: () => onSelected(option),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    option.itemName,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w600,
                                                      color: pm.foreground,
                                                    ),
                                                  ),
                                                  Text(
                                                      option.detail,
                                                      style: TextStyle(fontSize: 11, color: pm.mutedForeground),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            if (option.price > 0)
                                              Text(
                                                '₹${option.price.toStringAsFixed(0)}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                  color: pm.primary,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _reqQtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Required Qty',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(pm.radiusMd)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: _dispatchQtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Dispatched Qty',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(pm.radiusMd)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: _installedQtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Installed Qty',
                            isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(pm.radiusMd)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Scope options
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: pm.border),
                      borderRadius: BorderRadius.circular(pm.radiusMd),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            title: const Text('Our Scope', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            value: _ourScope,
                            dense: true,
                            onChanged: (val) {
                              setState(() {
                                _ourScope = val ?? false;
                                if (_ourScope) _customerScope = false;
                              });
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        Expanded(
                          child: CheckboxListTile(
                            title: const Text('Customer Scope', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            value: _customerScope,
                            dense: true,
                            onChanged: (val) {
                              setState(() {
                                _customerScope = val ?? false;
                                if (_customerScope) _ourScope = false;
                              });
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Dispatched & Installed options
                  Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: pm.border),
                      borderRadius: BorderRadius.circular(pm.radiusMd),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            title: const Text('Dispatched', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            subtitle: const Text('Mark item as dispatched', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                            value: _dispatchYesNo,
                            dense: true,
                            onChanged: (val) {
                              setState(() => _dispatchYesNo = val ?? false);
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        Expanded(
                          child: CheckboxListTile(
                            title: const Text('Installed', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            subtitle: const Text('Mark item as installed', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                            value: _installationYesNo,
                            dense: true,
                            onChanged: (val) {
                              setState(() => _installationYesNo = val ?? false);
                            },
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _remarkCtrl,
                    decoration: InputDecoration(
                      labelText: 'Remark / Notes',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(pm.radiusMd)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PmButton(
                    isLoading: _isLoading,
                    onPressed: _save,
                    child: Text(widget.item != null ? 'Update Item' : 'Save Item'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
