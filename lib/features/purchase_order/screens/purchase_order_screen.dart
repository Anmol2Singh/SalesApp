import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/global_click_guard.dart';
import '../../../core/models/purchase_order.dart';
import '../../../core/models/customer.dart';
import '../../../core/models/product.dart';
import '../../../core/models/pipeline.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../pipelines/providers/pipelines_provider.dart';
import '../../../core/services/pdf_service.dart';
import '../../../core/widgets/pdf_preview_screen.dart';
import '../../../core/widgets/pdf_loading_dialog.dart';
import '../../../core/widgets/searchable_dropdown.dart';
import '../../project_manager/data/models/pm_purchase.dart';
import '../../project_manager/presentation/screens/pm_project_form_screen.dart';
import '../../project_manager/providers/pm_providers.dart';
import 'purchase_queue_screen.dart';

class PurchaseOrderScreen extends ConsumerStatefulWidget {
  final String pipelineId;

  const PurchaseOrderScreen({super.key, required this.pipelineId});

  @override
  ConsumerState<PurchaseOrderScreen> createState() =>
      _PurchaseOrderScreenState();
}

class _PurchaseOrderScreenState extends ConsumerState<PurchaseOrderScreen> {
  final _notesController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isViewingDetail = false;
  PurchaseOrder? _existingPO;
  List<PurchaseOrder> _extraPOs = [];
  List<PoItem> _poolItems = [];
  int _selectedPoIndex = 0; // 0 = primary _existingPO, 1+ = _extraPOs[idx-1]
  SalesPipeline? _pipeline;
  PmPurchase? _vendor;
  bool _hasStoreEntry = false;
  final Map<int, bool> _purchasedChecked = {};
  final Map<int, bool> _notAvailableChecked = {};
  final Map<int, double> _purchasedQtyDraft = {};
  final Map<int, TextEditingController> _purchasedQtyControllers = {};
  bool _dirtyPurchased = false;

  bool get _isPlaced =>
      _activePO != null && _activePO!.status != PurchaseOrderStatus.pending;

  List<PurchaseOrder> get _allPOs => [
        if (_existingPO != null) _existingPO!,
        ..._extraPOs,
      ];

  List<PurchaseOrder> get _placedPOs =>
      _allPOs.where((po) => po.status != PurchaseOrderStatus.pending).toList();

  /// Returns items not yet added to any placed PO.
  /// Before the 1st PO is created, returns ALL items coming into PO.
  List<PoItem> _unassignedPoolItems() {
    final placed = _placedPOs;
    if (placed.isEmpty) {
      return List<PoItem>.from(_poolItems);
    }
    final usedKeys = <String>{};
    for (final po in placed) {
      for (final item in po.items) {
        if (!item.notAvailable) {
          usedKeys.add(_itemKey(item));
        }
      }
    }
    return _poolItems.where((it) => !usedKeys.contains(_itemKey(it))).toList();
  }

  Future<void> _savePoolIfNeeded() async {
    final supabase = ref.read(supabaseClientProvider);
    final res = await supabase
        .from('sales_pipelines')
        .select('notes')
        .eq('id', widget.pipelineId)
        .maybeSingle();
    final currentNotes = res?['notes']?.toString() ?? '';
    const prefix = '[PO_POOL:';
    const suffix = ':PO_POOL]';
    if (currentNotes.contains(prefix)) return;

    final tag =
        '$prefix${jsonEncode(_poolItems.map((e) => PoItem(description: e.description, qty: e.qty, unit: e.unit, purchasedQty: 0, notAvailable: false, unitPrice: e.unitPrice, total: e.total).toJson()).toList())}$suffix';
    final updatedNotes =
        currentNotes.trim().isEmpty ? tag : '${currentNotes.trim()} $tag';
    await supabase
        .from('sales_pipelines')
        .update({'notes': updatedNotes})
        .eq('id', widget.pipelineId);
  }

  PurchaseOrder? get _activePO {
    final all = _allPOs;
    if (all.isEmpty) return null;
    final safeIdx = _selectedPoIndex.clamp(0, all.length - 1);
    return all[safeIdx];
  }

  String _itemKey(PoItem item) => item.description.trim().toLowerCase();

  /// Returns item keys already purchased (or assigned in another extra PO)
  /// so a single item can only be purchased from ONE vendor.
  Set<String> _claimedByOtherPOs(int activeIndex) {
    final claimed = <String>{};
    final all = _allPOs;
    for (int pIdx = 0; pIdx < all.length; pIdx++) {
      if (pIdx == activeIndex) continue;
      final po = all[pIdx];
      for (final item in po.items) {
        if (item.notAvailable) continue;
        if (item.purchasedQty > 0.000000001 || pIdx > 0) {
          claimed.add(_itemKey(item));
        }
      }
    }
    return claimed;
  }

  String _quantity(double qty) =>
      qty == qty.roundToDouble() ? qty.toInt().toString() : qty.toString();

  void _syncPurchasedState(PurchaseOrder order) {
    final needed = <int>{};
    for (int i = 0; i < order.items.length; i++) {
      needed.add(i);
      final notAvail = order.items[i].notAvailable;
      final pQty = notAvail
          ? 0.0
          : order.items[i].purchasedQty.clamp(0.0, order.items[i].qty);
      _notAvailableChecked[i] = notAvail;
      _purchasedChecked[i] = !notAvail && pQty > 0.000000001;
      _purchasedQtyDraft[i] = pQty;
      final formatted = pQty > 0 ? _quantity(pQty) : '';
      if (_purchasedQtyControllers.containsKey(i)) {
        _purchasedQtyControllers[i]!.text = formatted;
      } else {
        _purchasedQtyControllers[i] = TextEditingController(text: formatted);
      }
    }
    final obsolete =
        _purchasedQtyControllers.keys.where((k) => !needed.contains(k)).toList();
    for (final k in obsolete) {
      _purchasedQtyControllers[k]?.dispose();
      _purchasedQtyControllers.remove(k);
      _purchasedChecked.remove(k);
      _notAvailableChecked.remove(k);
      _purchasedQtyDraft.remove(k);
    }
    _dirtyPurchased = false;
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    for (final c in _purchasedQtyControllers.values) {
      c.dispose();
    }
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final supabase = ref.read(supabaseClientProvider);

      final pipelineData = await supabase
          .from('sales_pipelines')
          .select('*, products(*), customers(*)')
          .eq('id', widget.pipelineId)
          .single();

      _pipeline = SalesPipeline.fromJson(pipelineData);

      final store = await supabase
          .from('factory_orders')
          .select('store_balance_confirmed')
          .eq('pipeline_id', widget.pipelineId)
          .maybeSingle();
      _hasStoreEntry = store?['store_balance_confirmed'] == true;

      final poRows = await supabase
          .from('purchase_orders')
          .select()
          .eq('pipeline_id', widget.pipelineId)
          .order('created_at', ascending: true);

      final dbPos = (poRows as List)
          .map((r) => PurchaseOrder.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      if (dbPos.isNotEmpty) {
        _existingPO = dbPos.first;
        _extraPOs = dbPos.length > 1 ? dbPos.sublist(1) : [];
        _notesController.text = _existingPO!.purchaseNotes ?? '';
        _syncPurchasedState(_existingPO!);
      }

      // Also load any additional vendor POs stored in pipeline notes fallback
      final notesStr = _pipeline?.notes ?? '';
      const prefix = '[EXTRA_POS:';
      const suffix = ':EXTRA_POS]';
      if (notesStr.contains(prefix)) {
        final s = notesStr.indexOf(prefix) + prefix.length;
        final e = notesStr.indexOf(suffix, s);
        if (e > s) {
          try {
            final decoded = jsonDecode(notesStr.substring(s, e));
            if (decoded is List) {
              for (final item in decoded.whereType<Map>()) {
                final extraPo =
                    PurchaseOrder.fromJson(Map<String, dynamic>.from(item));
                if (!_extraPOs.any((p) => p.id == extraPo.id) &&
                    _existingPO?.id != extraPo.id) {
                  _extraPOs.add(extraPo);
                }
              }
            }
          } catch (_) {}
        }
      }

      // Load preserved original Store balance pool (for 1st/subsequent POs)
      final loadedPool = <PoItem>[];
      const poolPrefix = '[PO_POOL:';
      const poolSuffix = ':PO_POOL]';
      if (notesStr.contains(poolPrefix)) {
        final ps = notesStr.indexOf(poolPrefix) + poolPrefix.length;
        final pe = notesStr.indexOf(poolSuffix, ps);
        if (pe > ps) {
          try {
            final decoded = jsonDecode(notesStr.substring(ps, pe));
            if (decoded is List) {
              for (final item in decoded.whereType<Map>()) {
                loadedPool.add(PoItem.fromJson(Map<String, dynamic>.from(item)));
              }
            }
          } catch (_) {}
        }
      }
      if (loadedPool.isEmpty) {
        final seen = <String>{};
        for (final po in _allPOs) {
          for (final it in po.items) {
            final key = _itemKey(it);
            if (seen.add(key)) loadedPool.add(it);
          }
        }
      }
      _poolItems = loadedPool;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error: $e'), backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _addVendor() async {
    final vendor = await Navigator.of(context).push<PmPurchase>(
      MaterialPageRoute(
        builder: (_) => const PmProjectFormScreen(
          isPurchase: true,
          selectVendor: true,
        ),
      ),
    );
    if (vendor != null && mounted) setState(() => _vendor = vendor);
  }

  Future<void> _changeVendorForPlacedPO(PurchaseOrder order) async {
    if (_isSaving) return;
    final entries = await ref.read(pmPurchasesListProvider.future);
    if (!mounted) return;

    PmPurchase? chosen = entries.any((v) => v.id == order.vendorDetails.vendorId)
        ? entries.firstWhere((v) => v.id == order.vendorDetails.vendorId)
        : _vendor;

    final selected = await showDialog<PmPurchase>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text(
            'Select Vendor',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SearchableDropdown<PmPurchase>(
                  label: 'Vendor',
                  hint: 'Search and select vendor...',
                  value: chosen,
                  items: entries,
                  itemLabel: (v) => v.siteName,
                  itemSubtitle: (v) {
                    final phone = v.mobileNumber?.trim() ?? '';
                    final addr = v.address?.trim() ?? '';
                    final parts = <String>[
                      if (phone.isNotEmpty) phone,
                      if (addr.isNotEmpty) addr,
                    ];
                    return parts.isEmpty ? null : parts.join(' • ');
                  },
                  isClearable: true,
                  onChanged: (v) => setDialogState(() => chosen = v),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final added = await Navigator.of(ctx).push<PmPurchase>(
                        MaterialPageRoute(
                          builder: (_) => const PmProjectFormScreen(
                            isPurchase: true,
                            selectVendor: true,
                          ),
                        ),
                      );
                      if (added != null && ctx.mounted) {
                        Navigator.pop(ctx, added);
                      }
                    },
                    icon: const Icon(Icons.person_add_alt, size: 16),
                    label: const Text('Add new vendor'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: chosen == null ? null : () => Navigator.pop(ctx, chosen),
              child: const Text('Save Vendor'),
            ),
          ],
        ),
      ),
    );

    if (selected == null || !mounted) return;
    setState(() => _isSaving = true);
    try {
      final updated = await ref
          .read(supabaseClientProvider)
          .from('purchase_orders')
          .update({
            'vendor_details': VendorDetails(
              vendorId: selected.id,
              vendorName: selected.siteName,
              phone: selected.mobileNumber,
              address: selected.address,
            ).toJson(),
          })
          .eq('id', order.id)
          .select()
          .single();

      ref.invalidate(pipelineDetailProvider(widget.pipelineId));
      ref.invalidate(purchaseQueueProvider);
      if (mounted) {
        setState(() {
          _vendor = selected;
          _existingPO = PurchaseOrder.fromJson(updated);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('✓ Vendor updated to ${selected.siteName}.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (error) {
      _showPurchaseError(error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _createAdditionalPO() async {
    final baseOrder = _existingPO;
    if (baseOrder == null || _isSaving) return;

    final entries = await ref.read(pmPurchasesListProvider.future);
    if (!mounted) return;

    final isFirstPo = _placedPOs.isEmpty;
    final availableItems = _unassignedPoolItems();
    if (availableItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'All items have already been added to POs.',
          ),
          backgroundColor: AppColors.info,
        ),
      );
      return;
    }

    PmPurchase? selectedVendor;
    final notesCtrl = TextEditingController();
    final selectedItemIndices = <int>{
      for (int i = 0; i < availableItems.length; i++) i,
    };

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(
            isFirstPo
                ? 'Create Purchase Order'
                : 'Create New PO (Different Vendor)',
            style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SearchableDropdown<PmPurchase>(
                    label: 'Vendor *',
                    hint: 'Select vendor for this PO...',
                    value: selectedVendor,
                    items: entries,
                    itemLabel: (v) => v.siteName,
                    itemSubtitle: (v) => (v.mobileNumber ?? '').trim().isNotEmpty
                        ? v.mobileNumber!.trim()
                        : null,
                    onChanged: (v) => setDialogState(() => selectedVendor = v),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Select Items for this PO:',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...availableItems.asMap().entries.map((e) {
                    final i = e.key;
                    final it = e.value;
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: selectedItemIndices.contains(i),
                      title: Text(
                        it.description,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        '${_quantity(it.qty)} ${it.unit}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selectedItemIndices.add(i);
                          } else {
                            selectedItemIndices.remove(i);
                          }
                        });
                      },
                    );
                  }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'PO Notes (Optional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: (selectedVendor == null || selectedItemIndices.isEmpty)
                  ? null
                  : () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('Create PO & PDF'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || selectedVendor == null || !mounted) {
      notesCtrl.dispose();
      return;
    }

    setState(() => _isSaving = true);
    try {
      final supabase = ref.read(supabaseClientProvider);
      final chosenItems = selectedItemIndices.map((i) {
        final src = availableItems[i];
        return PoItem(
          description: src.description,
          qty: src.qty,
          unit: src.unit,
          purchasedQty: 0,
          notAvailable: false,
          unitPrice: src.unitPrice,
          total: src.total,
        );
      }).toList();
      final vendorJson = VendorDetails(
        vendorId: selectedVendor!.id,
        vendorName: selectedVendor!.siteName,
        phone: selectedVendor!.mobileNumber,
        address: selectedVendor!.address,
      ).toJson();

      // Always preserve the original full pool before splitting into POs
      await _savePoolIfNeeded();

      PurchaseOrder newPo;
      if (isFirstPo && baseOrder.status == PurchaseOrderStatus.pending) {
        final updated = await supabase
            .from('purchase_orders')
            .update({
              'vendor_details': vendorJson,
              'items': chosenItems.map((e) => e.toJson()).toList(),
              'purchase_notes': notesCtrl.text.trim(),
              'status': 'ordered',
            })
            .eq('id', baseOrder.id)
            .select()
            .single();
        newPo = PurchaseOrder.fromJson(Map<String, dynamic>.from(updated));
        setState(() {
          _existingPO = newPo;
          _vendor = selectedVendor;
          _selectedPoIndex = 0;
          _notesController.text = newPo.purchaseNotes ?? '';
          _syncPurchasedState(newPo);
        });
      } else {
        final nextIndex = _extraPOs.length + 2;
        final poNumber = '${baseOrder.poNumber}-$nextIndex';
        try {
          final inserted = await supabase
              .from('purchase_orders')
              .insert({
                'pipeline_id': widget.pipelineId,
                'po_number': poNumber,
                'vendor_details': vendorJson,
                'items': chosenItems.map((e) => e.toJson()).toList(),
                'total_amount': 0,
                'status': 'ordered',
                'purchase_notes': notesCtrl.text.trim(),
              })
              .select()
              .single();
          newPo = PurchaseOrder.fromJson(Map<String, dynamic>.from(inserted));
        } catch (_) {
          newPo = PurchaseOrder(
            id: 'po_extra_${DateTime.now().millisecondsSinceEpoch}',
            pipelineId: widget.pipelineId,
            poNumber: poNumber,
            vendorDetails: VendorDetails.fromJson(vendorJson),
            items: chosenItems,
            totalAmount: 0,
            status: PurchaseOrderStatus.ordered,
            purchaseNotes: notesCtrl.text.trim(),
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          final res = await supabase
              .from('sales_pipelines')
              .select('notes')
              .eq('id', widget.pipelineId)
              .maybeSingle();
          final currentNotes = res?['notes']?.toString() ?? '';
          const prefix = '[EXTRA_POS:';
          const suffix = ':EXTRA_POS]';
          final list = <Map<String, dynamic>>[
            ..._extraPOs.map((p) => {
                  'id': p.id,
                  'pipeline_id': p.pipelineId,
                  'po_number': p.poNumber,
                  'vendor_details': p.vendorDetails.toJson(),
                  'items': p.items.map((e) => e.toJson()).toList(),
                  'total_amount': p.totalAmount,
                  'status': p.status.name,
                  'purchase_notes': p.purchaseNotes,
                  'created_at': p.createdAt.toIso8601String(),
                  'updated_at': p.updatedAt.toIso8601String(),
                }),
            {
              'id': newPo.id,
              'pipeline_id': newPo.pipelineId,
              'po_number': newPo.poNumber,
              'vendor_details': newPo.vendorDetails.toJson(),
              'items': newPo.items.map((e) => e.toJson()).toList(),
              'total_amount': newPo.totalAmount,
              'status': newPo.status.name,
              'purchase_notes': newPo.purchaseNotes,
              'created_at': newPo.createdAt.toIso8601String(),
              'updated_at': newPo.updatedAt.toIso8601String(),
            },
          ];
          final tag = '$prefix${jsonEncode(list)}$suffix';
          String updatedNotes;
          if (currentNotes.contains(prefix)) {
            final s = currentNotes.indexOf(prefix);
            final e = currentNotes.indexOf(suffix, s);
            updatedNotes = e != -1
                ? '${currentNotes.substring(0, s)}$tag${currentNotes.substring(e + suffix.length)}'
                : '$currentNotes $tag';
          } else {
            updatedNotes = currentNotes.trim().isEmpty
                ? tag
                : '${currentNotes.trim()} $tag';
          }
          await supabase
              .from('sales_pipelines')
              .update({'notes': updatedNotes})
              .eq('id', widget.pipelineId);
        }

        setState(() {
          _extraPOs.add(newPo);
          _selectedPoIndex = _allPOs.length - 1;
          _notesController.text = newPo.purchaseNotes ?? '';
          _syncPurchasedState(newPo);
        });
      }

      ref.invalidate(pipelineDetailProvider(widget.pipelineId));
      ref.invalidate(purchaseQueueProvider);

      final pdfBytes = await _generatePdf(newPo, issue: false);
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PdfPreviewScreen(
            pdfBytes: pdfBytes,
            fileName: '${newPo.poNumber.replaceAll('/', '_')}.pdf',
          ),
        ),
      );
    } catch (e) {
      _showPurchaseError(e);
    } finally {
      notesCtrl.dispose();
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _submitPO() async {
    final order = _existingPO;
    final vendor = _vendor;
    if (!_hasStoreEntry ||
        order == null ||
        vendor == null ||
        order.items.isEmpty ||
        _isSaving ||
        !GlobalClickGuard.canClick(cooldownMs: 800)) {
      return;
    }
    setState(() => _isSaving = true);
    try {
      final supabase = ref.read(supabaseClientProvider);
      final row = await supabase
          .from('purchase_orders')
          .update({
            'vendor_details': VendorDetails(
              vendorId: vendor.id,
              vendorName: vendor.siteName,
              phone: vendor.mobileNumber,
              address: vendor.address,
            ).toJson(),
            'purchase_notes': _notesController.text.trim(),
          })
          .eq('id', order.id)
          .eq('status', 'pending')
          .eq('updated_at', order.updatedAt.toUtc().toIso8601String())
          .select()
          .maybeSingle();
      if (row == null) {
        throw StateError(
            'Store balances changed. Reopen Purchase Order to refresh.');
      }
      final draft = PurchaseOrder.fromJson(row);
      final pdf = await _generatePdf(draft, issue: true);
      final issued = await supabase
          .from('purchase_orders')
          .update({'status': 'ordered'})
          .eq('id', order.id)
          .eq('status', 'pending')
          .eq('updated_at', draft.updatedAt.toUtc().toIso8601String())
          .select()
          .maybeSingle();
      if (issued == null) {
        throw StateError(
            'The order changed during PDF generation. Reopen it to refresh.');
      }
      ref.invalidate(pipelineDetailProvider(widget.pipelineId));
      ref.invalidate(purchaseQueueProvider);
      if (!mounted) return;
      setState(() {
        _existingPO = PurchaseOrder.fromJson(issued);
        _syncPurchasedState(_existingPO!);
      });
      _previewPdf(pdf, _existingPO!);
    } catch (error) {
      _showPurchaseError(error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showPurchaseError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(error.toString()), backgroundColor: AppColors.error),
    );
  }

  bool _validatePurchasedItems(PurchaseOrder order) {
    for (int i = 0; i < order.items.length; i++) {
      if (_notAvailableChecked[i] == true) continue;
      final item = order.items[i];
      final checked = _purchasedChecked[i] ?? false;
      if (!checked) continue;
      final qty = _purchasedQtyDraft[i] ?? 0;
      if (!qty.isFinite || qty <= 0) {
        _showPurchaseError(
          'Enter a purchased quantity > 0 for "${item.description}".',
        );
        return false;
      }
      if (qty - item.qty > 0.000000001) {
        _showPurchaseError(
          'Purchased quantity for "${item.description}" cannot exceed ${_quantity(item.qty)} ${item.unit}.',
        );
        return false;
      }
    }
    return true;
  }

  Future<void> _savePurchasedQuantities() async {
    final order = _activePO;
    if (order == null || _isSaving || !GlobalClickGuard.canClick(cooldownMs: 800)) {
      return;
    }
    if (!_validatePurchasedItems(order)) return;

    setState(() => _isSaving = true);
    try {
      final items = order.items.map((line) => line.toJson()).toList();
      for (int i = 0; i < order.items.length; i++) {
        final isNotAvail = _notAvailableChecked[i] == true;
        final checked = !isNotAvail && (_purchasedChecked[i] ?? false);
        final val = checked
            ? (_purchasedQtyDraft[i] ?? 0.0).clamp(0.0, order.items[i].qty)
            : 0.0;
        items[i]['not_available'] = isNotAvail;
        items[i]['purchased_qty'] = val;
      }
      final hasBalance = items.map(PoItem.fromJson).any(
            (line) =>
                !line.notAvailable &&
                line.qty - line.purchasedQty > 0.000000001,
          );
      final nextStatus = hasBalance ? 'ordered' : 'received';

      if (order.id.startsWith('po_extra_')) {
        // Persist extra PO stored in sales_pipelines.notes fallback
        final updatedExtra = PurchaseOrder.fromJson({
          'id': order.id,
          'pipeline_id': order.pipelineId,
          'po_number': order.poNumber,
          'vendor_details': order.vendorDetails.toJson(),
          'items': items,
          'total_amount': order.totalAmount,
          'status': nextStatus,
          'purchase_notes': order.purchaseNotes,
          'created_at': order.createdAt.toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
        final idxInExtra = _extraPOs.indexWhere((p) => p.id == order.id);
        final nextExtras = List<PurchaseOrder>.from(_extraPOs);
        if (idxInExtra != -1) nextExtras[idxInExtra] = updatedExtra;

        final supabase = ref.read(supabaseClientProvider);
        final res = await supabase
            .from('sales_pipelines')
            .select('notes')
            .eq('id', widget.pipelineId)
            .maybeSingle();
        final currentNotes = res?['notes']?.toString() ?? '';
        const prefix = '[EXTRA_POS:';
        const suffix = ':EXTRA_POS]';
        final serialized = nextExtras
            .map((p) => {
                  'id': p.id,
                  'pipeline_id': p.pipelineId,
                  'po_number': p.poNumber,
                  'vendor_details': p.vendorDetails.toJson(),
                  'items': p.items.map((e) => e.toJson()).toList(),
                  'total_amount': p.totalAmount,
                  'status': p.status.name,
                  'purchase_notes': p.purchaseNotes,
                  'created_at': p.createdAt.toIso8601String(),
                  'updated_at': p.updatedAt.toIso8601String(),
                })
            .toList();
        final tag = '$prefix${jsonEncode(serialized)}$suffix';
        final updatedNotes = currentNotes.contains(prefix) &&
                currentNotes.indexOf(suffix, currentNotes.indexOf(prefix)) != -1
            ? '${currentNotes.substring(0, currentNotes.indexOf(prefix))}$tag${currentNotes.substring(currentNotes.indexOf(suffix, currentNotes.indexOf(prefix)) + suffix.length)}'
            : (currentNotes.trim().isEmpty
                ? tag
                : '${currentNotes.trim()} $tag');
        await supabase
            .from('sales_pipelines')
            .update({'notes': updatedNotes})
            .eq('id', widget.pipelineId);

        if (mounted) {
          setState(() {
            _extraPOs = nextExtras;
            _syncPurchasedState(updatedExtra);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                hasBalance
                    ? '✓ Purchased quantities saved.'
                    : '✓ All items purchased! Purchase Order marked as Received.',
              ),
              backgroundColor: AppColors.success,
            ),
          );
        }
        return;
      }

      final updated = await ref
          .read(supabaseClientProvider)
          .from('purchase_orders')
          .update({
            'items': items,
            'status': nextStatus,
          })
          .eq('id', order.id)
          .eq('updated_at', order.updatedAt.toUtc().toIso8601String())
          .select()
          .maybeSingle();
      if (updated == null) {
        throw StateError(
            'This order changed. Reopen it to refresh purchased quantities.');
      }
      final updatedPo = PurchaseOrder.fromJson(updated);
      ref.invalidate(pipelineDetailProvider(widget.pipelineId));
      ref.invalidate(purchaseQueueProvider);
      if (mounted) {
        setState(() {
          if (_existingPO?.id == updatedPo.id) {
            _existingPO = updatedPo;
          } else {
            final idxInExtra =
                _extraPOs.indexWhere((p) => p.id == updatedPo.id);
            if (idxInExtra != -1) _extraPOs[idxInExtra] = updatedPo;
          }
          _syncPurchasedState(updatedPo);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              hasBalance
                  ? '✓ Purchased quantities saved.'
                  : '✓ All items purchased! Purchase Order marked as Received.',
            ),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (error) {
      _showPurchaseError(error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<Uint8List> _generatePdf(PurchaseOrder order,
      {bool issue = false}) async {
    final supabase = ref.read(supabaseClientProvider);
    final poIdx = _allPOs.indexWhere((p) => p.id == order.id);
    final claimedByOthers =
        poIdx >= 0 ? _claimedByOtherPOs(poIdx) : <String>{};
    final filteredItems = order.items
        .where((it) =>
            !it.notAvailable && !claimedByOthers.contains(_itemKey(it)))
        .toList();
    final effectiveItems =
        filteredItems.isNotEmpty ? filteredItems : order.items;
    final purchaseOrder = PurchaseOrder.fromJson({
      'id': order.id,
      'pipeline_id': order.pipelineId,
      'po_number': order.poNumber,
      'vendor_details': order.vendorDetails.toJson(),
      'items': effectiveItems.map((item) => item.toJson()).toList(),
      'purchase_notes': order.purchaseNotes,
      'status': issue ? 'ordered' : order.status.name,
      'created_at': order.createdAt.toIso8601String(),
    });

    // Fetch latest pipeline data with customer and product details
    final pipelineData = await supabase
        .from('sales_pipelines')
        .select('*, customers(*), products(*)')
        .eq('id', purchaseOrder.pipelineId)
        .single();
    final pipeline = SalesPipeline.fromJson(pipelineData);

    final customer = pipeline.customer ??
        Customer(
          id: pipeline.customerId,
          companyName: 'Default Customer',
          contactPerson: 'Contact Person',
          phone: '',
          email: '',
          createdBy: '',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
    final product = pipeline.product ??
        Product(
          id: pipeline.productId,
          name: 'Default Product',
          category: 'HVAC',
          baseSpecs: const ProductBaseSpecs(
              quotationFields: [], boqRequiredFields: []),
          isActive: true,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

    Map<String, dynamic> templateConfig;
    try {
      final templateData = await supabase
          .from('pdf_templates')
          .select()
          .eq('document_type', 'purchase_order')
          .single();
      templateConfig =
          (templateData)['template_config'] as Map<String, dynamic>;
    } catch (_) {
      templateConfig = {
        'company_name': 'IZYHEAT',
        'company_address': 'IZYHEAT Office, India',
        'company_phone': '+91 99999 99999',
        'company_email': 'info@izyheat.com',
        'company_gst': '27AAAAA1111A1Z1',
        'footer_text': 'Thank you for your business.',
        'terms_default':
            '1. Payment: 50% advance, 50% before delivery.\n2. Delivery: 2-3 weeks.',
      };
    }

    // Generate PDF bytes
    final pdfBytes = await PdfService.generatePurchaseOrderPdf(
      purchaseOrder: purchaseOrder,
      customer: customer,
      product: product,
      templateConfig: templateConfig,
    );

    // Write audit log
    await supabase.from('step_audit_log').insert({
      'pipeline_id': widget.pipelineId,
      'step_name': 'purchase_order',
      'action': 'pdf_generated',
      'performed_by': supabase.auth.currentUser!.id,
    });

    return pdfBytes;
  }

  Future<void> _previewStatusReportPdf(List<PurchaseOrder> targetPOs) async {
    if (targetPOs.isEmpty || _isSaving) return;
    setState(() => _isSaving = true);
    try {
      final bytes = await runWithPdfLoading<Uint8List>(
        context,
        () async {
          final supabase = ref.read(supabaseClientProvider);
          final pipelineData = await supabase
              .from('sales_pipelines')
              .select('*, customers(*), products(*)')
              .eq('id', widget.pipelineId)
              .single();
          final pipeline = SalesPipeline.fromJson(pipelineData);

          final customer = pipeline.customer ??
              Customer(
                id: pipeline.customerId,
                companyName: 'Default Customer',
                contactPerson: 'Contact Person',
                phone: '',
                email: '',
                createdBy: '',
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );
          final product = pipeline.product ??
              Product(
                id: pipeline.productId,
                name: 'Default Product',
                category: 'HVAC',
                baseSpecs: const ProductBaseSpecs(
                    quotationFields: [], boqRequiredFields: []),
                isActive: true,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
              );

          Map<String, dynamic> templateConfig;
          try {
            final templateData = await supabase
                .from('pdf_templates')
                .select()
                .eq('document_type', 'purchase_order')
                .single();
            templateConfig =
                templateData['template_config'] as Map<String, dynamic>;
          } catch (_) {
            templateConfig = {
              'company_name': 'IZYHEAT',
              'company_address': 'IZYHEAT Office, India',
              'company_phone': '+91 99999 99999',
              'company_email': 'info@izyheat.com',
              'company_gst': '27AAAAA1111A1Z1',
              'footer_text': 'Thank you for your business.',
            };
          }

          final cleanedPOs = <PurchaseOrder>[];
          for (int i = 0; i < targetPOs.length; i++) {
            final po = targetPOs[i];
            final allIdx = _allPOs.indexWhere((p) => p.id == po.id);
            final claimedByOthers =
                allIdx >= 0 ? _claimedByOtherPOs(allIdx) : <String>{};
            final ownItems = po.items
                .where((it) => !claimedByOthers.contains(_itemKey(it)))
                .toList();
            cleanedPOs.add(PurchaseOrder.fromJson({
              'id': po.id,
              'pipeline_id': po.pipelineId,
              'po_number': po.poNumber,
              'vendor_details': po.vendorDetails.toJson(),
              'items': (ownItems.isNotEmpty ? ownItems : po.items)
                  .map((e) => e.toJson())
                  .toList(),
              'total_amount': po.totalAmount,
              'status': po.status.name,
              'purchase_notes': po.purchaseNotes,
              'created_at': po.createdAt.toIso8601String(),
              'updated_at': po.updatedAt.toIso8601String(),
            }));
          }

          return await PdfService.generatePurchaseStatusReportPdf(
            purchaseOrders: cleanedPOs,
            customer: customer,
            product: product,
            templateConfig: templateConfig,
          );
        },
        title: 'Generating Status PDF',
        subtitle: 'Building Purchased & Not Available report...',
      );
      if (!mounted) return;
      final fileName = targetPOs.length == 1
          ? '${targetPOs.first.poNumber.replaceAll('/', '_')}_Status_Report.pdf'
          : 'PO_Status_Report_${DateFormat('yyyyMMdd').format(DateTime.now())}.pdf';
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => PdfPreviewScreen(
          pdfBytes: bytes,
          fileName: fileName,
        ),
      ));
    } catch (e) {
      _showPurchaseError(e);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _previewPdf(Uint8List pdf, PurchaseOrder order) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PdfPreviewScreen(
        pdfBytes: pdf,
        fileName: '${order.poNumber.replaceAll('/', '_')}.pdf',
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body:
            Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    final isPlaced = _isPlaced;
    final order = _activePO;
    final allPOs = _allPOs;
    final safePoIdx =
        allPOs.isEmpty ? 0 : _selectedPoIndex.clamp(0, allPOs.length - 1);
    final claimedByOthers = _claimedByOtherPOs(safePoIdx);
    final visibleItemIndices = <int>[
      if (order != null)
        for (int i = 0; i < order.items.length; i++)
          if (!claimedByOthers.contains(_itemKey(order.items[i]))) i,
    ];
    final vendors = ref.watch(pmPurchasesListProvider);

    Color statusColor;
    Color statusBg;
    switch (order?.status ?? PurchaseOrderStatus.pending) {
      case PurchaseOrderStatus.received:
        statusColor = const Color(0xFF15803D);
        statusBg = const Color(0xFFDCFCE7);
        break;
      case PurchaseOrderStatus.ordered:
        statusColor = const Color(0xFF1D4ED8);
        statusBg = const Color(0xFFDBEAFE);
        break;
      case PurchaseOrderStatus.pending:
        statusColor = const Color(0xFFB45309);
        statusBg = const Color(0xFFFEF3C7);
        break;
    }

    int balanceItemsCount = 0;
    int purchasedItemsCount = 0;
    int notAvailableCount = 0;
    if (order != null) {
      for (final i in visibleItemIndices) {
        final req = order.items[i].qty;
        final isNotAvail = _notAvailableChecked[i] == true;
        if (isNotAvail) {
          notAvailableCount++;
          continue;
        }
        final checked = _purchasedChecked[i] ?? false;
        final pQty = isPlaced
            ? (checked ? (_purchasedQtyDraft[i] ?? 0.0).clamp(0.0, req) : 0.0)
            : 0.0;
        if (req - pQty > 0.000000001) {
          balanceItemsCount++;
        } else {
          purchasedItemsCount++;
        }
      }
    }

    if (!_isViewingDetail) {
      return _buildPoListView(context);
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(order != null ? 'PO #${safePoIdx + 1}' : 'Purchase Order'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() => _isViewingDetail = false),
        ),
        actions: [
          if (isPlaced && order != null) ...[
            IconButton(
              tooltip: 'Purchase Status PDF (Purchased & Not Available)',
              onPressed:
                  _isSaving ? null : () => _previewStatusReportPdf([order]),
              icon: const Icon(Icons.fact_check_outlined),
            ),
            IconButton(
              tooltip: 'Preview Purchase Order PDF',
              onPressed: _isSaving
                  ? null
                  : () async {
                      try {
                        final pdf = await runWithPdfLoading(
                          context,
                          () => _generatePdf(order),
                          title: 'Generating PO PDF',
                          subtitle: 'Preparing ${order.poNumber}...',
                        );
                        if (mounted) _previewPdf(pdf, order);
                      } catch (error) {
                        _showPurchaseError(error);
                      }
                    },
              icon: const Icon(Icons.picture_as_pdf_outlined),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: AppSpacing.pagePadding,
        children: [
          // Top Dark Navy Banner (matched with BOQ UI)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1B4B),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.shopping_bag_outlined,
                    color: Color(0xFF38BDF8), size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Purchase Order for: ${_pipeline?.product?.name ?? _pipeline?.customer?.companyName ?? 'Order'}',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Header Card (matched with BOQ)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.shopping_cart_outlined,
                    color: AppColors.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _pipeline?.customer?.companyName ?? 'Customer',
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                      if (_pipeline?.product?.name != null &&
                          _pipeline!.product!.name.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          _pipeline!.product!.name,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                      if (order != null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Text(
                                order.poNumber,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: statusBg,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                order.status.displayName.toUpperCase(),
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (order == null || order.items.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Icon(
                    _hasStoreEntry
                        ? Icons.check_circle_outline_rounded
                        : Icons.inventory_2_outlined,
                    size: 40,
                    color: _hasStoreEntry
                        ? AppColors.success
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _hasStoreEntry
                        ? 'Store covers all required quantities.'
                        : 'Save the Store Items availability entry first to calculate the purchase balance.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (!_hasStoreEntry)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, size: 18, color: Color(0xFFB45309)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Save the Store availability entry to use this purchase order for dispatch.',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 12.5,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Vendor & Notes Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: isPlaced
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.storefront_outlined,
                            color: Color(0xFF1D4ED8),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'VENDOR',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                order.vendorDetails.vendorName.isNotEmpty
                                    ? order.vendorDetails.vendorName
                                    : 'Vendor',
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              if ((order.vendorDetails.phone ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  order.vendorDetails.phone!.trim(),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                              if ((order.purchaseNotes ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Notes: ${order.purchaseNotes!.trim()}',
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton.outlined(
                              tooltip: order.vendorDetails.vendorName.isNotEmpty
                                  ? 'Change Vendor'
                                  : 'Select Vendor',
                              onPressed: _isSaving
                                  ? null
                                  : () => _changeVendorForPlacedPO(order),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              style: IconButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                side: const BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.outlined(
                              tooltip: 'Preview PDF',
                              onPressed: _isSaving
                                  ? null
                                  : () async {
                                      try {
                                        final pdf = await _generatePdf(order);
                                        if (mounted) _previewPdf(pdf, order);
                                      } catch (error) {
                                        _showPurchaseError(error);
                                      }
                                    },
                              icon: const Icon(Icons.picture_as_pdf_outlined,
                                  size: 18),
                              style: IconButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                side: const BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Select Vendor',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _isSaving ? null : _addVendor,
                              icon: const Icon(Icons.person_add_alt, size: 16),
                              label: const Text(
                                'Add vendor',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        vendors.when(
                          loading: () => const LinearProgressIndicator(),
                          error: (error, _) =>
                              Text('Unable to load vendors: $error'),
                          data: (entries) {
                            final selectedVendor =
                                entries.any((v) => v.id == _vendor?.id)
                                    ? entries
                                        .firstWhere((v) => v.id == _vendor?.id)
                                    : null;
                            return SearchableDropdown<PmPurchase>(
                              label: 'Vendor',
                              hint: 'Search and select vendor...',
                              value: selectedVendor,
                              items: entries,
                              itemLabel: (vendor) => vendor.siteName,
                              itemSubtitle: (vendor) {
                                final phone = vendor.mobileNumber?.trim() ?? '';
                                final addr = vendor.address?.trim() ?? '';
                                final parts = <String>[
                                  if (phone.isNotEmpty) phone,
                                  if (addr.isNotEmpty) addr,
                                ];
                                return parts.isEmpty ? null : parts.join(' • ');
                              },
                              enabled: !_isSaving && entries.isNotEmpty,
                              isClearable: true,
                              onChanged: (vendor) {
                                setState(() => _vendor = vendor);
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _notesController,
                          enabled: !_isSaving,
                          decoration: InputDecoration(
                            labelText: 'Purchase notes (optional)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          maxLines: 2,
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 14),

            // Compact Status Summary Strip (when placed)
            if (isPlaced) ...[
              Row(
                children: [
                  Expanded(
                    child: _PoStatPill(
                      label: 'Total',
                      value: '${visibleItemIndices.length}',
                      color: const Color(0xFF1E293B),
                      bg: const Color(0xFFF1F5F9),
                      icon: Icons.inventory_2_outlined,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PoStatPill(
                      label: 'Purchased',
                      value: '$purchasedItemsCount',
                      color: const Color(0xFF15803D),
                      bg: const Color(0xFFDCFCE7),
                      icon: Icons.check_circle_outline_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PoStatPill(
                      label: 'Not Available',
                      value: '$notAvailableCount',
                      color: const Color(0xFFBE123C),
                      bg: const Color(0xFFFFE4E6),
                      icon: Icons.cancel_outlined,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PoStatPill(
                      label: 'Pending',
                      value: '$balanceItemsCount',
                      color: const Color(0xFFB45309),
                      bg: const Color(0xFFFEF3C7),
                      icon: Icons.schedule_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],

            // Section Title
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Purchase Items (${visibleItemIndices.length})',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (isPlaced && _dirtyPurchased)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'Unsaved changes',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ),
                    if (isPlaced && _hasStoreEntry && balanceItemsCount > 0)
                      OutlinedButton.icon(
                        onPressed: _isSaving
                            ? null
                            : () {
                                setState(() {
                                  for (final i in visibleItemIndices) {
                                    if (_notAvailableChecked[i] == true) continue;
                                    final reqQty = order.items[i].qty;
                                    _purchasedChecked[i] = true;
                                    _purchasedQtyDraft[i] = reqQty;
                                    final ctrl = _purchasedQtyControllers[i] ??=
                                        TextEditingController();
                                    ctrl.text = _quantity(reqQty);
                                  }
                                  _dirtyPurchased = true;
                                });
                              },
                        icon: const Icon(Icons.done_all_rounded, size: 15),
                        label: const Text(
                          'Fill Full Qty',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          foregroundColor: const Color(0xFF15803D),
                          side: const BorderSide(color: Color(0xFF86EFAC)),
                          backgroundColor: const Color(0xFFF0FDF4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Item Cards (BOQ Style with Stepper & Single-Vendor Filtering)
            if (visibleItemIndices.isEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Text(
                  'All items in this order have already been assigned or purchased in another PO.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            for (int vIdx = 0; vIdx < visibleItemIndices.length; vIdx++)
              () {
                final idx = visibleItemIndices[vIdx];
                final item = order.items[idx];
                final isNotAvail = _notAvailableChecked[idx] == true;
                final checked = !isNotAvail && (_purchasedChecked[idx] ?? false);
                final draftQty = _purchasedQtyDraft[idx] ?? 0.0;
                final effectiveQty =
                    checked ? draftQty.clamp(0.0, item.qty) : 0.0;
                final balanceQty = (item.qty - effectiveQty).clamp(0.0, item.qty);
                final isBalanced = !isNotAvail && balanceQty <= 0.000000001;
                final ctrl =
                    _purchasedQtyControllers[idx] ??= TextEditingController();

                String? inlineError;
                if (isPlaced && checked && !isNotAvail) {
                  if (!draftQty.isFinite || draftQty <= 0) {
                    inlineError = 'Quantity must be greater than 0';
                  } else if (draftQty - item.qty > 0.000000001) {
                    inlineError =
                        'Cannot exceed Required Qty (${_quantity(item.qty)})';
                  }
                }

                final cardBorderColor = inlineError != null
                    ? AppColors.error
                    : (isNotAvail
                        ? const Color(0xFFFDA4AF)
                        : (isPlaced && isBalanced
                            ? const Color(0xFF86EFAC)
                            : AppColors.border));

                final cardBgColor = isNotAvail
                    ? const Color(0xFFFFF1F2)
                    : AppColors.surface;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBgColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cardBorderColor),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.02),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Item Title + Pills Row
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isNotAvail
                                  ? const Color(0xFFFFE4E6)
                                  : (isBalanced
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${vIdx + 1}',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isNotAvail
                                    ? const Color(0xFFBE123C)
                                    : (isBalanced
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFF334155)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.description,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isNotAvail
                                        ? const Color(0xFF881337)
                                        : AppColors.textPrimary,
                                    decoration: isNotAvail
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                            color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Text(
                                        'Unit: ${item.unit}',
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                            color: const Color(0xFFBFDBFE)),
                                      ),
                                      child: Text(
                                        'Req: ${_quantity(item.qty)} ${item.unit}',
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1D4ED8),
                                        ),
                                      ),
                                    ),
                                    if (isPlaced)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: isNotAvail
                                              ? const Color(0xFFFFE4E6)
                                              : (isBalanced
                                                  ? const Color(0xFFDCFCE7)
                                                  : const Color(0xFFFEF3C7)),
                                          borderRadius:
                                              BorderRadius.circular(5),
                                          border: Border.all(
                                            color: isNotAvail
                                                ? const Color(0xFFFDA4AF)
                                                : (isBalanced
                                                    ? const Color(0xFF86EFAC)
                                                    : const Color(0xFFFDE68A)),
                                          ),
                                        ),
                                        child: Text(
                                          isNotAvail
                                              ? 'Not Available'
                                              : (isBalanced
                                                  ? 'Purchased'
                                                  : 'Bal: ${_quantity(balanceQty)} ${item.unit}'),
                                          style: TextStyle(
                                            fontFamily: 'Inter',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                            color: isNotAvail
                                                ? const Color(0xFFBE123C)
                                                : (isBalanced
                                                    ? const Color(0xFF15803D)
                                                    : const Color(0xFFB45309)),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      if (isPlaced && _hasStoreEntry) ...[
                        const SizedBox(height: 10),
                        const Divider(height: 1, color: AppColors.border),
                        const SizedBox(height: 8),

                        // Action Checkboxes Row (each disables the other when ticked)
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            Opacity(
                              opacity: isNotAvail ? 0.45 : 1.0,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: (_isSaving || isNotAvail)
                                    ? null
                                    : () {
                                        setState(() {
                                          final isNowChecked = !checked;
                                          _purchasedChecked[idx] = isNowChecked;
                                          if (isNowChecked) {
                                            if ((_purchasedQtyDraft[idx] ?? 0) <=
                                                0) {
                                              _purchasedQtyDraft[idx] =
                                                  item.qty;
                                              ctrl.text = _quantity(item.qty);
                                            }
                                          } else {
                                            _purchasedQtyDraft[idx] = 0;
                                            ctrl.clear();
                                          }
                                          _dirtyPurchased = true;
                                        });
                                      },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: checked
                                        ? const Color(0xFFDCFCE7)
                                        : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: checked
                                          ? const Color(0xFF4ADE80)
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        checked
                                            ? Icons.check_box_rounded
                                            : Icons
                                                .check_box_outline_blank_rounded,
                                        size: 18,
                                        color: checked
                                            ? const Color(0xFF15803D)
                                            : AppColors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Purchased',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: checked
                                              ? const Color(0xFF166534)
                                              : AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Opacity(
                              opacity: checked ? 0.45 : 1.0,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: (_isSaving || checked)
                                    ? null
                                    : () {
                                        setState(() {
                                          final isNowNotAvail = !isNotAvail;
                                          _notAvailableChecked[idx] =
                                              isNowNotAvail;
                                          if (isNowNotAvail) {
                                            _purchasedChecked[idx] = false;
                                            _purchasedQtyDraft[idx] = 0;
                                            ctrl.clear();
                                          }
                                          _dirtyPurchased = true;
                                        });
                                      },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: isNotAvail
                                        ? const Color(0xFFFFE4E6)
                                        : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isNotAvail
                                          ? const Color(0xFFFB7185)
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isNotAvail
                                            ? Icons.check_box_rounded
                                            : Icons
                                                .check_box_outline_blank_rounded,
                                        size: 18,
                                        color: isNotAvail
                                            ? const Color(0xFFBE123C)
                                            : AppColors.textSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Not available',
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: isNotAvail
                                              ? const Color(0xFF9F1239)
                                              : AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Helper notice when marked Not available
                        if (isNotAvail) ...[
                          const SizedBox(height: 8),
                          const Row(
                            children: [
                              Icon(Icons.info_outline,
                                  size: 14, color: Color(0xFFBE123C)),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Save to release this item so it can be added to a new PO with another vendor.',
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    color: Color(0xFF9F1239),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],

                        // BOQ-style Qty Stepper (when Purchased is checked)
                        if (checked) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Text(
                                'Purchased Qty:',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const Spacer(),
                              Container(
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: inlineError != null
                                        ? AppColors.error
                                        : AppColors.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    InkWell(
                                      onTap: _isSaving
                                          ? null
                                          : () {
                                              setState(() {
                                                final current =
                                                    _purchasedQtyDraft[idx] ??
                                                        0;
                                                final next = (current - 1)
                                                    .clamp(0.0, item.qty);
                                                _purchasedQtyDraft[idx] = next;
                                                ctrl.text = next > 0
                                                    ? _quantity(next)
                                                    : '';
                                                if (next <= 0) {
                                                  _purchasedChecked[idx] =
                                                      false;
                                                }
                                                _dirtyPurchased = true;
                                              });
                                            },
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        child: Icon(Icons.remove,
                                            size: 16,
                                            color: AppColors.textPrimary),
                                      ),
                                    ),
                                    SizedBox(
                                      width: 56,
                                      child: TextField(
                                        controller: ctrl,
                                        enabled: !_isSaving,
                                        textAlign: TextAlign.center,
                                        keyboardType: const TextInputType
                                            .numberWithOptions(decimal: true),
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.textPrimary,
                                        ),
                                        decoration: const InputDecoration(
                                          isDense: true,
                                          border: InputBorder.none,
                                          contentPadding:
                                              EdgeInsets.symmetric(vertical: 6),
                                        ),
                                        onChanged: (text) {
                                          setState(() {
                                            _purchasedQtyDraft[idx] =
                                                double.tryParse(text.trim()) ??
                                                    0;
                                            _dirtyPurchased = true;
                                          });
                                        },
                                      ),
                                    ),
                                    InkWell(
                                      onTap: _isSaving
                                          ? null
                                          : () {
                                              setState(() {
                                                final current =
                                                    _purchasedQtyDraft[idx] ??
                                                        0;
                                                final next = (current + 1)
                                                    .clamp(0.0, item.qty);
                                                _purchasedQtyDraft[idx] = next;
                                                ctrl.text = _quantity(next);
                                                _dirtyPurchased = true;
                                              });
                                            },
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 6),
                                        child: Icon(Icons.add,
                                            size: 16,
                                            color: AppColors.textPrimary),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (inlineError != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              inlineError,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 11,
                                color: AppColors.error,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ],
                  ),
                );
              }(),

            const SizedBox(height: 8),
            if (!isPlaced)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving || !_hasStoreEntry || _vendor == null
                      ? null
                      : _submitPO,
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: Text(
                    _isSaving
                        ? 'Generating Purchase PDF...'
                        : 'Generate Purchase Order PDF',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              )
            else if (_hasStoreEntry)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _savePurchasedQuantities,
                  icon: Icon(
                    _isSaving ? Icons.hourglass_top : Icons.save_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _isSaving
                        ? 'Saving Purchased Quantities...'
                        : 'Save Purchased Quantities',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }

  Widget _buildPoListView(BuildContext context) {
    final placedPOs = _placedPOs;
    final unassigned = _unassignedPoolItems();
    final customerName = _pipeline?.customer?.companyName ?? 'Customer';
    final productName =
        _pipeline?.product?.name ?? 'Solar / Heat Pump System';
    final canAddPo = _existingPO != null &&
        _hasStoreEntry &&
        unassigned.isNotEmpty &&
        !_isSaving;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Purchase Orders (POs)'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (placedPOs.isNotEmpty)
            TextButton.icon(
              onPressed:
                  _isSaving ? null : () => _previewStatusReportPdf(placedPOs),
              icon: const Icon(Icons.fact_check_outlined,
                  color: Colors.white, size: 17),
              label: const Text(
                'Status PDF',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: (_existingPO != null && _hasStoreEntry)
          ? FloatingActionButton.extended(
              onPressed: _isSaving
                  ? null
                  : () {
                      if (unassigned.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'All items have already been added to POs.',
                            ),
                            backgroundColor: AppColors.info,
                          ),
                        );
                        return;
                      }
                      _createAdditionalPO();
                    },
              backgroundColor:
                  canAddPo ? const Color(0xFF1E293B) : Colors.grey.shade400,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text(
                'Add PO',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
          children: [
            // Header Info Box (exact match to BoqListScreen)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1B4B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.shopping_bag_outlined,
                      color: Color(0xFF38BDF8), size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customerName,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$productName • ${placedPOs.length} PO(s)'
                          '${unassigned.isNotEmpty ? ' • ${unassigned.length} item(s) unassigned' : ' • All items assigned'}',
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            if (_existingPO == null || !_hasStoreEntry)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    Icon(
                      _hasStoreEntry
                          ? Icons.check_circle_outline_rounded
                          : Icons.inventory_2_outlined,
                      size: 40,
                      color: _hasStoreEntry
                          ? AppColors.success
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _hasStoreEntry
                          ? 'Store covers all required quantities.'
                          : 'Save the Store Items availability entry first to calculate the purchase balance.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else if (placedPOs.isEmpty)
              Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.playlist_add_outlined,
                        size: 42, color: AppColors.primary),
                    const SizedBox(height: 10),
                    const Text(
                      'No Purchase Orders created yet',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_poolItems.length} item(s) ready for PO. Tap "+ Add PO" below to pick a vendor and items.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...placedPOs.asMap().entries.map((entry) {
                final idx = entry.key;
                final po = entry.value;
                final allIdx = _allPOs.indexWhere((p) => p.id == po.id);
                final dtStr = DateFormat('dd MMM yyyy, hh:mm a')
                    .format(po.createdAt.toLocal());
                final vendorLabel = po.vendorDetails.vendorName.isNotEmpty
                    ? po.vendorDetails.vendorName
                    : 'Vendor';
                final isReceived = po.status == PurchaseOrderStatus.received;

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _selectedPoIndex = allIdx >= 0 ? allIdx : idx;
                        _notesController.text = po.purchaseNotes ?? '';
                        _syncPurchasedState(po);
                        _isViewingDetail = true;
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor:
                                AppColors.primary.withValues(alpha: 0.12),
                            child: Text(
                              'P${idx + 1}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'PO #${idx + 1} · $vendorLabel',
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: AppColors.border),
                                      ),
                                      child: Text(
                                        po.poNumber,
                                        style: const TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: isReceived
                                            ? const Color(0xFFDCFCE7)
                                            : const Color(0xFFDBEAFE),
                                        borderRadius:
                                            BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        po.status.displayName.toUpperCase(),
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: isReceived
                                              ? const Color(0xFF15803D)
                                              : const Color(0xFF1D4ED8),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  () {
                                    final claimedByOthers = allIdx >= 0
                                        ? _claimedByOtherPOs(allIdx)
                                        : <String>{};
                                    final visibleCount = po.items
                                        .where((it) => !claimedByOthers
                                            .contains(_itemKey(it)))
                                        .length;
                                    return '$visibleCount item(s)';
                                  }(),
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  dtStr,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 11.5,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: Colors.grey.shade400),
                        ],
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _PoStatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final Color bg;
  final IconData icon;

  const _PoStatPill({
    required this.label,
    required this.value,
    required this.color,
    required this.bg,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.1,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: color.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
